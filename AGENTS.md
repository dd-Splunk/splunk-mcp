# AGENTS.md

Repo-specific guidance for AI agents and contributors working in `splunk-mcp`. Human documentation index: **`docs/README.md`** (`docs/poc/` stack · `docs/s4r/` workshop).

## What this repo is

- **Purpose**: local PoC that runs **Splunk Enterprise** in Docker and exposes **Splunk MCP Server** on `https://localhost:8089/services/mcp`.
- **Client bridge**: **Claude Desktop**, **Claude Code**, and **Cursor** use **`npx mcp-remote`** to `https://localhost:8089/services/mcp` (token minted at `make update-mcp-client` after **`splunk-init`** completes; stored only in the mode-600 header file **`~/.config/splunk-mcp/headers`**, which client configs pass to **`mcp-remote --header-file`**). See `make update-mcp-clients` or `make update-mcp-client MCP_CLIENT=…`. **SE / presales**: **`docs/poc/PRESALES.md`**.
- **Sample app**: **`SA-S4R`** (UI label **Splunk4Rookies**) — installed from the GitHub **`latest`** **`SA-S4R.spl`** (Eventgen traffic, lookups). Workshop hub: **`docs/s4r/README.md`**. SPL runbook: **`docs/s4r/SPL-CATALOG.md`**. Data: **`docs/s4r/SA-S4R-APP.md`**. Dashboard build spec: **`docs/s4r/DASHBOARD.md`**. Agents: **`docs/s4r/AGENTS.md`** + **`.cursor/agents/`**.

## Scope (in / out)

