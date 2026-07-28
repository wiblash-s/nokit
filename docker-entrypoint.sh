#!/bin/sh
# docker-entrypoint.sh — Docker secrets (`_FILE`) support for Defuse.
#
# Container orchestrators (Docker Swarm secrets, Kubernetes, Podman, etc.)
# expose secrets as files rather than plain environment variables. The
# conventional pattern — used by the official postgres, mysql, and many other
# images — is: for a variable FOO, if FOO_FILE is set and points at a readable
# file, load FOO from that file's contents.
#
# This entrypoint applies that convention to Defuse's sensitive settings and
# then execs the real binary (see ENTRYPOINT/CMD in the Dockerfile). Non-secret
# configuration (e.g. OIDC_ISSUER_URL, OIDC_REDIRECT_URL) is intentionally left
# as plain env vars — those are public-facing URLs, not credentials.

set -e

# file_env VAR — populate VAR from the contents of the file named by VAR_FILE.
#
# Rules (matching the well-known convention):
#   * If both VAR and VAR_FILE are set, that's a conflict — fail loudly.
#   * If only VAR_FILE is set, read the file (trimming a single trailing
#     newline) into VAR and export it.
#   * If only VAR is set (or neither), leave things as-is.
# The VAR_FILE variable is unset afterwards so it never leaks to the app.
file_env() {
	var="$1"
	fileVar="${var}_FILE"

	# Read current values via `eval` (POSIX sh has no indirect expansion).
	eval "val=\${$var:-}"
	eval "fileVal=\${$fileVar:-}"

	if [ -n "$val" ] && [ -n "$fileVal" ]; then
		echo "docker-entrypoint: error: both $var and $fileVar are set (only one allowed)" >&2
		exit 1
	fi

	if [ -n "$fileVal" ]; then
		if [ ! -r "$fileVal" ]; then
			echo "docker-entrypoint: error: $fileVar points at '$fileVal' which is not a readable file" >&2
			exit 1
		fi
		# Strip a single trailing newline (common when secrets are created
		# with `echo`), but preserve any other whitespace in the secret.
		val="$(cat "$fileVal")"
		export "$var"="$val"
	fi

	unset "$fileVar"
}

# ---- Secrets that support the *_FILE convention ----
# Panel login password (local auth mode).
file_env PANEL_PASSWORD
# Steam Web API key (workshop map thumbnails).
file_env STEAM_API_KEY
# OIDC client secret (oidc auth mode).
file_env OIDC_CLIENT_SECRET

# RCON password. Defuse reads the per-server variable
# RCON_PASSWORD_<UPPER_SERVER_ID> (hyphens -> underscores); the bundled
# docker-compose also wires a plain RCON_PASSWORD. Support `_FILE` for the
# plain name AND for every RCON_PASSWORD_* / RCON_PASSWORD_*_FILE that is
# present, so multi-server setups can mount one secret per server.
file_env RCON_PASSWORD
for fileVar in $(env | sed -n 's/^\(RCON_PASSWORD_[A-Za-z0-9_]*\)_FILE=.*/\1/p'); do
	file_env "$fileVar"
done

exec /defuse "$@"
