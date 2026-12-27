#!/bin/sh
set -eu

echo "Starting SSH Tunnel Server..."

# Ensure runtime directories exist (supports read-only rootfs with tmpfs mounts)
mkdir -p /run/sshd /etc/ssh /home/tunnel/.ssh
chmod 700 /home/tunnel/.ssh
chown tunnel:tunnel /home/tunnel/.ssh

# Load host keys from persistent volume or generate temporary keys
if [ -d /ssh-keys ] && [ -f /ssh-keys/ssh_host_ed25519_key ]; then
    echo "Loading host keys from persistent volume..."
    cp -f /ssh-keys/ssh_host_ed25519_key /etc/ssh/ssh_host_ed25519_key
    chmod 600 /etc/ssh/ssh_host_ed25519_key
    if [ -f /ssh-keys/ssh_host_ed25519_key.pub ]; then
        cp -f /ssh-keys/ssh_host_ed25519_key.pub /etc/ssh/ssh_host_ed25519_key.pub
        chmod 644 /etc/ssh/ssh_host_ed25519_key.pub
    fi
    if [ -f /ssh-keys/ssh_host_rsa_key ]; then
        cp -f /ssh-keys/ssh_host_rsa_key /etc/ssh/ssh_host_rsa_key
        chmod 600 /etc/ssh/ssh_host_rsa_key
        if [ -f /ssh-keys/ssh_host_rsa_key.pub ]; then
            cp -f /ssh-keys/ssh_host_rsa_key.pub /etc/ssh/ssh_host_rsa_key.pub
            chmod 644 /etc/ssh/ssh_host_rsa_key.pub
        fi
    fi
else
    echo "WARNING: No host keys found in /ssh-keys/!" >&2
    echo "Generating temporary SSH host keys (will not persist across restarts)..." >&2
    ssh-keygen -t ed25519 -f /etc/ssh/ssh_host_ed25519_key -N ""
    ssh-keygen -t rsa -b 4096 -f /etc/ssh/ssh_host_rsa_key -N ""
    chmod 600 /etc/ssh/ssh_host_ed25519_key /etc/ssh/ssh_host_rsa_key
    chmod 644 /etc/ssh/ssh_host_ed25519_key.pub /etc/ssh/ssh_host_rsa_key.pub
fi

# Setup authorized_keys for tunnel user
if [ -d /ssh-keys ] && [ -f /ssh-keys/authorized_keys ]; then
    echo "Setting up authorized_keys for tunnel user..."
    cp -f /ssh-keys/authorized_keys /home/tunnel/.ssh/authorized_keys
    chmod 600 /home/tunnel/.ssh/authorized_keys
    chown tunnel:tunnel /home/tunnel/.ssh/authorized_keys
else
    echo "WARNING: No authorized_keys file found in /ssh-keys/!" >&2
    echo "Mount /ssh-keys/authorized_keys with the client's public key." >&2
fi

# Build sshd host key arguments dynamically (RSA is optional if only ED25519 is provided)
set -- -D -e -f /etc/ssh-tunnel/sshd_config -h /etc/ssh/ssh_host_ed25519_key
if [ -f /etc/ssh/ssh_host_rsa_key ]; then
    set -- "$@" -h /etc/ssh/ssh_host_rsa_key
fi

echo "==========================================="
echo "SSH Tunnel Server is ready!"
echo "==========================================="
echo "Listening on port 2222"
echo "Forwarded Port: 8080 (for Home Assistant access)"
echo "==========================================="

# Start SSH daemon in foreground with logging to stderr
exec /usr/sbin/sshd "$@"
