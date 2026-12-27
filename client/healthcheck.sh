#!/bin/sh
set -eu

# Liveness check: ensure both autossh supervisor and active ssh tunnel process are running.
# For end-to-end tunnel readiness, probe the forwarded port on the server side.
pgrep -x "autossh" >/dev/null && pgrep -x "ssh" >/dev/null
