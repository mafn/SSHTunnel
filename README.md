# SSH Reverse Tunnel for Home Assistant

Reverse SSH tunnel to expose Home Assistant (behind NAT) to cloud services like AWS Lambda (Alexa) and Google Cloud (Google Home).

## Features

- ED25519 SSH keys (RSA-4096 fallback) with post-quantum hybrid KEX & AEAD-only ciphers
- Minimal, digest-pinned Podman/Docker containers on Alpine 3.25 (POSIX `sh`, no `bash`/`curl`)
- Signed container images (Cosign v3 via GitHub OIDC) with signed SLSA provenance and SPDX SBOM attestations
- NGINX reverse proxy with cloud IP whitelisting
- systemd and Podman Quadlet deployment options (read-only rootfs, minimal capabilities, non-root client)
- Multi-arch: `linux/amd64`, `linux/arm64`

## Architecture

```mermaid
flowchart LR
    A[AWS Lambda<br/>Alexa] --> B[NGINX<br/>Port 443]
    C[Google Cloud<br/>Google Home] --> B
    B --> D[SSH Tunnel Server<br/>localhost:8080]
    D <-.Reverse SSH Tunnel<br/>Port 2222.-> E[SSH Tunnel Client<br/>Raspberry Pi]
    E --> F[Home Assistant<br/>localhost:8123]

    style A fill:#ff9900
    style C fill:#4285f4
    style B fill:#00c853
    style D fill:#1976d2
    style E fill:#1976d2
    style F fill:#03a9f4
```

**Flow:**
1. Cloud services (AWS Lambda/Google Cloud) → NGINX reverse proxy
2. NGINX → SSH tunnel server (`localhost:8080` only)
3. SSH tunnel → Encrypted connection to client
4. Client → Local Home Assistant instance

## Components

### Server (Public VPS)
- Minimal SSH server container (Alpine 3.25, digest-pinned, `ReadOnly=true`)
- Accepts reverse tunnel on port `2222` (`AllowTcpForwarding remote`, no SFTP/PTY/shell)
- Forwards to Home Assistant via `localhost:8080`
- NGINX reverse proxy with cloud IP whitelist
- systemd service or Podman Quadlet

### Client (Raspberry Pi)
- Minimal non-root SSH client container (`UID 1000:1000`, Alpine 3.25, digest-pinned, `ReadOnly=true`)
- Auto-reconnect with `autossh`
- Forwards local Home Assistant (port `8123`)
- **Podman Quadlet** (Podman 5.x)
- `firewalld` protection

## Quick Start

### Prerequisites
- **Server**: Podman 4.9.4+, NGINX
- **Client**: Podman 5.x
- SSH keys (ED25519 preferred)

See **[DEPLOY.md](DEPLOY.md)** for complete setup.

## Configuration

### Environment Variables

**Server** (`/etc/ssh-tunnel/server.env`):
```bash
TZ=UTC
SSH_PORT=2222
FORWARDED_PORT=8080
```

**Client** (`/etc/ssh-tunnel/client.env`):
```bash
SERVER_HOST=your-server.example.com
SERVER_PORT=2222
SERVER_USER=tunnel
LOCAL_HOMEASSISTANT_HOST=host.containers.internal
LOCAL_HOMEASSISTANT_PORT=8123
REMOTE_PORT=8080
```

## Monitoring

**Server logs**:
```bash
sudo journalctl -u ssh-tunnel-server -f
sudo podman logs -f ssh-tunnel-server
```

**Client logs**:
```bash
sudo journalctl -u ssh-tunnel-client -f
sudo podman logs -f ssh-tunnel-client
```

**NGINX logs**:
```bash
sudo tail -f /var/log/nginx/homeassistant_access.log
```

## Security & Supply Chain Verification

**SSH**
- ED25519 keys (RSA-4096 fallback), public key authentication only
- Post-quantum hybrid KEX (`mlkem768x25519-sha256`, `sntrup761x25519-sha512`) + Curve25519
- AEAD-only ciphers (`chacha20-poly1305`, `aes256-gcm`, `aes128-gcm`) and EtM-only MACs
- Reverse TCP forwarding only (`AllowTcpForwarding remote`), no SFTP, no PTY, `/sbin/nologin`

**Containers & Supply Chain**
- Read-only root filesystems, read-only key mounts, non-root client (`UID 1000:1000`), minimal capabilities
- Cosign v3 keyless OIDC signatures + signed SLSA provenance & SPDX SBOM OCI Referrers
- Automated digest/SHA/apk tracking via Renovate (`.github/renovate.json`) and weekly Trivy scans

Verify published images before deploying (see **[SECURITY.md](SECURITY.md)** for full details):

```bash
# Verify Cosign v3 image signature
cosign verify \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  --certificate-identity-regexp "^https://github\.com/mafn/SSHTunnel/\.github/workflows/publish-containers\.yml@refs/(heads/main|tags/v.*)$" \
  ghcr.io/mafn/sshtunnel/server:latest

# Verify signed SLSA provenance and SPDX SBOM attestations
gh attestation verify oci://ghcr.io/mafn/sshtunnel/server:latest --repo mafn/SSHTunnel
gh attestation verify oci://ghcr.io/mafn/sshtunnel/server:latest --repo mafn/SSHTunnel --predicate-type "https://spdx.dev/Document"
```

## Documentation

- **[DEPLOY.md](DEPLOY.md)** - Deployment guide
- **[SECURITY.md](SECURITY.md)** - Security policy and image verification
- **[examples/nginx/](examples/nginx/)** - NGINX configuration

## Development

### Building Images

```bash
# Server
podman build -t ssh-tunnel-server:latest ./server

# Client
podman build -t ssh-tunnel-client:latest ./client
```

### GitHub Actions

Container images are automatically built, signed (Cosign v3), attested (SLSA provenance + SPDX SBOM), and published to GitHub Container Registry on:
- Push to `main` branch
- Tags matching `v*` (releases)
- Manual workflow dispatch

Pull images:
```bash
podman pull ghcr.io/mafn/sshtunnel/server:latest
podman pull ghcr.io/mafn/sshtunnel/client:latest
```

## License

See [LICENSE](LICENSE) file.
