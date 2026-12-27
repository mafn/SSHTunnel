# Deployment

> [!WARNING]
> **Upgrading an existing client deployment (Breaking Change):**
> The client container now runs as non-root `UID/GID 65532:65532` instead of `root` (and copies runtime SSH state into `/tmp/.ssh`).
> If you currently run `AutoUpdate=registry` with `:latest` and root-owned `0700` `/etc/ssh-tunnel/client-keys`, migrate **before** pulling the updated image:
> ```bash
> sudo chown -R 65532:65532 /etc/ssh-tunnel/client-keys
> sudo chmod 700 /etc/ssh-tunnel/client-keys
> sudo cp /srv/containers/ssh-tunnel/client/ssh-tunnel-client.container /etc/containers/systemd/
> sudo systemctl daemon-reload
> sudo systemctl restart ssh-tunnel-client.service
> ```
> Consider pinning `Image=ghcr.io/mafn/sshtunnel/client@sha256:...` (and removing `AutoUpdate=registry`) if you want full control over upgrades (see **[SECURITY.md](SECURITY.md)**).

## 1. Server Setup

```bash
# Setup directories
sudo mkdir -p /etc/ssh-tunnel/keys
sudo mkdir -p /srv/containers/ssh-tunnel

# Clone repository
cd /srv/containers
git clone https://github.com/mafn/SSHTunnel.git ssh-tunnel

# Generate SSH host keys
sudo ssh-keygen -t ed25519 -f /etc/ssh-tunnel/keys/ssh_host_ed25519_key -N ""
sudo ssh-keygen -t rsa -b 4096 -f /etc/ssh-tunnel/keys/ssh_host_rsa_key -N ""
sudo chmod 600 /etc/ssh-tunnel/keys/ssh_host_*_key
sudo chmod 644 /etc/ssh-tunnel/keys/ssh_host_*_key.pub
sudo chmod 700 /etc/ssh-tunnel/keys

# Create empty authorized_keys (populated in Step 3 once client keys exist)
sudo touch /etc/ssh-tunnel/keys/authorized_keys
sudo chmod 600 /etc/ssh-tunnel/keys/authorized_keys

# Record the server's ED25519 host public key + fingerprint to transfer securely to the client
cat /etc/ssh-tunnel/keys/ssh_host_ed25519_key.pub
ssh-keygen -lf /etc/ssh-tunnel/keys/ssh_host_ed25519_key.pub

# Create environment file
sudo tee /etc/ssh-tunnel/server.env > /dev/null <<EOF
SSH_PORT=2222
FORWARDED_PORT=8080
TZ=UTC
EOF

# Firewall
sudo firewall-cmd --permanent --add-port=2222/tcp
sudo firewall-cmd --reload
```

