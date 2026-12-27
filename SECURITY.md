# Security Policy

## Reporting a Vulnerability

If you discover a security vulnerability in this project, please report it privately via [GitHub Security Advisories](https://github.com/mafn/SSHTunnel/security/advisories/new) instead of opening a public issue.

## Supply Chain Security

Published container images (`ghcr.io/mafn/sshtunnel/server` and `ghcr.io/mafn/sshtunnel/client`) follow these supply-chain controls:

- **Minimal, digest-pinned base images**: Built on `alpine:3.25.1` pinned by immutable `@sha256` digest, with `bash` and `curl` removed and Alpine `apk` packages version-constrained and tracked via Renovate.
- **SHA-pinned CI/CD**: Every GitHub Action in `.github/workflows/` is pinned to a full 40-character commit SHA, audited with `zizmor` and `actionlint`, and run with least-privilege `permissions`.
- **Keyless Cosign v3 signing (GitHub OIDC)**: Every published multi-arch OCI image index and per-platform manifest is signed with Cosign v3 (Sigstore bundle format stored as OCI 1.1 Referrers) via GitHub Actions OIDC.
- **Signed SLSA Build Provenance & SPDX SBOM Attestations**: Both SLSA provenance (`actions/attest-build-provenance`) and Syft SPDX SBOMs (`anchore/sbom-action` + `actions/attest`) are signed via GitHub OIDC + Sigstore and pushed as OCI Referrers to GHCR (`push-to-registry: true`).
- **Continuous Vulnerability Scanning**: Trivy scans PR/push builds and runs weekly scans against the published GHCR images, uploading SARIF findings to the GitHub Security tab.

## Verifying Container Images

Replace `server` with `client` (or `:latest` with a specific version tag or `@sha256:...` digest) to verify either image.

### 1. Verify the Cosign v3 image signature

```bash
cosign verify \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  --certificate-identity-regexp "^https://github\.com/mafn/SSHTunnel/\.github/workflows/publish-containers\.yml@refs/(heads/main|tags/v.*)$" \
  ghcr.io/mafn/sshtunnel/server:latest
```

### 2. Verify signed SLSA build provenance

Using GitHub CLI (`gh`):

```bash
gh attestation verify oci://ghcr.io/mafn/sshtunnel/server:latest \
  --repo mafn/SSHTunnel
```

Or using Cosign v3:

```bash
cosign verify-attestation \
  --type "https://slsa.dev/provenance/v1" \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  --certificate-identity-regexp "^https://github\.com/mafn/SSHTunnel/\.github/workflows/publish-containers\.yml@refs/(heads/main|tags/v.*)$" \
  ghcr.io/mafn/sshtunnel/server:latest
```

### 3. Verify signed SPDX SBOM attestation

Using GitHub CLI (`gh`):

```bash
gh attestation verify oci://ghcr.io/mafn/sshtunnel/server:latest \
  --repo mafn/SSHTunnel \
  --predicate-type "https://spdx.dev/Document"
```

Or using Cosign v3:

```bash
cosign verify-attestation \
  --type "https://spdx.dev/Document" \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  --certificate-identity-regexp "^https://github\.com/mafn/SSHTunnel/\.github/workflows/publish-containers\.yml@refs/(heads/main|tags/v.*)$" \
  ghcr.io/mafn/sshtunnel/server:latest
```

## Runtime Hardening Notes

- **SSH cryptography**: Both `server/sshd_config` and `client/ssh_config` enforce post-quantum hybrid (`mlkem768x25519-sha256`, `sntrup761x25519-sha512`) and Curve25519 key exchange, AEAD-only ciphers (`chacha20-poly1305`, `aes256-gcm`, `aes128-gcm`), and EtM-only MACs.
- **Least-privilege SSH server**: `AllowTcpForwarding remote`, `PermitTunnel no`, `PermitTTY no`, `AllowAgentForwarding no`, no SFTP subsystem, and `/sbin/nologin` shell on the `tunnel` user.
- **Container isolation**: Client runs as non-root (`UID 1000:1000`) with `DropCapability=ALL` and `ReadOnly=true`. Server runs with `ReadOnly=true`, dedicated `tmpfs` mounts, `NoNewPrivileges=true`, and only the minimal capabilities required for OpenSSH privilege separation.
