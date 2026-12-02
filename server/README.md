# Pawlet LLM Proxy Server

Attestation-gated proxy for bank SMS classification. Holds an OpenRouter API key and admits only Android installs that pass Play Integrity attestation. Sideloaded builds that cannot attest instead fetch a prompt bundle and call OpenRouter directly with their own key.

## Endpoints

| Method | Path                 | Auth      | Purpose                                                     |
|--------|----------------------|-----------|-------------------------------------------------------------|
| GET    | `/healthz`           | None      | 200 `ok` only if SQLite answers; 503 `database_unavailable` otherwise |
| GET    | `/v1/challenge`      | None      | Issue a single-use challenge for integrity verification    |
| POST   | `/v1/session`        | Challenge | Consume challenge + integrity token, return session JWT    |
| POST   | `/v1/classify`       | JWT       | Classify bank SMS via OpenRouter (attested installs only)  |
| POST   | `/v1/model-stats`    | JWT       | Store daily counts of how the on-device model handled messages (proxy-mode installs) |
| GET    | `/v1/prompt-bundle`  | None      | Fetch prompt templates for client-side classification      |

## Admin dashboard

A separate binary, `pawlet-admin`, serves the owner-only dashboard over the same database.
See [docs/admin.md](docs/admin.md).

## Configuration

All configuration is via environment variables. See [.env.example](./.env.example) for the full list with defaults.

**CRITICAL:** `CERT_SHA256_DIGESTS` must contain the **Play app-signing** certificate digest from the Play Console, NOT the upload certificate. Using the upload digest will reject every genuine install. This is the single easiest thing to get wrong.

Required variables:
- `OPENROUTER_API_KEY`
- `JWT_SECRET` (minimum 32 bytes)
- `GOOGLE_SERVICE_ACCOUNT_JSON` (path to service account JSON file)
- `CERT_SHA256_DIGESTS` (comma-separated SHA-256 digests)

## Privacy

Message content is never written to disk and never logged. The logging middleware has no access to request bodies by construction. Log lines carry only:
- 8-character install hash prefix (anonymous)
- Timestamp
- HTTP status
- Latency
- Token counts (for `/v1/classify`)

The SQLite database holds anonymous install hashes, usage counters, a summary of each install's latest Play Integrity verdict (app version, device tier, licensing, Android SDK level), the days each install attested, and daily aggregate outcome counters. No message content, device identifiers, or personally identifiable information is persisted. See [docs/metrics.md](docs/metrics.md).

## Development

**Running tests:**
```bash
go test ./... -race -count=1
```

**Building:**
```bash
go build ./cmd/pawletd
```

**Running locally:**
```bash
# Create .env from .env.example and populate required variables
cp .env.example .env
# Edit .env with real values

# Place your Google service account JSON at ./service-account.json
# or update GOOGLE_SERVICE_ACCOUNT_JSON in .env

./pawletd
```

**Note:** Debug Android builds use `applicationIdSuffix = ".debug"` so they will never pass attestation. Test with release-signed APKs or use `DEV_SHARED_SECRET` for local bypass (development mode only).

## Deployment

