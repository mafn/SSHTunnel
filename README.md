# SSH Reverse Tunnel for Home Assistant

Reverse SSH tunnel to expose Home Assistant (behind NAT) to cloud services like AWS Lambda (Alexa) and Google Cloud (Google Home).

> [!WARNING]
> **Existing client deployments:** The client image now runs as non-root `UID/GID 65532:65532`. Before upgrading from earlier root-based images (especially if `AutoUpdate=registry` is enabled on `:latest`), follow the migration steps at the top of **[DEPLOY.md](DEPLOY.md)**.

## Features

- ED25519 SSH keys (RSA-4096 fallback when `id_ed25519` is absent) with post-quantum hybrid KEX & AEAD-only ciphers
- Minimal, digest-pinned Podman/Docker containers on Alpine 3.25 (POSIX `sh`, no `bash`/`curl`)
- Staged supply-chain publishing: per-arch Trivy gate → Cosign v3 GitHub OIDC signing → signed SLSA provenance & per-arch SPDX SBOM OCI Referrers → fail-closed verification → digest tag promotion
- NGINX reverse proxy with cloud IP whitelisting
- systemd and Podman Quadlet deployment options (read-only rootfs, minimal capabilities, non-root `UID 65532` client)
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
- Podman Quadlet or systemd service

### Client (Raspberry Pi)
- Minimal non-root SSH client container (`UID 65532:65532`, Alpine 3.25, digest-pinned, `ReadOnly=true`)
- Auto-reconnect with `autossh`
- Forwards local Home Assistant (port `8123`)
- **Podman Quadlet** (Podman 5.x)
- `firewalld` protection

## Quick Start

### Prerequisites
- **Server**: Podman 4.9.4+ (5.x for Quadlet), NGINX (1.25.1+ recommended)
- **Client**: Podman 5.x
- SSH keys (ED25519 preferred)

See **[DEPLOY.md](DEPLOY.md)** for complete setup and upgrade instructions.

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

**End-to-end tunnel readiness** (on server; container `HEALTHCHECK` checks local `sshd`/`autossh` liveness):
```bash
curl -sSI http://127.0.0.1:8080/
```

**NGINX logs**:
```bash
sudo tail -f /var/log/nginx/homeassistant_access.log
```

## Security & Supply Chain Verification

**SSH**
- ED25519 keys (RSA-4096 fallback only when `id_ed25519` is absent), public key authentication only
- Post-quantum hybrid KEX (`mlkem768x25519-sha256`, `sntrup761x25519-sha512`) + Curve25519
- AEAD-only ciphers (`chacha20-poly1305`, `aes256-gcm`, `aes128-gcm`) and EtM-only MACs
- Reverse TCP forwarding only (`AllowTcpForwarding remote`), no SFTP, no PTY, `/sbin/nologin`

**Containers & Supply Chain**
- Read-only root filesystems, read-only key mounts, non-root client (`UID 65532:65532`), minimal capabilities
- Staged candidate digests scanned by Trivy (`linux/amd64` + `linux/arm64`), signed with Cosign v3 (GitHub OIDC), attested with SLSA provenance + per-architecture SPDX SBOMs, and verified fail-closed before tag promotion
- Automated digest, SHA, and Alpine `apk` tracking via Renovate (`.github/renovate.json`) + weekly multi-arch Trivy scans

See **[SECURITY.md](SECURITY.md)** for full digest-based Cosign v3 and `gh attestation verify` commands (for both `amd64` and `arm64`) as well as digest-pinned deployment and Podman signature policy configuration.

## Documentation

- **[DEPLOY.md](DEPLOY.md)** - Deployment and upgrade guide
- **[SECURITY.md](SECURITY.md)** - Security policy and image verification
- **[examples/nginx/](examples/nginx/)** - NGINX configuration

## Development

### Building & Testing Locally

```bash
# Build images
podman build -t ssh-tunnel-server:latest ./server
podman build -t ssh-tunnel-client:latest ./client

# Run end-to-end hardened reverse tunnel tests (requires Docker)
bash ./tests/e2e-tunnel.sh
```

### GitHub Actions

Container images are tested (`build-check` + `e2e-test`), scanned across both architectures, signed (Cosign v3), attested (SLSA provenance + per-arch SPDX SBOMs), verified fail-closed, and promoted to GitHub Container Registry on:
- Push to `main` branch
- Tags matching `v*` (releases)
- Manual workflow dispatch on `main`

Pull images:
```bash
podman pull ghcr.io/mafn/sshtunnel/server:latest
podman pull ghcr.io/mafn/sshtunnel/client:latest
```

## License

See [LICENSE](LICENSE) file.
