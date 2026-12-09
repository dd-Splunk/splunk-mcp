#!/usr/bin/env bash
# Docker-free checks for the optional Splunk license wiring: compose.yml, the
# scripts/license-env.sh loader, and the scripts/splunk-license.sh summary.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
die() { echo "FAIL: $*" >&2; exit 1; }

TMP="$(mktemp -d "${TMPDIR:-/tmp}/splunk-license.XXXXXX")"
trap 'rm -rf "${TMP}"' EXIT

# --- compose.yml: dir mount read-only, URI passed through (not hard-coded) -------------------
grep -qE '^      - \./licenses:/opt/splunk-licenses:ro$' compose.yml \
  || die "compose.yml does not mount ./licenses read-only at /opt/splunk-licenses"
grep -qE '^      SPLUNK_LICENSE_URI:$' compose.yml \
  || die "compose.yml must pass SPLUNK_LICENSE_URI through unset (no default value)"
grep -qE 'splunk\.lic' < <(grep -vE '^[[:space:]]*#' compose.yml) && die "compose.yml must not hard-code splunk.lic"

# --- git: licenses stay out of the repo, README stays in -------------------------------------
git check-ignore -q licenses/splunk.lic || die "licenses/splunk.lic is not gitignored"
git check-ignore -q licenses/other.txt || die "licenses/* is not gitignored"
git check-ignore -q licenses/README.md && die "licenses/README.md must be tracked"
[[ -f licenses/README.md ]] || die "licenses/README.md missing"

# --- loader ------------------------------------------------------------------------------------
# shellcheck source=scripts/license-env.sh
source "${ROOT}/scripts/license-env.sh"
export LICENSE_DIR="${TMP}/licenses"
mkdir -p "${LICENSE_DIR}"

unset SPLUNK_LICENSE_URI
load_license_env >/dev/null
[[ -z "${SPLUNK_LICENSE_URI+x}" ]] || die "URI set although no license file exists"

: >"${LICENSE_DIR}/splunk.lic"
load_license_env >/dev/null 2>&1
[[ -z "${SPLUNK_LICENSE_URI+x}" ]] || die "URI set for an empty license file"

mkdir "${TMP}/d" && LICENSE_FILE=d LICENSE_DIR="${TMP}" load_license_env >/dev/null 2>&1
[[ -z "${SPLUNK_LICENSE_URI+x}" ]] || die "URI set for a directory"

printf 'not-a-real-license\n' >"${LICENSE_DIR}/splunk.lic"
chmod 600 "${LICENSE_DIR}/splunk.lic"
load_license_env >/dev/null
[[ "${SPLUNK_LICENSE_URI}" == /opt/splunk-licenses/splunk.lic ]] || die "wrong URI: ${SPLUNK_LICENSE_URI:-}"
[[ "$(stat -c %a "${LICENSE_DIR}/splunk.lic" 2>/dev/null || stat -f %Lp "${LICENSE_DIR}/splunk.lic")" == 644 ]] \
  || die "license file is not made world-readable for the splunk user"

SPLUNK_LICENSE_URI=https://example.invalid/x.lic load_license_env >/dev/null
SPLUNK_LICENSE_URI=https://example.invalid/x.lic bash -c \
  'source scripts/license-env.sh; load_license_env >/dev/null; [[ "$SPLUNK_LICENSE_URI" == https://example.invalid/x.lic ]]' \
  || die "an existing SPLUNK_LICENSE_URI was overwritten"

# --- summary -----------------------------------------------------------------------------------
# shellcheck source=scripts/splunk-license.sh
source "${ROOT}/scripts/splunk-license.sh"

cat >"${TMP}/groups.json" <<'JSON'
{"entry":[{"name":"Enterprise","content":{"is_active":true}},{"name":"Free","content":{"is_active":false}}]}
JSON
cat >"${TMP}/licenses.json" <<'JSON'
{"entry":[{"name":"abc","content":{"label":"Splunk NFR","type":"enterprise","group_id":"Enterprise","quota":"53687091200","status":"VALID","expiration_time":1893456000}}]}
JSON
out="$(license_summary "${TMP}/groups.json" "${TMP}/licenses.json")"
grep -qx 'active_group=Enterprise' <<<"${out}" || die "active group not reported: ${out}"
grep -qF 'label=Splunk NFR type=enterprise group=Enterprise quota=50 GB/day status=VALID expires=2030-01-01' <<<"${out}" \
  || die "license line wrong: ${out}"

echo '{"entry":[]}' >"${TMP}/none.json"
if license_summary "${TMP}/groups.json" "${TMP}/none.json" >"${TMP}/none.out"; then
  die "empty license list must fail"
fi
grep -qx 'no licenses installed' "${TMP}/none.out" || die "empty list not reported"

# --- the API call goes through splunk_curl, never curl -u --------------------------------------
grep -q 'splunk_curl' scripts/splunk-license.sh || die "splunk-license.sh must use splunk_curl"
grep -qE 'curl[^|]* -u ' scripts/splunk-license.sh && die "splunk-license.sh uses curl -u"

echo "OK: Splunk license wiring"
