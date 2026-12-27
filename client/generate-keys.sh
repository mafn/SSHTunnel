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
echo "   and restart ssh-tunnel-server so the updated key is loaded."
echo "2. Copy the server's ED25519 host public key (/etc/ssh-tunnel/keys/ssh_host_ed25519_key.pub)"
echo "   over a trusted channel into ${KEYS_DIR}/known_hosts as:"
echo "     [your-server.example.com]:2222 <contents of ssh_host_ed25519_key.pub>"
echo "   (Avoid unverified ssh-keyscan; verify fingerprints with ssh-keygen -lf.)"
echo "3. Ensure the non-root client container (UID/GID 65532:65532) can read the key directory:"
echo "   sudo chown -R 65532:65532 /etc/ssh-tunnel/client-keys"
echo "4. See DEPLOY.md for Podman Quadlet setup."
echo ""
