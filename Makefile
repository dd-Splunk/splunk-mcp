SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c

.DEFAULT_GOAL := help

DC ?= docker compose
ENV_OUT ?= .env
MCP_CLIENT ?= cursor
MCP_VERIFY_CLIENT ?= all
MCP_CLIENTS := cursor claude claude-code
MCP_UPDATE_ON_BOOT ?= cursor claude-code

include config.env
export ENV_OUT DC SPLUNK_IMAGE TZ

.PHONY: help env up down restart pull clean clean-y logs status config demo-prep verify cloud-bootstrap \
	park-mcp-clients update-mcp-clients update-mcp-client verify-mcp-remote mcp-auth-failures \
	s4r-attack-nk-enable s4r-attack-nk-disable s4r-attack-nk-status \
	check-splunkbase-pins license marp-preview marp-serve marp-html test

help: ## Show targets
	@awk 'BEGIN {FS = ":.*##"; printf "Splunk MCP PoC\n\n"} \
		/^[$$()% a-zA-Z_-]+:.*?##/ { printf "  make %-22s %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

env: ## Write .env from macOS keychain items S4R-demo + splunkbase (ENV_FORCE=1 overwrites)
	@./scripts/env-from-keychain.sh $(if $(ENV_FORCE),--force)

up: ## Start stack (splunk-init registers S4R tools) and mint MCP client token
	@echo "Starting Splunk with MCP Server app..."
	@./scripts/compose-up.sh
	@echo ""
	@echo "Updating MCP client configs ($(MCP_UPDATE_ON_BOOT); one mint)..."
	@./scripts/mcp-client.sh update-all $(MCP_UPDATE_ON_BOOT)
	@echo ""
	@echo "Splunk Web UI:  https://localhost:8000"
	@echo "Splunk MCP API: https://localhost:8089/services/mcp"

down: ## Park MCP clients and stop containers (no secrets required)
	@./scripts/mcp-client.sh park all || true
	@echo "Stopping stack..."
	@$(DC) down

park-mcp-clients: ## Remove splunk-mcp-server from client configs (no secrets)
	@./scripts/mcp-client.sh park all

restart: ## Restart Splunk container (no secrets required)
	@$(DC) restart so1

pull: ## Pull the compose images (SPLUNK_IMAGE from config.env; no secrets); then make up to recreate
	@$(DC) pull
	@echo "Images pulled. Run 'make up' to recreate containers on a changed image."
	@echo "A new Splunk major version needs 'make clean-y && make up' (see docs/poc/CONFIGURATION.md)."

clean: ## Remove volumes and .env (destructive; make clean-y or CLEAN_YES=1 skips prompt)
	@echo "WARNING: removes containers, volumes, and $(ENV_OUT)."
	@skip_confirm=0; \
	if [[ -n "$(CLEAN_YES)" ]]; then skip_confirm=1; fi; \
	if [[ $$skip_confirm -eq 1 ]]; then reply=Y; \
	else read -p "Are you sure? [y/N] " -n 1 -r; echo; reply=$$REPLY; fi; \
	if [[ $$reply =~ ^[Yy]$$ ]]; then \
		./scripts/mcp-client.sh park all || true; \
		$(DC) down -v; \
		rm -f "$(ENV_OUT)"; \
		echo "Cleanup complete."; \
	else echo "Cancelled."; fi

clean-y: CLEAN_YES=1
clean-y: clean ## Same as clean without prompt (e.g. make clean-y && make up)

logs: ## Follow Splunk logs (docker logs so1)
	@docker logs -f so1 2>&1 || { echo "Hint: run make up"; exit 1; }

config: ## Print resolved compose.yml like docker compose config (secrets as <set>, missing ones as ""; STRICT=1 fails on missing)
	@./scripts/compose-config.sh

status: ## Container status and Splunk API probe
	@echo "Containers:"
	@rows="$$(docker ps -a --format '{{.Names}}\t{{.Status}}\t{{.Image}}' 2>/dev/null \
		| awk '$$1=="so1" || $$1=="splunk-init"')"; \
	if [[ -n "$$rows" ]]; then \
		printf "NAMES\tSTATUS\tIMAGE\n%s\n" "$$rows"; \
	else \
		echo "(none — run make up)"; \
	fi
	@echo ""
	@init_rc=0; ./scripts/splunk-init-status.sh || init_rc=$$?; \
	echo ""; \
	if ! docker inspect so1 >/dev/null 2>&1; then \
		echo "Stack is stopped (run make up)"; \
		if [[ "$$init_rc" -ne 0 ]]; then exit "$$init_rc"; fi; \
		exit 0; \
	fi; \
	so1_state="$$(docker inspect -f '{{.State.Status}}' so1 2>/dev/null)"; \
	if [[ "$$so1_state" != "running" ]]; then \
		echo "Stack is stopped (so1 is $$so1_state)"; \
		if [[ "$$init_rc" -ne 0 ]]; then exit "$$init_rc"; fi; \
		exit 0; \
	fi; \
	code="$$(docker exec so1 curl -k -s -o /dev/null -w '%{http_code}' \
		https://localhost:8089/services/server/info 2>/dev/null)"; \
	if [[ "$$code" = "200" || "$$code" = "401" ]]; then \
		echo "Splunk is ready ✓"; \
		splunk_rc=0; \
	else \
		echo "Splunk is not ready yet..."; \
		splunk_rc=1; \
	fi; \
	if [[ "$$init_rc" -ne 0 ]]; then exit "$$init_rc"; fi; \
	exit "$$splunk_rc"

