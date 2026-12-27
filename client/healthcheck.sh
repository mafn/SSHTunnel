#!/bin/sh
set -eu

# Check if SSH process is running
pgrep -x "ssh" >/dev/null
