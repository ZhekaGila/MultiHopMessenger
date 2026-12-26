# Persistent HTTPS mailbox on a VPS

This deployment runs the research mailbox on a Linux VPS with Docker Compose
and Caddy. Phones connect to a stable public HTTPS hostname. The VPS must remain
running. The app synchronizes while open. No push service is included.

## Requirements

- A VPS with Docker Engine and the Compose plugin installed.
- A public domain or subdomain you control, for example
  `messenger.example.org`. Point its DNS A record to the VPS public IPv4.
  Only add an AAAA record if IPv6 actually reaches the VPS.
- Inbound TCP 80 and 443 available to Caddy. Allow SSH only from trusted
  addresses where possible. UDP 443 is optional for HTTP/3.
- Copy or clone this repository onto the VPS. Do not copy local SQLite
  databases, credentials or private keys into Git.

## Configure

From the repository root on the VPS:

```bash
cp deploy/.env.example deploy/.env
nano deploy/.env
```

Set `MAILBOX_DOMAIN` to your DNS name only, without `https://` or a path.

Create a random registration key. The private directory is accessible only to
your VPS account. The file is readable by the non-root container user through
the Compose secret mount.

```bash
mkdir -p deploy/secrets
chmod 700 deploy/secrets
openssl rand -hex 32 > deploy/secrets/registration_key
chmod 444 deploy/secrets/registration_key
```

Keep the key private and share it only with people allowed to register new
devices. Store a secure copy if you will need it later. Existing registered
devices authenticate with their own token.

## Start and verify

```bash
docker compose -f deploy/compose.yml up -d --build
docker compose -f deploy/compose.yml ps
docker compose -f deploy/compose.yml logs --tail=80 caddy mailbox
curl https://messenger.example.org/healthz
```

Replace the example hostname in the curl command. Expect `{"ok":true}`.
Caddy obtains and renews the certificate when DNS and ports are reachable.
Certificate and database data live in named volumes. The Python port is
not published to the Internet.

## Connect phones

Install the latest app build containing the Registration key field. On each
phone, open **Devices → Online mailbox → Settings**, enter
`https://YOUR_DOMAIN` and the registration key, then tap **Connect**.
Choose **Direct route**. Use **New online chat** to find each other's UUID,
compare fingerprints through a trusted channel and confirm on both phones.

## Operations

```bash
docker compose -f deploy/compose.yml logs -f
docker compose -f deploy/compose.yml restart
docker compose -f deploy/compose.yml down
```

`down` stops the services and retains named volumes. Do not use
`down -v` unless you intend to delete the server database and certificates.
Back up the mailbox volume using a consistent SQLite backup or while the
mailbox service is stopped. Back up Caddy's data volume securely as well.
For an update, back up first, pull the desired code, then run
`docker compose -f deploy/compose.yml up -d --build`.

This remains a research prototype. The registration key limits new
registrations. Before opening the service to untrusted users, add rate
limits, monitoring, account recovery, operational backups and security review.
The server can see device IDs, public keys and traffic metadata. Message
bodies are encrypted by the app. Existing local or Quick Tunnel accounts use
origin-specific tokens, so a new VPS normally requires fresh registration.
