#!/bin/sh
set -eu

echo "Starting SSH Tunnel Client..."

# Validate required environment variables
if [ -z "${SERVER_HOST:-}" ]; then
    echo "ERROR: SERVER_HOST environment variable is not set!" >&2
    exit 1
fi

SERVER_PORT="${SERVER_PORT:-2222}"
SERVER_USER="${SERVER_USER:-tunnel}"
LOCAL_HOMEASSISTANT_HOST="${LOCAL_HOMEASSISTANT_HOST:-host.containers.internal}"
LOCAL_HOMEASSISTANT_PORT="${LOCAL_HOMEASSISTANT_PORT:-8123}"
REMOTE_PORT="${REMOTE_PORT:-8080}"
SSH_DIR="${SSH_DIR:-/tmp/.ssh}"
STRICT_HOST_KEY_CHECKING="${STRICT_HOST_KEY_CHECKING:-yes}"

# Prepare runtime SSH directory (compatible with read-only rootfs + /tmp tmpfs)
mkdir -p "$SSH_DIR"
chmod 700 "$SSH_DIR"

# Setup SSH private key
KEY_FILE=""
if [ -f /ssh-keys/id_ed25519 ]; then
    echo "Copying ED25519 SSH key from volume..."
    cp /ssh-keys/id_ed25519 "$SSH_DIR/id_ed25519"
    chmod 600 "$SSH_DIR/id_ed25519"
    if [ -f /ssh-keys/id_ed25519.pub ]; then
        cp /ssh-keys/id_ed25519.pub "$SSH_DIR/id_ed25519.pub"
        chmod 644 "$SSH_DIR/id_ed25519.pub"
    fi
    KEY_FILE="$SSH_DIR/id_ed25519"
elif [ -f /ssh-keys/id_rsa ]; then
    echo "Copying RSA SSH key from volume..."
    cp /ssh-keys/id_rsa "$SSH_DIR/id_rsa"
    chmod 600 "$SSH_DIR/id_rsa"
    if [ -f /ssh-keys/id_rsa.pub ]; then
        cp /ssh-keys/id_rsa.pub "$SSH_DIR/id_rsa.pub"
        chmod 644 "$SSH_DIR/id_rsa.pub"
    fi
    KEY_FILE="$SSH_DIR/id_rsa"
else
    echo "ERROR: No SSH private key found in /ssh-keys/ (expected id_ed25519 or id_rsa)!" >&2
    echo "Ensure keys exist and are readable by UID $(id -u)." >&2
    exit 1
fi

# Setup known_hosts from mounted volume
if [ -f /ssh-keys/known_hosts ]; then
    echo "Using known_hosts from volume..."
    cp /ssh-keys/known_hosts "$SSH_DIR/known_hosts"
    chmod 644 "$SSH_DIR/known_hosts"
elif [ "$STRICT_HOST_KEY_CHECKING" = "yes" ]; then
    echo "ERROR: No known_hosts file found in /ssh-keys/ and StrictHostKeyChecking=yes!" >&2
    echo "Add the server's public host key to known_hosts (e.g. via ssh-keyscan)." >&2
    exit 1
else
    echo "WARNING: No known_hosts file found in /ssh-keys/ (StrictHostKeyChecking=$STRICT_HOST_KEY_CHECKING)" >&2
    touch "$SSH_DIR/known_hosts"
    chmod 644 "$SSH_DIR/known_hosts"
fi

# Display configuration
echo "==========================================="
echo "SSH Tunnel Configuration:"
echo "==========================================="
echo "Server: ${SERVER_USER}@${SERVER_HOST}:${SERVER_PORT}"
echo "Local Home Assistant: ${LOCAL_HOMEASSISTANT_HOST}:${LOCAL_HOMEASSISTANT_PORT}"
echo "Remote Port: ${REMOTE_PORT}"
echo "==========================================="

# Use autossh for automatic reconnection
export AUTOSSH_GATETIME=0
export AUTOSSH_PORT=0

echo "Establishing reverse SSH tunnel..."

# Connect with autossh for automatic reconnection
exec autossh \
    -F /etc/ssh-tunnel/ssh_config \
    -i "$KEY_FILE" \
    -N -T \
    -o "StrictHostKeyChecking=${STRICT_HOST_KEY_CHECKING}" \
    -o "UserKnownHostsFile=${SSH_DIR}/known_hosts" \
    -o "ServerAliveInterval=30" \
    -o "ServerAliveCountMax=3" \
    -o "ExitOnForwardFailure=yes" \
    -o "LogLevel=ERROR" \
    -R "${REMOTE_PORT}:${LOCAL_HOMEASSISTANT_HOST}:${LOCAL_HOMEASSISTANT_PORT}" \
    -p "$SERVER_PORT" \
    "${SERVER_USER}@${SERVER_HOST}"
