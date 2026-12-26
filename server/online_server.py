"""Small self-hosted mailbox for MultiHopMessenger. Run behind HTTPS."""
import argparse
from contextlib import closing
import base64
import hashlib
import hmac
import json
import os
from pathlib import Path
import sqlite3
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit


def device_id(value):
    try:
        return isinstance(value, str) and str(uuid.UUID(value)) == value
    except (ValueError, AttributeError):
        return False


def connect(path):
    db = sqlite3.connect(path, timeout=10)
    db.row_factory = sqlite3.Row
    db.execute("PRAGMA journal_mode=WAL")
    db.executescript("""
      CREATE TABLE IF NOT EXISTS devices (
        id TEXT PRIMARY KEY, token_hash TEXT NOT NULL, public_key TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS mailbox (
        id TEXT PRIMARY KEY, sender TEXT NOT NULL, recipient TEXT NOT NULL,
        digest TEXT NOT NULL, payload TEXT, created INTEGER NOT NULL,
        acknowledged INTEGER NOT NULL DEFAULT 0, UNIQUE(sender, digest));
      CREATE INDEX IF NOT EXISTS inbox_recipient ON mailbox(recipient, acknowledged);
    """)
    return db


def token_hash(token):
    return hashlib.sha256(token.encode()).hexdigest()


class Handler(BaseHTTPRequestHandler):
    server_version = "MultiHopMailbox/1"

    def setup(self):
        super().setup()
        self.connection.settimeout(15)

    def log_message(self, *_):
        pass  # Do not log identifiers or credentials.

    def reply(self, status, body):
        data = json.dumps(body, separators=(",", ":")).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def body(self):
        size = int(self.headers.get("Content-Length", "0"))
        if not 0 < size <= 65536:
            raise ValueError("Invalid body size")
        value = json.loads(self.rfile.read(size))
        if not isinstance(value, dict):
            raise ValueError("Expected object")
        return value

    def dispatch(self):
        path = urlsplit(self.path).path
        if self.command == "GET" and path == "/healthz":
            return self.reply(200, {"ok": True})
        identity = self.headers.get("X-Device-Id", "")
        auth = self.headers.get("Authorization", "")
        token = auth[7:] if auth.startswith("Bearer ") else ""
        if not device_id(identity) or len(token) < 32 or len(token) > 128:
            return self.reply(401, {"error": "Invalid credentials"})
        with closing(connect(self.server.database)) as db, db:
            row = db.execute("SELECT * FROM devices WHERE id=?", (identity,)).fetchone()
            if self.command == "POST" and path == "/v1/register":
                registration_key = getattr(self.server, "registration_key", None)
                if row is None and registration_key:
                    supplied = self.headers.get("X-Registration-Key", "")
                    if not hmac.compare_digest(supplied.encode(), registration_key.encode()):
                        return self.reply(403, {"error": "Registration key required"})
                key = self.body().get("publicKey", "")
                try:
                    valid_key = len(base64.b64decode(key, validate=True)) == 32
                except (ValueError, TypeError):
                    valid_key = False
                if not valid_key:
                    return self.reply(400, {"error": "Invalid public key"})
                if row is None:
                    db.execute("INSERT OR IGNORE INTO devices VALUES (?,?,?)",
                               (identity, token_hash(token), key))
                    row = db.execute("SELECT * FROM devices WHERE id=?", (identity,)).fetchone()
                if not hmac.compare_digest(row["token_hash"], token_hash(token)) or row["public_key"] != key:
                    return self.reply(409, {"error": "Identity already registered"})
                db.commit()
                return self.reply(200, {"ok": True})
            if row is None or not hmac.compare_digest(row["token_hash"], token_hash(token)):
                return self.reply(401, {"error": "Unauthorized"})
            # Keep acknowledgement tombstones until the maximum message lifetime has passed.
            db.execute("DELETE FROM mailbox WHERE created < ?", (int(time.time()) - 7 * 86400,))
            if self.command == "GET" and path.startswith("/v1/keys/"):
                peer = path.removeprefix("/v1/keys/")
                found = db.execute("SELECT public_key FROM devices WHERE id=?", (peer,)).fetchone()
                return self.reply(200, {"publicKey": found[0]}) if found else self.reply(404, {"error": "Unknown device"})
            if self.command == "POST" and path == "/v1/messages":
                envelope = self.body()
                kind, packet = envelope.get("kind"), envelope.get("packet")
                if kind not in ("chat", "receipt") or not isinstance(packet, dict):
                    return self.reply(400, {"error": "Invalid envelope"})
                sender = packet.get("senderId" if kind == "chat" else "sender_id")
                recipient = packet.get("receiverId" if kind == "chat" else "receiver_id")
                message_id = packet.get("id")
                if sender != identity or not device_id(recipient) or recipient == identity or not isinstance(message_id, str) or not 0 < len(message_id) <= 128:
                    return self.reply(400, {"error": "Invalid participants"})
                if not db.execute("SELECT 1 FROM devices WHERE id=?", (recipient,)).fetchone():
                    return self.reply(404, {"error": "Recipient must register first"})
                # Deduplicate by sender, type and message ID. Retry never recreates an acknowledged item.
                dedup = hashlib.sha256((kind + ":" + message_id).encode()).hexdigest()
                payload = json.dumps(envelope, separators=(",", ":"))
                existing = db.execute("SELECT id FROM mailbox WHERE sender=? AND digest=?", (identity, dedup)).fetchone()
                if not existing:
                    db.execute("INSERT INTO mailbox(id,sender,recipient,digest,payload,created) VALUES (?,?,?,?,?,?)",
                               (str(uuid.uuid4()), identity, recipient, dedup, payload, int(time.time())))
                db.commit()
                return self.reply(200, {"ok": True})
            if self.command == "GET" and path == "/v1/inbox":
                rows = db.execute("SELECT id,payload FROM mailbox WHERE recipient=? AND acknowledged=0 ORDER BY created LIMIT 100",
                                  (identity,)).fetchall()
                return self.reply(200, {"items": [{"id": r["id"], "envelope": json.loads(r["payload"])} for r in rows]})
            if self.command == "DELETE" and path.startswith("/v1/inbox/"):
                item = path.removeprefix("/v1/inbox/")
                db.execute("UPDATE mailbox SET acknowledged=1,payload=NULL WHERE id=? AND recipient=?", (item, identity))
                db.commit()
                return self.reply(200, {"ok": True})
            return self.reply(404, {"error": "Not found"})

    def run_request(self):
        try:
            self.dispatch()
        except (ValueError, TypeError, json.JSONDecodeError):
            self.reply(400, {"error": "Invalid request"})
        except sqlite3.Error:
            self.reply(503, {"error": "Database unavailable"})

    do_GET = do_POST = do_DELETE = run_request


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8080)
    parser.add_argument("--database", default="mailbox.sqlite3")
    args = parser.parse_args()
    server = ThreadingHTTPServer((args.host, args.port), Handler)
    server.database = args.database
    key_file = os.environ.get("MAILBOX_REGISTRATION_KEY_FILE")
    server.registration_key = Path(key_file).read_text().strip() if key_file else None
    if key_file and not server.registration_key:
        raise SystemExit("Registration key file must not be empty")
    print(f"Mailbox listening on {args.host}:{args.port}; use an HTTPS reverse proxy.")
    server.serve_forever()
