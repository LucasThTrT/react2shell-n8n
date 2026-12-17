# How to run the demo: React2Shell → n8n lab

A local, isolated lab for an internal security hackathon. It runs two intentionally
vulnerable Vulhub services on two Docker networks, so that a later exercise can chain them:
a public-facing Next.js front and an internal n8n automation server.

This folder only builds and validates the network. It contains no exploit steps.

## What the lab is

| Service | Role | Vulhub source | CVE | Image | Networks / IP | Published |
|---|---|---|---|---|---|---|
| `payment-api` | entry (front) | `vulhub/react/CVE-2025-55182` | CVE-2025-55182 (React2Shell) | `vulhub/nextjs:15.5.6` | dmz 172.30.10.10, internal 172.30.20.10 | `127.0.0.1:3000` |
| `automation` | pivot target | `vulhub/n8n/CVE-2026-21858` | CVE-2026-21858 (Ni8mare) | `vulhub/n8n:1.65.0` | internal 172.30.20.20 | nothing |

```
            Host (127.0.0.1)
                  │
                  │ 127.0.0.1:3000 → 3000
                  ▼
  ┌──────────────────── dmz  172.30.10.0/24 (bridge) ────────────────────┐
  │                                                                        │
  │   ┌───────────────────────────────┐                                    │
  │   │ payment-api                   │ 172.30.10.10                       │
  │   │ Next.js 15.5.6                │                                    │
  │   │ CVE-2025-55182                │                                    │
  │   └───────────────┬───────────────┘                                    │
  └───────────────────┼────────────────────────────────────────────────────┘
                      │ 172.30.20.10   (only container on both networks)
  ┌───────────────────┼── internal  172.30.20.0/24 (internal: true, no Internet) ─┐
  │                   ▼                                                            │
  │   ┌───────────────────────────────┐                                            │
  │   │ automation                    │ 172.30.20.20                               │
  │   │ n8n 1.65.0  :5678 (not published to the host)                              │
  │   │ CVE-2026-21858                │                                            │
  │   └───────────────────────────────┘                                            │
  └────────────────────────────────────────────────────────────────────────────────┘
```

- `payment-api` is the only container reachable from the host, and only on `127.0.0.1`.
- `automation` has no published port. It can only be reached from `payment-api`, at
  `http://automation:5678`.
- The `internal` network has no Internet egress.
- The n8n image creates its admin account and an active form at `/form/vulnerable-form`
  on first start (see the Vulhub README for that environment).

Files:

```
docker-compose.yml        the lab (project name: escape-cve-demo)
.env.example              DEMO_BIND (host address for port 3000)
scripts/up.sh             start and wait for healthchecks
scripts/down.sh           stop and remove containers and networks (keeps images)
scripts/reset.sh          clean state: down -v, then up again
scripts/check-isolation.sh  topology and isolation checks (PASS/FAIL table)
```

## Prerequisites

- Docker with Compose v2 (`docker compose version`).
- Port 3000 free on the host.
- Subnets 172.30.10.0/24 and 172.30.20.0/24 unused by other Docker networks.

## Start

```bash
scripts/up.sh
```

The scripts work from any directory. Raw equivalent, from this folder:

```bash
docker compose up -d --wait
```

Then open <http://127.0.0.1:3000>. `--wait` returns once both healthchecks pass. n8n's own
setup (admin account and form) continues for about 30 to 60 s after that, longer on arm64
hosts (emulation). Follow it with `docker compose logs -f automation`.

To change the bind address, copy `.env.example` to `.env`. Keep `127.0.0.1` unless you are on
an isolated network.

## Verify

```bash
scripts/check-isolation.sh
```

It sends only plain GET requests and checks:

1. The host gets an HTTP answer from `http://127.0.0.1:3000`.
2. `automation` has no published port, and the host cannot reach `127.0.0.1:5678`.
3. `payment-api` is published only on `DEMO_BIND` (127.0.0.1), never on 0.0.0.0.
4. From inside `payment-api`, `http://automation:5678/healthz` answers (the pivot path exists).
5. From inside `automation`, `https://1.1.1.1` is unreachable within 5 s.
6. `payment-api` is the only container attached to both networks.
7. IPs: `payment-api` 172.30.10.10 and 172.30.20.10, `automation` 172.30.20.20.

A passing run looks like this and exits with code 0 (non-zero if any check fails):

```
RESULT  CHECK                           DETAIL
------  ------------------------------  ------
PASS    1 host -> payment-api :3000     HTTP 200 on http://127.0.0.1:3000
PASS    2 automation not published      docker port empty, 127.0.0.1:5678 unreachable
PASS    3 payment-api bind              3000/tcp -> 127.0.0.1:3000
PASS    4 payment-api -> automation     HTTP 200 {"status":"ok"}
PASS    5 automation no egress          fetch https://1.1.1.1 failed: ENETUNREACH
PASS    6 dual-homed containers         only payment-api on escape-cve-demo_dmz + escape-cve-demo_internal
PASS    7 IP addresses                  payment-api 172.30.10.10 / 172.30.20.10, automation 172.30.20.20

All checks passed.
```

## Stop and reset

```bash
scripts/down.sh     # stop, remove containers and networks, keep images
scripts/reset.sh    # clean state between demo runs (removes volumes, starts again)
```

Optional, to also remove the images:

```bash
docker image rm vulhub/nextjs:15.5.6 vulhub/n8n:1.65.0
```

## Troubleshooting

- **Port 3000 busy**: find the process with `lsof -nP -iTCP:3000 -sTCP:LISTEN` and stop it.
  Or change the host port in `docker-compose.yml` (`"${DEMO_BIND:-127.0.0.1}:<port>:3000"`)
  and update check 1 in `scripts/check-isolation.sh`.
- **Subnet conflict** (`Pool overlaps with other one on this network`): list the subnets in use
  with `docker network inspect $(docker network ls -q) -f '{{.Name}} {{range .IPAM.Config}}{{.Subnet}}{{end}}'`.
  Pick two free /24s and update the subnets and IPs in `docker-compose.yml`, check 7 in
  `scripts/check-isolation.sh`, and this README.
- **arm64 hosts (Apple Silicon)**: both images are published for `linux/amd64` only. The compose
  file sets `platform: linux/amd64`, so Docker runs them under emulation (Rosetta or QEMU).
  Startup is slower but works. In Docker Desktop, enable "Use Rosetta for x86_64/amd64
  emulation" for better speed.
- **Slow n8n start**: `docker compose logs -f automation`. Setup is done when the log shows the
  admin account and workflow being created. If `up.sh` times out, run it again: the healthcheck
  allows a 60 s start period plus 12 retries.

## Safety warning

These images are intentionally vulnerable (remote code execution). Never set `DEMO_BIND` to
`0.0.0.0` on a shared network, never expose the lab to the Internet, and stop it with
`scripts/down.sh` when you are not using it.