| In scope | Out of scope |
| -------- | ------------ |
| **Splunk Enterprise** in Docker on the laptop (`localhost:8089`) | **Splunk Cloud** MCP (`*.splunkcloud.com`, OAuth, staging/prod Cloud stacks) |
| Encrypted bearer token via **`make update-mcp-clients`** → **`https://localhost:8089/services/mcp`** | Cloud MCP client config, Cloud OAuth setup, or mixing Cloud tokens into **`.env`** / this repo’s **`make up`** flow |
| **SA-S4R** workshop, local presales demo | Customer Cloud presales runbooks (use [Splunk product docs](https://help.splunk.com/en/splunk-cloud-platform/mcp-server-for-splunk-platform/2.0/about-mcp-server-for-splunk-platform) instead) |

Do not add Cloud MCP testing, endpoints, or secrets-handling paths to this repo unless scope explicitly changes.

## Golden rules (don’t break these)

- **Never commit secrets**:
  - `.env` (admin password, Splunkbase creds, splunker password; `chmod 600`; start from tracked **`.env.example`**)
  - `.cursor/mcp.json` and `.mcp.json` (Claude Code project config): gitignored and **`chmod 600`**. Current configs hold only the header-file path, but configs written before **`--header-file`** carry the token inline; **`make update-mcp-clients`** migrates them
  - The header file (**`~/.config/splunk-mcp/headers`**) holds the live bearer token; it lives outside the repo so a cloud-synced clone does not upload it
- **Never commit a Splunk license.** The optional license goes in gitignored **`licenses/splunk.lic`** (`licenses/README.md` is the only tracked file there); **`make up`** loads it via **`SPLUNK_LICENSE_URI`** and **`make license`** reports the active license. Do not print its contents or signature.
- **Do not paste tokens/passwords** into issues, PRs, or logs.
- **Keep secrets out of process arguments** (any local user can read them with `ps`): admin REST calls use **`splunk_curl`** from **`scripts/splunk-api-env.sh`**, never `curl -u admin:…`; MCP clients use **`mcp-remote --header-file`**. **`make test`** catches `curl -u` with **`SPLUNK_ADMIN_PASSWORD`**.
- **Keep changes idempotent**: `make up` / `splunk-init` should be safe to run repeatedly.

## How the stack boots

- **`make up`**: runs **`scripts/compose-up.sh`** → **`docker compose up -d`** with secrets from gitignored **`.env`**, or from the process environment when that file is absent. After **`splunk-init`** exits **0**, **`make update-mcp-clients`** (via **`update-all`**, default **`MCP_UPDATE_ON_BOOT="cursor claude-code"`**) mints one token into the header file, points client configs at it, and revokes the superseded ones. Workshop MCP tools are registered inside **`splunk-init`**. See **`Makefile`** for exact behavior.
- **`compose-up.sh`** requires non-empty **`SPLUNK_ADMIN_PASSWORD`**, **`SPLUNKBASE_USER`**, **`SPLUNKBASE_PASS`**, and **`SPLUNK_SPLUNKER_PASSWORD`**, then **`scripts/wait-splunk-init.sh`** blocks until **`splunk-init`** exits **0**.
- **`make down`**, **`make clean`**: **`scripts/mcp-client.sh park all`** first (removes **`splunk-mcp-server`** from client configs so Cursor does not reconnect with stale tokens during boot); then **`docker compose down`**. No project secrets required for park/down.
- **`make logs`**, **`make restart`**, **`make status`**, **`make pull`**: plain **`docker`** / **`docker compose`** only—no project secrets required. Use **`make pull`** to update images: the Makefile exports **`SPLUNK_IMAGE`** and **`TZ`** from **`config.env`**, which a bare **`docker compose pull`** / **`docker compose config`** does not read (Compose auto-loads only **`.env`**), so those fail with "required variable SPLUNK_IMAGE is missing a value".
- Bearer tokens from **`make update-mcp-clients`** are written only to the header file (**`SPLUNK_MCP_HEADER_FILE`**, default **`~/.config/splunk-mcp/headers`**, mode 600), not to client configs or the repo. **`make down`** deletes it.
- **Secrets:** gitignored **`.env`** from **`.env.example`** (Compose auto-loads it). On macOS, **`make env`** (**`scripts/env-from-keychain.sh`**) builds it from keychain items **`S4R-demo`** + **`splunkbase`**; **`make up`** does that when `.env` is missing. CI can export the same four variables instead. Image and timezone are tracked in **`config.env`**, not in `.env`.
- **`splunk-init`** runs **`scripts/setup-splunk.sh`** after **`so1`** is healthy.

## What `scripts/setup-splunk.sh` does

Splunk REST bootstrap (see **`docs/poc/CONFIGURATION.md` § Appendix: setup-splunk.sh** for detail):

- MCP dev: **`ssl_verify=false`** on the Splunk MCP Server app (local dev only).
- **SA-Eventgen**: enables the default modular input (**required**). **`splunk-init` fails** if the app is missing or the modinput stays disabled.
- **Identity**: Splunk role **`mcp_user`** with capabilities **`mcp_tool_execute`**, **`s4r_workshop_control`**, and **`list_introspection`** (KV Store stats for `splunker`); user **`splunker`** with roles **`user`** + **`mcp_user`** + **`s4r_user`**. **`s4r_user`** is defined by SA-S4R (no capability of its own, skipped with a warning if the installed app lacks it), and **`scripts/register-s4r-mcp-tools.sh`** limits the five **`SA-S4R_*`** tools to it with Tool Role Policies, so other **`mcp_user`** holders do not see them. REST calls use **`admin`**. Host, port, and those account names are the defaults in **`scripts/splunk-api-env.sh`**. **`compose.yml`** sets **`SPLUNK_HOST=so1`** on **`splunk-init`** only.
- **Password**: the `splunker` password is provided via **`SPLUNK_SPLUNKER_PASSWORD`** (env).

**Not** in this script: MCP token minting (**`scripts/mint-mcp-token.sh`**, after init) or **`claude_logs`** index/file monitors. SA-S4R MCP tool registration **is** in this script: it runs **`scripts/register-s4r-mcp-tools.sh`** before exiting. Optional ingestion: enable the bind mount in **`compose.yml`**, create the index and monitor in Splunk—**`docs/poc/CONFIGURATION.md`**.

## Client configuration scripts

- **`scripts/mcp-client.sh update <claude\|claude-code\|cursor>`** — add or refresh one client; same as **`update-all <client>`** (mints one token, refreshes every other configured client, revokes older tokens)
- **`scripts/mcp-client.sh update-all [clients…]`** — one mint, write all listed clients (default: cursor claude claude-code); used by **`make update-mcp-clients`** and **`make up`** (**`MCP_UPDATE_ON_BOOT`**, default **`cursor claude-code`**); also refreshes any other configured client, then revokes superseded tokens via **`scripts/prune-mcp-tokens.sh`**
- **`scripts/mcp-client.sh park <client\|all>`** — remove **`splunk-mcp-server`** from client configs (no secrets); **`park all`** also deletes the header file; **`make down`** calls this automatically
- **`scripts/mcp-client.sh verify <client\|all>`** — config check + Splunk MCP `tools/list` using the header file each client config points at (no new mint; `make verify-mcp-remote` defaults to **`all`**, which skips clients without a **`splunk-mcp-server`** entry)
- **Client configs** store the **absolute path** to **`npx`** (GUI apps often lack Homebrew on `PATH`). Override at update time: **`MCP_NPX_COMMAND=/full/path/to/npx`**.

## Cursor skills (project)

Slash-only (`disable-model-invocation: true`) so skill bodies are **not** loaded into every chat. Invoke explicitly.

| Skill | Invoke | Execution |
| ----- | ------ | --------- |
| **`usage`** | `/usage` | Static **SA-S4R_*** routing + short make list. No live checks unless asked. |
| **`demo-prep`** | `/demo-prep` | `make demo-prep` (Splunkbase pins + status + verify) → **`SA-S4R_query_nk_demo_state`** (+ **`SA-S4R_validate_nk_attack_traffic`** if threat) → **`make mcp-auth-failures`** |

Workshop agent **roles** remain in **`.cursor/agents/`** (not skills). Do not duplicate Makefile/`AGENTS.md` into skill bodies.

## Quick verification

| Question | Command / check |
| -------- | ----------------- |
| Stack healthy? | `make status` — **`splunk-init`** line + **Splunk is ready ✓**; exits non-zero if init failed or Splunk is running but API not ready (exits **0** when stack is stopped) |
| Image, timezone, and secrets loaded? | `make config` — resolved `compose.yml` like `docker compose config`; set secrets print as `<set>`, missing ones as `""` with a warning (no `.env` needed; `make config STRICT=1` exits non-zero when any is missing) |
| MCP client path OK? | `make verify-mcp-remote` (all clients) or `make verify-mcp-remote MCP_VERIFY_CLIENT=cursor` |
| Active Splunk license? | `make license` — group, type, quota, status, expiry via `splunk_curl` (needs the stack up) |
| Docker-free tests? | `make test` — MCP config shape, secret loader, token mint and prune, admin curl auth, MCP auth stats, SA-S4R mode parse, CIM Web mapping, `s4r_user` role and tool policy (no Splunk) |
| Pre-demo / both checks? | `make demo-prep` (Splunkbase pins + status + verify + warm-stack reminder) or `make verify` (status then verify only) |
| Init failed? | `docker logs splunk-init` (see **`docs/poc/TROUBLESHOOTING.md`**) |
| Eventgen modinput? | `curl -k -u admin "https://localhost:8089/servicesNS/nobody/SA-Eventgen/data/inputs/modinput_eventgen/default?output_mode=json"` |
| S4R workshop mode? | **`SA-S4R_query_nk_demo_state`** (MCP) or `make s4r-attack-nk-status` (shell) — infrastructure (default) vs NK threat; see **`docs/s4r/SA-S4R-APP.md`** · **`docs/s4r/MCP-TOOLS.md`** |
| S4R agentic demo? | **`demo-slides/s4r-demo-slides.md`** (Marp — `make marp-preview`); script **`demo-slides/S4R-DEMO.md`**; build notes **`demo-slides/README.md`** |

## Makefile knobs

- **`ENV_OUT`**: secret file to source (default **`.env`**)
- **`DC`**: docker compose command
- **`MCP_CLIENT`**, **`MCP_VERIFY_CLIENT`**, **`MCP_UPDATE_ON_BOOT`**: single-client update/verify (default **`cursor`** / **`all`**); boot-time client list for **`make up`** (default **`cursor claude-code`**; add **`claude`** for Claude Desktop)
- **`SPLUNK_MCP_ENDPOINT`**, **`SPLUNK_MCP_TLS_INSECURE`**, **`MCP_NPX_COMMAND`**, **`SPLUNK_MCP_HEADER_FILE`**, **`MCP_REMOTE_PACKAGE`** (default `mcp-remote@0.15.2`): see **`docs/poc/CONFIGURATION.md`**
- **`SA-S4R_*` MCP tools** (preferred for workshop mode): **`SA-S4R_query_nk_demo_state`**, **`SA-S4R_apply_nk_demo_state`**, etc. — **`docs/s4r/MCP-TOOLS.md`**
- **`s4r-attack-nk-enable`** / **`s4r-attack-nk-disable`** / **`s4r-attack-nk-status`**: shell fallback via Splunk config REST (reloads Eventgen; on reload failure follow the printed hint: **`make restart`**, or **`make up`** if Eventgen was left disabled) — **`docs/s4r/SA-S4R-APP.md`**
- Editing **`s4r_mcp_tools.json`**: **`make up`** starts the exited **`splunk-init`** container again and re-registers tools. A full **`make down && make up`** is fine too.

## Common failure modes

- **“User lacks required mcp_tool_execute capability”** — Role **`mcp_user`** missing the capability. Re-run setup or POST **`capabilities=mcp_tool_execute`** to **`/services/authorization/roles/mcp_user`** (see **`scripts/setup-splunk.sh`**).
- **`SA-S4R_*` tools missing from `tools/list`, or HTTP 403 “Role not permitted for this tool”** — The user lacks role **`s4r_user`**, which the tools are limited to (Tool Role Policies; `admin` bypasses them). Add the role to the user. If **`splunker`** itself lost the tools, `docker logs splunk-init` for “Role s4r_user not found” (SA-S4R older than 2.0.0 in an existing volume): **`make clean-y && make up`**.
- **`splunk-init` exited non-zero** — **`make status`** prints **`FAILED (exit N)`**; Splunk may still be up but roles/token/MCP setup incomplete. **`docker logs splunk-init`**, then **`make down && make up`** or fix env and re-run init.
- **`so1` unhealthy / `Errno 30` on SA-S4R** — The app is installed from the GitHub **`.spl`**, not a bind mount. Do not add a **`:ro`** bind of the app tree; Splunk **chowns** that path. Recover with **`./scripts/compose-up.sh`** (or **`make up`**). Bare **`docker compose up`** without **`.env`** blanks Splunkbase creds. Details: **`docs/poc/TROUBLESHOOTING.md`**.
- **`mcp_token` “Unknown resource” / mint hangs** — The Splunk MCP Server app is 2.1+ (token API moved to **`/services/mcp_token/tokens`** and **`/key-pair`**) but the checked-out scripts are older, or the key pair expired. **`docs/poc/TROUBLESHOOTING.md`**.
- **`wait-splunk-init` looping on `created`** — `splunk-init` never starts until `so1` is healthy. Kill the wait; do not let it run 180 attempts.
- **No data in `claude_logs`** — This repo does not create that index or inputs. Confirm bind mount, index, and monitor in Splunk (**`docs/poc/CONFIGURATION.md`**).
- **MCP client cannot find `npx`** (Claude Desktop / GUI) — Re-run **`make update-mcp-client`** from a shell with Node on PATH, or set **`MCP_NPX_COMMAND`**.

## Change discipline

- Prefer small commits; keep **`make up`**, **`make status`**, **`make verify-mcp-remote`**, **`make test`** working.
- When changing **`Makefile`**, **`compose.yml`**, or **`scripts/setup-splunk.sh`**, update **`docs/poc/CONFIGURATION.md`**, **`docs/poc/ARCHITECTURE.md`**, and/or **`docs/poc/TROUBLESHOOTING.md`** as needed. For wider rollout decisions, see **`docs/poc/GRADUATION.md`**.
- Lint before push: **`pre-commit run --all-files`** (**gitleaks**, **shellcheck** on **`scripts/*.sh`** and **`tests/*.sh`**, **markdownlint-cli2** on Markdown) then **`make test`**. Requires **shellcheck** on PATH (`brew install shellcheck`) and **Node/npx**. Auto-fix Markdown: `npx --yes markdownlint-cli2 --fix`.
- **Commit with the GitHub noreply email, or the push is rejected.** The repo owner’s account blocks pushes whose commits carry a private address (`remote: … push declined due to email privacy restrictions`). Set it once per clone: **`git config user.email "8384346+dd-Splunk@users.noreply.github.com"`** (pattern **`<id>+<login>@users.noreply.github.com`**, shown at github.com/settings/emails). Check **`git log -1 --format=%ae`** before pushing; fix a commit that is already made with **`git commit --amend --no-edit --reset-author`**. Do not turn off the GitHub setting to get around it. Details: **`docs/poc/DEVELOPER_GUIDE.md`** § Commit identity.
- **SA-S4R Splunk app:** Compose installs the GitHub **`latest`** **`.spl`** (no app bind mount). Direct Splunk UI customizations (nav, views, field extractions, saved searches) belong in the installed app’s **`local/`** only — **never** in **`default/`**. See **`docs/s4r/SA-S4R-APP.md`** § **`default/` vs `local/`** and § Workshop objects in `local/`.
- **License:** contributions are under **[LICENSE](LICENSE)** (MIT).

## CI

GitHub Actions: **`ci.yml`** (**gitleaks** full history + **pre-commit**: **gitleaks**, **shellcheck** + **markdownlint**, then **`make test`**) on pushes/PRs to **`main`** / **`master`**; **`package-s4r.yml`** builds **`SA-S4R.spl`** on SA-S4R path changes (push or PR) and publishes the PoC **`latest`** release **only from `main`/`master`**. See **`docs/poc/CI_CD.md`** for triggers, permissions, and PoC limitations.

## Cursor Cloud specific instructions

This section is for cloud agents running in the Cursor Cloud VM (Docker-in-Docker inside a Firecracker microVM). Runtime state **does not persist across a fresh VM boot** — run bootstrap before `make up`.

### Quick start

1. **Secrets:** set Cursor Cloud secrets **`SPLUNKBASE_USER`** and **`SPLUNKBASE_PASS`**. Bootstrap writes gitignored **`.env`** and generates admin and splunker passwords when those are not already set.
2. Bootstrap (idempotent per boot):

   ```bash
   ./scripts/cloud-bootstrap.sh
   # or: make cloud-bootstrap
   ```

3. Start the stack:

   ```bash
   make up
   make verify
   ```

**Options:** `--wipe` reformats the ext4 Splunk data mount and removes Compose volumes (required when changing Splunk major versions — otherwise KVStore can stay `failed`). `--image splunk/splunk:9.3.2` skips the fake-cgroup workaround. `--force-env` recreates gitignored `.env`. See `./scripts/cloud-bootstrap.sh --help`.

The script writes gitignored **`docker-compose.override.yml`** (ext4 bind mount for `so1-var`; fake cgroup mount for Splunk **10.x**) and **`.env`** (generated admin/splunker passwords + Splunkbase creds from secrets). Default image: **`splunk/splunk:10.6.1`**.

### What the bootstrap script does

- **Docker daemon** — not auto-started (no systemd). Starts `dockerd`, fixes socket permissions, runs `hello-world`.
- **ext4 loopback** — Splunk rejects overlay/tmpfs (`unusable filesystem`). Backs `/opt/splunk/var` via `/mnt/splunkdb` ← `/splunkdb.img` (25G default).
- **Splunk 10.x cgroup workaround** — `splunk/splunk:10.x` crashes without a fake cgroup-v2 tree bind-mounted at `/sys/fs/cgroup:ro` (see script). **9.3.2** uses `cgroup: host` instead (no fake tree).
- **`.env` + override** — see quick start above.

### Manual reference (if not using the script)

<details>
<summary>Expand manual commands</summary>

- Docker: `sudo bash -c 'dockerd >/tmp/dockerd.log 2>&1 &'` then `sudo chmod 666 /var/run/docker.sock`
- ext4: see `ensure_splunkdb_mount` in `scripts/cloud-bootstrap.sh`
- Fake cgroup: see `ensure_fake_cgroup` in `scripts/cloud-bootstrap.sh`
- Override + `.env`: see `write_compose_override` / `write_env_file` in `scripts/cloud-bootstrap.sh`

</details>

### After `make up`

- **MCP token:** `make update-mcp-client MCP_CLIENT=cursor` (writes gitignored `.cursor/mcp.json`). Drive the endpoint with **`npx mcp-remote`** (session handshake); raw `curl` is unreliable for tool execution.
- **Lint:** `pre-commit run --all-files` — **gitleaks**, `shellcheck` (system) + `pre-commit` on `~/.local/bin` PATH; `markdownlint-cli2` via `npx`.