Install the server unit (wait to start it until Step 3 after adding the client's public key, or restart it after updating `authorized_keys`):

```bash
# Option A: Podman Quadlet (Podman 5.x, recommended)
# Note: Quadlet units are systemd-generated and cannot use `systemctl enable`.
# Boot activation is controlled by the [Install] section in the .container file.
sudo mkdir -p /etc/containers/systemd
sudo cp /srv/containers/ssh-tunnel/server/ssh-tunnel-server.container /etc/containers/systemd/
sudo systemctl daemon-reload

# Option B: systemd service (Podman 4.9.x)
# sudo cp /srv/containers/ssh-tunnel/server/ssh-tunnel-server.service /etc/systemd/system/
# sudo systemctl daemon-reload
# sudo systemctl enable ssh-tunnel-server.service
```

## 2. Client Setup (Raspberry Pi)

```bash
# Setup directories
sudo mkdir -p /etc/ssh-tunnel/client-keys
sudo mkdir -p /srv/containers/ssh-tunnel

# Clone repository (if not already done)
cd /srv/containers
git clone https://github.com/mafn/SSHTunnel.git ssh-tunnel

# Generate client SSH key (ED25519; RSA is only used as a fallback if id_ed25519 is absent)
sudo ssh-keygen -t ed25519 -f /etc/ssh-tunnel/client-keys/id_ed25519 -N ""
sudo chmod 600 /etc/ssh-tunnel/client-keys/id_ed25519
sudo chmod 644 /etc/ssh-tunnel/client-keys/id_ed25519.pub

# Display client public key to copy to the server in Step 3
cat /etc/ssh-tunnel/client-keys/id_ed25519.pub

# Add the server's authenticated ED25519 host public key from Step 1 to known_hosts.
# Transfer /etc/ssh-tunnel/keys/ssh_host_ed25519_key.pub over a trusted channel (or verify
# its fingerprint via `ssh-keygen -lf` out-of-band) rather than trusting unverified ssh-keyscan.
echo "[your-server.example.com]:2222 <paste-contents-of-server-ssh_host_ed25519_key.pub>" \
  | sudo tee /etc/ssh-tunnel/client-keys/known_hosts
sudo chmod 644 /etc/ssh-tunnel/client-keys/known_hosts

# Client container runs as dedicated non-root UID/GID 65532:65532 (chosen to avoid
# colliding with interactive host accounts like UID 1000). On rootful Podman, only
# root and UID 65532 can read these files; for even stronger host isolation, consider
# rootless Podman or Podman secrets.
sudo chown -R 65532:65532 /etc/ssh-tunnel/client-keys
sudo chmod 700 /etc/ssh-tunnel/client-keys

# Create environment file
sudo tee /etc/ssh-tunnel/client.env > /dev/null <<EOF
SERVER_HOST=your-server.example.com
SERVER_PORT=2222
SERVER_USER=tunnel
LOCAL_HOMEASSISTANT_HOST=host.containers.internal
LOCAL_HOMEASSISTANT_PORT=8123
REMOTE_PORT=8080
TZ=UTC
EOF

# Install Quadlet unit (generated units use `systemctl start`, not `systemctl enable`)
sudo mkdir -p /etc/containers/systemd
sudo cp /srv/containers/ssh-tunnel/client/ssh-tunnel-client.container /etc/containers/systemd/
sudo systemctl daemon-reload
```

## 3. Authorize Client Key & Start Services

On the **server**:

```bash
# Append the client's id_ed25519.pub to authorized_keys
echo "<paste-contents-of-client-id_ed25519.pub>" \
  | sudo tee -a /etc/ssh-tunnel/keys/authorized_keys > /dev/null
sudo chmod 600 /etc/ssh-tunnel/keys/authorized_keys

# Start (or restart if already running, since entrypoint.sh copies authorized_keys on startup)
sudo systemctl restart ssh-tunnel-server.service
```

On the **client**:

```bash
sudo systemctl start ssh-tunnel-client.service
```

Verify end-to-end tunnel readiness on the **server** (container `HEALTHCHECK` verifies local `sshd`/`autossh` liveness only):

```bash
curl -sSI http://127.0.0.1:8080/
```

## Verify Images Before Deployment

See **[SECURITY.md](SECURITY.md)** for Cosign v3 signature, SLSA provenance, per-architecture SPDX SBOM verification commands, digest-pinned Quadlet units, and Podman `policy.json` enforcement.

## NGINX (Server)

See `examples/nginx/` for full configuration (note: `http2 on;` requires NGINX 1.25.1+; see comment in `examples/nginx/homeassistant.conf` for older versions).

```bash
# Copy configs
sudo cp examples/nginx/cloud-ips.map /etc/nginx/
sudo cp examples/nginx/homeassistant.conf /etc/nginx/conf.d/

# Add to /etc/nginx/nginx.conf in http{} block:
#   include /etc/nginx/cloud-ips.map;

# Update YOUR_DOMAIN.com in homeassistant.conf
sudo systemctl reload nginx
```

## Updates

The example Quadlet units include `AutoUpdate=registry` for `podman-auto-update.timer`. For verified/immutable deployments, pin `Image=...@sha256:...` after checking signatures and attestations as documented in **[SECURITY.md](SECURITY.md)**.

## Logs

```bash
sudo journalctl -u ssh-tunnel-server -f
sudo journalctl -u ssh-tunnel-client -f
```
