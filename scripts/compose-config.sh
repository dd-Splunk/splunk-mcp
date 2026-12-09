#!/usr/bin/env bash
# Print resolved compose.yml for manual checks.
# Usage: ./scripts/compose-config.sh
# Env overrides: ENV_OUT, DC, CONFIG_ENV (same as Makefile).
#
# Password and Splunkbase values are replaced with <set>. The Splunk image
# reads those from the environment, so Compose file secrets would not remove
# them from the running container.

redact_compose_secrets() {
  local line indent key val
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" =~ ^([[:space:]]*)(SPLUNK_PASSWORD|SPLUNK_ADMIN_PASSWORD|SPLUNKBASE_USERNAME|SPLUNKBASE_PASSWORD|SPLUNK_SPLUNKER_PASSWORD):[[:space:]]*(.*)$ ]]; then
      indent="${BASH_REMATCH[1]}"
      key="${BASH_REMATCH[2]}"
      val="${BASH_REMATCH[3]}"
      val="${val#\"}"
      val="${val%\"}"
      val="${val#\'}"
      val="${val%\'}"
      if [[ -z "$val" || "$val" == "null" || "$val" == "~" ]]; then
        printf '%s%s: ""\n' "$indent" "$key"
      else
        printf '%s%s: <set>\n' "$indent" "$key"
      fi
    else
      printf '%s\n' "$line"
    fi
  done
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  set -euo pipefail

  ROOT="$(cd "$(dirname "$0")/.." && pwd)"
  cd "$ROOT"

  ENV_OUT="${ENV_OUT:-.env}"
  DC="${DC:-docker compose}"

  # shellcheck source=scripts/with-splunk-env.sh
  source "${ROOT}/scripts/with-splunk-env.sh"
  # shellcheck source=scripts/load-config-env.sh
  source "${ROOT}/scripts/load-config-env.sh"
  # shellcheck source=scripts/license-env.sh
  source "${ROOT}/scripts/license-env.sh"
  # Like 'docker compose config', print the resolved file even when secrets are missing.
  # with_splunk_env exits when there is neither a file nor a password, so only call it when
  # there is something to load. Missing secrets then show as "" instead of <set>.
  if [[ -f "$ENV_OUT" || -n "${SPLUNK_ADMIN_PASSWORD:-}" || "${SPLUNK_MCP_ENV_LOADED:-}" == "1" ]]; then
    with_splunk_env "$@"
  else
    echo "Note: no ${ENV_OUT} and no SPLUNK_ADMIN_PASSWORD in the environment (make env builds .env on macOS)." >&2
  fi
  load_config_env
  load_license_env >&2

  missing=()
  for var in SPLUNK_ADMIN_PASSWORD SPLUNKBASE_USER SPLUNKBASE_PASS SPLUNK_SPLUNKER_PASSWORD; do
    [[ -n "${!var:-}" ]] || missing+=("$var")
  done
  if ((${#missing[@]} > 0)); then
    echo "Warning: empty or unset: ${missing[*]} (shown as \"\" below; make up needs them)." >&2
    # STRICT=1 (make config STRICT=1) keeps the old behavior: fail when any secret is missing.
    if [[ "${STRICT:-0}" == "1" ]]; then
      echo "Set them in ${ENV_OUT} (see .env.example) or export them." >&2
      exit 1
    fi
  fi

  echo "Resolved compose.yml. SPLUNK_PASSWORD, SPLUNK_ADMIN_PASSWORD, SPLUNKBASE_USERNAME, SPLUNKBASE_PASSWORD, and SPLUNK_SPLUNKER_PASSWORD are shown as <set>." >&2
  sh -c "$DC config" | redact_compose_secrets
fi
