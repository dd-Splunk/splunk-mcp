#!/usr/bin/env bash
# Source this file, then call: load_license_env
#
# Optional Splunk license for so1. compose.yml mounts ./licenses read-only at
# /opt/splunk-licenses and passes SPLUNK_LICENSE_URI through only when it is set.
# This function sets it to the in-container path when licenses/splunk.lic exists and is
# non-empty, so a missing file never points the image at a path it cannot read.
#
# A SPLUNK_LICENSE_URI already in the environment (for example an https URL) is kept.
# Env overrides: LICENSE_DIR (default <repo>/licenses), LICENSE_FILE (default splunk.lic).

LICENSE_CONTAINER_DIR=/opt/splunk-licenses

load_license_env() {
  local root dir file
  root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  dir="${LICENSE_DIR:-${root}/licenses}"
  file="${LICENSE_FILE:-splunk.lic}"

  if [[ -n "${SPLUNK_LICENSE_URI:-}" ]]; then
    echo "Using SPLUNK_LICENSE_URI from the environment."
    export SPLUNK_LICENSE_URI
    return 0
  fi
  # An empty value would be passed through as an empty string.
  unset SPLUNK_LICENSE_URI

  if [[ -f "${dir}/${file}" && -s "${dir}/${file}" ]]; then
    # The splunk user (uid 41812) in the container must read the bind-mounted file, and it
    # is not the host owner. A license file is not a secret credential, but never commit it.
    chmod a+rx "${dir}" 2>/dev/null || true
    chmod a+r "${dir}/${file}" 2>/dev/null || true
    export SPLUNK_LICENSE_URI="${LICENSE_CONTAINER_DIR}/${file}"
    echo "Splunk license: ${dir}/${file} -> ${SPLUNK_LICENSE_URI}"
  elif [[ -e "${dir}/${file}" ]]; then
    echo "Warning: ${dir}/${file} is empty or not a regular file; starting without a license file." >&2
  else
    echo "Splunk license: none (drop splunk.lic in licenses/ to load it; see licenses/README.md)."
  fi
}
