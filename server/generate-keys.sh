#!/bin/sh
set -eu

# Script to generate SSH host keys for the tunnel server
KEYS_DIR="${1:-./ssh-keys}"

echo "Generating SSH host keys for tunnel server in ${KEYS_DIR}..."

mkdir -p "$KEYS_DIR"
chmod 700 "$KEYS_DIR"

echo "Generating ED25519 host key (recommended)..."
ssh-keygen -t ed25519 -f "$KEYS_DIR/ssh_host_ed25519_key" -N "" -C "SSH Tunnel Server ED25519"

echo "Generating RSA-4096 host key (compatibility fallback)..."
ssh-keygen -t rsa -b 4096 -f "$KEYS_DIR/ssh_host_rsa_key" -N "" -C "SSH Tunnel Server RSA"

chmod 600 "$KEYS_DIR/ssh_host_ed25519_key" "$KEYS_DIR/ssh_host_rsa_key"
chmod 644 "$KEYS_DIR/ssh_host_ed25519_key.pub" "$KEYS_DIR/ssh_host_rsa_key.pub"

# Create authorized_keys file (empty - will be populated with client's public key)
touch "$KEYS_DIR/authorized_keys"
chmod 600 "$KEYS_DIR/authorized_keys"

echo ""
echo "==========================================="
echo "SSH host keys generated successfully!"
echo "==========================================="
echo ""
echo "Next steps:"
echo "1. Generate client keys on your Raspberry Pi (run client/generate-keys.sh)"
echo "2. Append the client's public key (id_ed25519.pub) to:"
echo "   ${KEYS_DIR}/authorized_keys"
echo "3. See DEPLOY.md for Podman Quadlet / systemd setup."
echo ""
