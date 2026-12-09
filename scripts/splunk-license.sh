#!/usr/bin/env bash
# Report the active Splunk license (group, type, quota, status, expiry) from the
# licenser REST API. Admin calls use splunk_curl, so the password never appears in argv.
# Usage: ./scripts/splunk-license.sh
# Secrets: scripts/with-splunk-env.sh (.env or the process environment).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# shellcheck source=scripts/splunk-api-env.sh
source "${ROOT}/scripts/splunk-api-env.sh"

# Print the summary for licenser/groups ($1) and licenser/licenses ($2) JSON files.
# Exit 1 when no license entry is present.
license_summary() {
  local groups_json="$1" licenses_json="$2"
  jq -r '
    [.entry[]? | select(.content.is_active == true or .content.is_active == 1
                        or .content.is_active == "1" or .content.is_active == "true")
     | .name] as $g
    | "active_group=" + (if ($g | length) > 0 then ($g | join(",")) else "unknown" end)
  ' "${groups_json}"
  jq -r '
    def gb: (tonumber / 1073741824 * 100 | round / 100 | tostring) + " GB/day";
    def day: (tonumber | strftime("%Y-%m-%d"));
    [.entry[]? | .content] as $l
    | if ($l | length) == 0 then "no licenses installed"
      else $l[] |
        "license label=\(.label // "?") type=\(.type // "?") group=\(.group_id // "?") "
        + "quota=\(if (.quota // "") == "" then "?" else (.quota | gb) end) "
        + "status=\(.status // "?") "
        + "expires=\(if (.expiration_time // "") == "" then "?" else (.expiration_time | day) end)"
      end
  ' "${licenses_json}"
  jq -e '[.entry[]?] | length > 0' "${licenses_json}" >/dev/null
}

licenser_get() {
  local endpoint="$1" out="$2"
  splunk_api_env
  splunk_curl -sk --fail --max-time "${SPLUNK_CURL_MAX_TIME}" \
    "https://${SPLUNK_HOST}:${SPLUNK_PORT}/services/licenser/${endpoint}?output_mode=json&count=0" \
    >"${out}"
}

splunk_license() {
  local tmp
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/splunk-license.XXXXXX")"
  # shellcheck disable=SC2064
  trap "rm -rf '${tmp}'" RETURN
  : "${SPLUNK_ADMIN_PASSWORD:?SPLUNK_ADMIN_PASSWORD must be set}"
  if ! licenser_get groups "${tmp}/groups.json" || ! licenser_get licenses "${tmp}/licenses.json"; then
    echo "Error: could not read the licenser API (Splunk up? admin auth?)" >&2
    return 1
  fi
  license_summary "${tmp}/groups.json" "${tmp}/licenses.json"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  # shellcheck source=scripts/with-splunk-env.sh
  source "${ROOT}/scripts/with-splunk-env.sh"
  with_splunk_env "$@"
  splunk_license
fi
