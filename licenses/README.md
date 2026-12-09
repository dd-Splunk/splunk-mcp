# Splunk license (optional)

Drop your Splunk license file here as **`splunk.lic`** (for example the NFR license,
50 GB/day) to have the local `so1` container load it at startup instead of the
60-day Enterprise Trial.

- The file is **gitignored** (`*.lic`). Never commit a license.
- `make up` bind-mounts this directory read-only at `/opt/splunk-licenses` and sets
  `SPLUNK_LICENSE_URI=/opt/splunk-licenses/splunk.lic` **only when `splunk.lic`
  exists and is non-empty**. Without it, the stack starts as before on the trial license.
- `make up` sets the file mode to `644` so the `splunk` user in the container can read it.
- After adding or replacing the file, run `make up` again: Compose recreates `so1`
  with the new setting.
- Check what is active: `make license`.

See `docs/poc/CONFIGURATION.md` § Splunk license and `docs/poc/TROUBLESHOOTING.md`.