update-mcp-clients: ## Update Claude and Cursor (one mint, all clients)
	@./scripts/mcp-client.sh update-all $(MCP_CLIENTS)

update-mcp-client: ## Add/refresh one client; refreshes other configured clients (MCP_CLIENT=claude|claude-code|cursor)
	@./scripts/mcp-client.sh update "$(MCP_CLIENT)"

verify-mcp-remote: ## Verify client configs + Splunk MCP (MCP_VERIFY_CLIENT=all|…)
	@./scripts/mcp-client.sh verify "$(MCP_VERIFY_CLIENT)"

check-splunkbase-pins: ## Compare compose.yml Splunkbase pins to current defaults
	@./scripts/check-splunkbase-pins.sh

demo-prep: ## Pre-demo check: Splunkbase pins + status + MCP verify + warm-stack reminder
	@echo "=== Splunk MCP demo prep ==="
	@echo "Tip: warm the stack before a live meeting — cold 'make up' can take many minutes, and Eventgen needs ~10 more minutes (~300 events/min) for the numbers to settle."
	@echo ""
	@$(MAKE) check-splunkbase-pins
	@echo ""
	@$(MAKE) status
	@echo ""
	@$(MAKE) verify-mcp-remote
	@echo ""
	@echo "Demo prep complete. Restart Cursor/Claude if you refreshed MCP configs."
	@echo "Splunk Web: https://localhost:8000 | MCP: https://localhost:8089/services/mcp"
	@echo "Cursor /demo-prep also checks S4R mode + make mcp-auth-failures."

license: ## Show the active Splunk license (group, type, quota, status, expiry); needs .env or SPLUNK_ADMIN_PASSWORD
	@./scripts/splunk-license.sh

mcp-auth-failures: ## Admin _internal MCP auth stats, last 30m (DETAIL=1 for raw rows)
	@./scripts/mcp-auth-failures.sh $(if $(filter 1,$(DETAIL)),--detail,)

verify: ## Stack status then Splunk MCP client verify
	@$(MAKE) status
	@$(MAKE) verify-mcp-remote

cloud-bootstrap: ## Cursor Cloud: Docker, ext4, cgroup workaround, override + .env
	@./scripts/cloud-bootstrap.sh $(CLOUD_BOOTSTRAP_ARGS)

s4r-attack-nk-enable: ## Enable NK purchase-attack Eventgen stanza via Splunk REST
	@./scripts/toggle-s4r-attack-nk.sh enable

s4r-attack-nk-disable: ## Disable NK purchase-attack Eventgen stanza via Splunk REST
	@./scripts/toggle-s4r-attack-nk.sh disable

s4r-attack-nk-status: ## Show whether NK attack Eventgen stanza is enabled
	@./scripts/toggle-s4r-attack-nk.sh status

test: ## Docker-free tests: MCP config shape, secret loader, token mint, admin curl auth, MCP auth stats, SA-S4R CIM Web mapping, SA-S4R role and tool policy, mcp_user capability grant, keychain .env, optional Splunk license wiring, SA-S4R mode parse
	@./tests/mcp-client-shape.sh
	@./tests/with-splunk-env.sh
	@./tests/mint-mcp-token.sh
	@./tests/prune-mcp-tokens.sh
	@./tests/splunk-curl.sh
	@./tests/mcp-auth-failures.sh
	@./tests/s4r-cim-web.sh
	@./tests/s4r-role.sh
	@./tests/mcp-role-caps.sh
	@./tests/s4r-tool-policy.sh
	@./tests/splunk-license.sh
	@./tests/env-from-keychain.sh
	@python3 -m unittest discover -s tests -p 'test_*.py' -v

marp-preview: ## Open S4R slide deck in Marp preview (single file)
	@cd demo-slides && marp --no-stdin -p s4r-demo-slides.md

marp-serve: ## Serve S4R slides over HTTP (open http://localhost:8080/)
	@cd demo-slides && marp --no-stdin -s .

marp-html: ## Export S4R slides to demo-slides/s4r-demo-slides.html
	@cd demo-slides && marp --no-stdin s4r-demo-slides.md -o s4r-demo-slides.html
