#!/bin/sh
set -eu

# Script to generate SSH keys for the tunnel client
KEYS_DIR="${1:-./ssh-keys}"

echo "Generating SSH keys for tunnel client in ${KEYS_DIR}..."

mkdir -p "$KEYS_DIR"
chmod 700 "$KEYS_DIR"

echo "Generating ED25519 key pair (recommended)..."
ssh-keygen -t ed25519 -f "$KEYS_DIR/id_ed25519" -N "" -C "SSH Tunnel Client ED25519"

chmod 600 "$KEYS_DIR/id_ed25519"
chmod 644 "$KEYS_DIR/id_ed25519.pub"

echo ""
echo "==========================================="
echo "SSH keys generated successfully!"
echo "==========================================="
echo ""
echo "Public key (ED25519):"
cat "$KEYS_DIR/id_ed25519.pub"
echo ""
echo "==========================================="
echo "Next steps:"
echo "1. Add the public key to the server's /etc/ssh-tunnel/keys/authorized_keys"
echo "2. Add the server's host key to ${KEYS_DIR}/known_hosts:"
echo "   ssh-keyscan -p 2222 your-server.example.com > ${KEYS_DIR}/known_hosts"
echo "3. Ensure the client container (UID 1000) can read the key directory:"
echo "   sudo chown -R 1000:1000 /etc/ssh-tunnel/client-keys"
echo "4. See DEPLOY.md for Podman Quadlet setup."
echo ""