Production runs on a VPS with [Kamal](https://kamal-deploy.org), behind kamal-proxy, which
other apps on the VPS share. Two Kamal apps, both run from `server/`:

| App | Config | Host |
| --- | --- | --- |
| `pawlet` (pawletd) | `config/deploy.yml` | `pawlet.muhib.me` |
| `pawlet-admin` | `config/deploy.admin.yml` | `admin.pawlet.muhib.me` |

kamal-proxy terminates TLS (Let's Encrypt) and routes each host to its container. Containers
publish no ports. `docker-compose.yml` is for local use only.

**Env:** each app reads its env file on the VPS (`server/.env`, `server/admin.env`) through
`env-file` in its config. Docker reads these files, not Compose, and takes each line literally:
**no quotes, no comments after a value**, or they become part of the value. Unlike Compose,
Docker doesn't expand `$`, so values with `$` (the admin's password hash) need no quoting. After
editing a file, redeploy that app (run the workflow by hand); containers read it only when they
are created.

**Data:** `server/data` (SQLite) and `server/service-account.json` are bind-mounted into the
containers, which run as uid/gid `1000:1000`.

**Client IP and `TRUSTED_PROXY_CIDR`:** kamal-proxy sets `X-Forwarded-For` to the client's
address, and pawletd honours it only when the immediate peer is inside `TRUSTED_PROXY_CIDR`.
The peer is kamal-proxy on the `kamal` Docker network, which the default `172.16.0.0/12` covers
as long as that network's subnet is inside it (`docker network inspect kamal`). The DNS records
point straight at the VPS; behind a CDN, the peer's address would be the CDN's instead.

Verify after deploying: trip the challenge rate limit and check the log line.

```bash
for i in $(seq 1 70); do curl -s -o /dev/null https://pawlet.muhib.me/v1/challenge; done
docker logs $(docker ps -q --filter label=service=pawlet) 2>&1 | grep "challenge rate limit"
```

The `ip` field must show the real client address. If it shows a `172.x` address, `X-Forwarded-For`
is not being trusted and every client shares one rate-limit bucket.

### Continuous deployment

Merges to `main` that touch `server/` or `dashboard/` run `.github/workflows/server-deploy.yml`:

1. **checks**: format, vet, lint and tests, the same checks pull requests run.
2. **build**: pushes `ghcr.io/ahmedsadman/pawlet-server` and `ghcr.io/ahmedsadman/pawlet-admin`,
   tagged with the commit SHA and `latest`, labelled with their Kamal service names.
3. **deploy**: `kamal deploy --skip-push --version <sha>` for pawletd, then for the admin. Kamal
   pulls the image, starts it, waits for `/healthz`, switches traffic, then stops the old
   container (pawletd gets 40 seconds to flush its counters). pawletd's deploy is hard; the
   admin's is soft, so it never blocks pawletd. The flushers only add to the stored counts, so
   the old and new pawletd briefly running together lose nothing. The new one reads today's quota
   counts once at startup, though, so calls the old one admits after that can briefly push an
   install past its daily cap.
4. **health check**: fails the run if `https://pawlet.muhib.me/healthz` does not answer within
   about 25 seconds; the admin's check only warns.

A manual run (Actions, Run workflow) can deploy any branch.

Running Kamal yourself (logs, rollback) needs Kamal 2.12.0 and, in your shell, `SERVER_IP` and
`KAMAL_REGISTRY_PASSWORD` (a GitHub token with `read:packages`). From `server/`:

```bash
kamal app logs -c config/deploy.yml
kamal rollback <full commit sha> -c config/deploy.yml   # Kamal keeps the last 5 containers
```

One-time setup:
- Repository secrets `SERVER_IP` and `SSH_PRIVATE_KEY`, for the `deploy` user, who must be able
  to run Docker.
- On the VPS, in `/home/deploy/pawlet/server`: `.env` from `.env.example`, `admin.env` from
  `admin.env.example`, `service-account.json`, and `mkdir -p data`.
- kamal-proxy on the VPS (the first Kamal deploy of any app starts it).

## Backups

The database is bind-mounted at `server/data/pawlet.db`, owned by your host
user, so no `sudo` or `docker cp` is needed to reach it. It holds only:
- Anonymous install hashes (SHA-256 of the random per-install ID), ban flags, and each
  install's latest verdict summary
- Daily usage counters, session days, and daily aggregate outcome counters
- The effective limits pawletd published at startup

Challenge nonces are **not** in the database — they live in memory with a
2-minute TTL and are deliberately lost on restart.

### Use sqlite3 `.backup`, not `cp`

The database runs in WAL mode, so recent writes sit in `pawlet.db-wal` until a
checkpoint. Copying `pawlet.db` on its own yields a file with **no tables**.
Copying all three files together is racy against a running service.

`.backup` uses SQLite's online backup API and is safe while the service runs:

```bash
sqlite3 server/data/pawlet.db ".backup /backup/pawlet-$(date +%F).db"
```

Verify before trusting it:

```bash
sqlite3 /backup/pawlet-$(date +%F).db "select count(*) from installs"
```

Retention: keep at least a week. The install table refills as clients
re-attest, but the history behind the stats — daily usage, session days and
outcome counters — exists nowhere else, so a backup is the only way to get it
back.
