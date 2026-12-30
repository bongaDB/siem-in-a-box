# SIEM-in-a-box

A one-command Wazuh SIEM stack (manager + indexer + dashboard) plus an **attack
simulator** that generates failed logins, suspicious process executions, and
file-integrity changes, with custom Wazuh rules pre-wired to detect them.

Built on the **official `wazuh-docker` single-node stack, v4.14.7**
([upstream](https://github.com/wazuh/wazuh-docker)), with secrets externalised to
`.env`, healthchecks on every service, custom rules/decoders, and the simulator
container added.

## Stack

```
                         docker compose network
   ┌──────────────────────────────────────────────────────────────┐
   │                                                                │
   │   attack-simulator ──writes──> sim_logs volume ──┐             │
   │        │        └──writes──> fim_data volume ──┐  │            │
   │        │                                       ▼  ▼            │
   │        │                            ┌────────────────────┐    │
   │        └───(triggers alerts in)────>│  wazuh.manager     │    │
   │                                     │  1514/1515/514/55000│    │
   │                                     │  analysisd + rules  │    │
   │                                     └─────────┬──────────┘    │
   │                                     filebeat  │ (TLS)          │
   │                                               ▼                │
   │                                     ┌────────────────────┐    │
   │                                     │  wazuh.indexer      │    │
   │                                     │  9200 (OpenSearch)  │    │
   │                                     └─────────┬──────────┘    │
   │                                               ▼                │
   │                                     ┌────────────────────┐    │
   │   browser ──https://localhost──────>│  wazuh.dashboard    │    │
   │                                     │  443 -> 5601        │    │
   │                                     └────────────────────┘    │
   └──────────────────────────────────────────────────────────────┘
```

Ports exposed on the host: **443** (dashboard, HTTPS), **9200** (indexer),
**1514/1515/514-udp/55000** (manager agent + API).

## System requirements

The Wazuh indexer is OpenSearch (JVM) — this stack is memory-hungry.

| Resource | Minimum | Recommended |
| --- | --- | --- |
| RAM | 6 GB free | **8 GB+** (indexer JVM heap alone is 1 GB; see `INDEXER_JVM_HEAP`) |
| CPU | 2 cores | 4 cores |
| Disk | 15 GB free | 30 GB+ |

The host also needs `vm.max_map_count >= 262144` for the indexer:

```bash
sudo sysctl -w vm.max_map_count=262144
# persist:
echo "vm.max_map_count=262144" | sudo tee -a /etc/sysctl.conf
```

Requires Docker Engine + the Docker Compose plugin.

## Quick start

```bash
# 1. secrets
cp .env.example .env
#    edit .env and change the passwords (see "Changing passwords" below)

# 2. generate the self-signed TLS certificates (one-off)
docker compose -f generate-indexer-certs.yml run --rm generator

# 3. bring the whole stack up
docker compose up -d

# 4. watch it come healthy (first start takes a few minutes)
docker compose ps
```

When the services report healthy, open **https://localhost** and log in with the
dashboard credentials (default `admin` / the `INDEXER_PASSWORD` from your `.env`).
Accept the self-signed certificate warning.

The `attack-simulator` container runs automatically once the manager is healthy
and fires all three scenarios.

## Seeing the alerts

In the dashboard:

1. Go to **Threat Hunting** (or **Security events**).
2. Make sure the time range covers the last 15 minutes.
3. Filter by rule ID:

| What | Filter | Rule(s) |
| --- | --- | --- |
| Failed SSH logins | `rule.id:5710` | built-in |
| SSH brute force (escalated) | `rule.id:100001` | custom |
| File created in monitored dir | `rule.id:100011` | custom (on 554) |
| Monitored file modified | `rule.id:100010` | custom (on 550) |
| Suspicious process | `rule.id:100020` | custom |

Re-run a scenario on demand (the simulator stays alive if `SIM_KEEP_ALIVE=true`):

```bash
docker compose exec attack-simulator /attack-simulator/simulate-failed-logins.sh 15
docker compose exec attack-simulator /attack-simulator/simulate-suspicious-process.sh
# FIM must run where the manager watches the files:
docker compose exec wazuh.manager /var/test-fim/../.. # see note below
```

> **FIM note:** syscheck watches the *manager's* `/var/test-fim`. The simulator
> shares that volume, so `simulate-fim-change.sh` run from the simulator writes
> to the same directory the manager monitors — real-time FIM alerts fire within
> seconds.

## Custom detection content

- `config/wazuh_cluster/rules/local_rules.xml` → mounted at
  `/var/ossec/etc/rules/local_rules.xml`. Rule IDs 100001/100002 (SSH),
  100010/100011 (FIM), 100020 (suspicious process). All tagged with MITRE
  ATT&CK IDs (T1110.001, T1565.001, T1059).
- `config/wazuh_cluster/decoders/local_decoder.xml` → parses the simulator's
  `SIMEVENT` lines.
- `config/wazuh_cluster/wazuh_manager.conf` → adds a real-time `<syscheck>`
  watch on `/var/test-fim` and a `<localfile>` reading the simulator's log.

## Changing passwords

The indexer password lives in **two** places that must agree:
`.env` (`INDEXER_PASSWORD`) and the password **hash** in
`config/wazuh_indexer/internal_users.yml`. To change it:

```bash
# generate a hash for your new password
docker run --rm -it wazuh/wazuh-indexer:4.14.7 \
  bash /usr/share/wazuh-indexer/plugins/opensearch-security/tools/hash.sh -p 'YourNewPassword'
# paste the hash into config/wazuh_indexer/internal_users.yml (admin + kibanaserver),
# set INDEXER_PASSWORD in .env, then:
docker compose down && docker compose up -d
```

See the Wazuh docs: *Deployment options → Docker → Change default passwords*.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| indexer container exits / `max virtual memory areas too low` | set `vm.max_map_count=262144` on the host (see above) |
| dashboard shows "Wazuh API not reachable" | the manager is still starting; wait for `docker compose ps` to show it healthy (first boot can take 2–3 min) |
| indexer unhealthy / auth errors | `INDEXER_PASSWORD` in `.env` doesn't match the hash in `internal_users.yml` — see "Changing passwords" |
| certs errors on start | you skipped step 2; run the `generate-indexer-certs.yml` generator, then `docker compose up -d` again |
| no alerts appear | check the manager ingested events: `docker compose exec wazuh.manager tail -f /var/ossec/logs/alerts/alerts.json`; verify the simulator ran: `docker compose logs attack-simulator` |
| "port 443 already in use" | another service owns 443; change the dashboard port mapping in `docker-compose.yml` to e.g. `8443:5601` |
| out of memory / containers killed | give Docker more RAM, or lower `INDEXER_JVM_HEAP` in `.env` (e.g. `512m`) |

Useful commands:

```bash
docker compose ps                        # health status
docker compose logs -f wazuh.manager     # manager logs
docker compose exec wazuh.manager /var/ossec/bin/wazuh-logtest   # test rules interactively
docker compose down                      # stop (keep data)
docker compose down -v                   # stop and WIPE all volumes
```

## Disclaimer

For **isolated lab / learning use only.** The stack ships with default, weak
credentials and a tool that generates attacker-like events. Do not expose it to
an untrusted network, and change every password in `.env` before any real use.

## Testing status

Validated statically (no stack was booted in the build environment — Docker
daemon / nested virtualization was unavailable):

- `docker compose config` resolves cleanly with `.env` populated (valid compose
  syntax, all variables interpolate, simulator + healthchecks present).
- Custom rule and decoder XML are well-formed.
- All simulator shell scripts pass `bash -n`.
- The base compose, image tags (4.14.7), ports, volume layout, and cert flow
  were taken from the official `wazuh-docker` v4.14.7 release, not written from
  memory. Base Wazuh rule IDs (5710 sshd, 550/554 syscheck, 5763 brute-force
  correlation) were confirmed against the Wazuh documentation.

Boot it on a host with Docker and ≥8 GB RAM to run end-to-end; follow the
Quick start and watch `docker compose ps` go healthy.

## License

Configuration and scripts: MIT. Bundled Wazuh config derives from the official
`wazuh-docker` repository (GPLv2 / Apache-2.0 as upstream).
