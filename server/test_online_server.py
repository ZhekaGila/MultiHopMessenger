import base64
import json
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
import uuid
from http.server import ThreadingHTTPServer
from pathlib import Path

from online_server import Handler


class MailboxTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.server.database = str(Path(self.temp.name) / "mailbox.sqlite3")
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.base = "http://127.0.0.1:" + str(self.server.server_port)
        self.a, self.b = str(uuid.uuid4()), str(uuid.uuid4())
        self.tokens = {self.a: "a" * 43, self.b: "b" * 43}
        self.key = base64.b64encode(bytes(range(32))).decode()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join()
        self.temp.cleanup()

    def request(self, who, method, path, body=None, token=None, registration_key=None):
        req = urllib.request.Request(
            self.base + path, method=method,
            data=None if body is None else json.dumps(body).encode(),
            headers={"X-Device-Id": who, "Authorization": "Bearer " + (token or self.tokens[who]),
                     "Content-Type": "application/json",
                     **({"X-Registration-Key": registration_key} if registration_key else {})},
        )
        with urllib.request.urlopen(req, timeout=5) as response:
            return json.load(response)

    def test_registration_requires_key_when_configured(self):
        self.server.registration_key = "test-registration-key"
        with self.assertRaises(urllib.error.HTTPError) as error:
            self.request(self.a, "POST", "/v1/register", {"publicKey": self.key})
        self.assertEqual(error.exception.code, 403)
        self.request(self.a, "POST", "/v1/register", {"publicKey": self.key},
                     registration_key="test-registration-key")
        self.request(self.a, "POST", "/v1/register", {"publicKey": self.key})

    def test_store_retry_ack_and_isolation(self):
        for device in (self.a, self.b):
            self.request(device, "POST", "/v1/register", {"publicKey": self.key})
        with self.assertRaises(urllib.error.HTTPError) as error:
            self.request(self.a, "GET", "/v1/inbox", token="x" * 43)
        self.assertEqual(error.exception.code, 401)
        packet = {"id": "message-1", "senderId": self.a, "receiverId": self.b,
                  "text": '{"ciphertext":"abc","nonce":"n","mac":"m"}'}
        envelope = {"kind": "chat", "packet": packet}
        self.request(self.a, "POST", "/v1/messages", envelope)
        self.request(self.a, "POST", "/v1/messages", envelope)
        self.assertEqual(self.request(self.a, "GET", "/v1/inbox")["items"], [])
        items = self.request(self.b, "GET", "/v1/inbox")["items"]
        self.assertEqual(len(items), 1)
        self.request(self.b, "DELETE", "/v1/inbox/" + items[0]["id"])
        self.request(self.a, "POST", "/v1/messages", envelope)
        self.assertEqual(self.request(self.b, "GET", "/v1/inbox")["items"], [])

    def test_cannot_impersonate_sender_or_replace_registration(self):
        self.request(self.a, "POST", "/v1/register", {"publicKey": self.key})
        with self.assertRaises(urllib.error.HTTPError) as error:
            self.request(self.a, "POST", "/v1/register", {"publicKey": self.key}, token="x" * 43)
        self.assertEqual(error.exception.code, 409)
        with self.assertRaises(urllib.error.HTTPError) as error:
            self.request(self.a, "POST", "/v1/messages", {"kind": "chat", "packet": {
                "id": "x", "senderId": self.b, "receiverId": self.a}})
        self.assertEqual(error.exception.code, 400)


if __name__ == "__main__":
    unittest.main()
