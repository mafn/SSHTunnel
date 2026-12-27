# Security Policy

## Reporting a Vulnerability

If you discover a security vulnerability in this project, please report it privately via [GitHub Security Advisories](https://github.com/mafn/SSHTunnel/security/advisories/new) instead of opening a public issue.

## Supply Chain Security

Published container images (`ghcr.io/mafn/sshtunnel/server` and `ghcr.io/mafn/sshtunnel/client`) enforce the following controls before any production tag (`:latest`, `:main`, `:v*`) is promoted:

- **Minimal, digest-pinned base images**: Built on `alpine:3.25.1` pinned by immutable `@sha256` digest, with `bash` and `curl` removed and Alpine `apk` packages version-constrained (`~`) and tracked via Renovate. `apk upgrade --no-cache` is run during build so base-layer CVEs are patched immediately; the tradeoff against strict bit-for-bit `apk` reproducibility is mitigated by recording every resolved package version in the signed per-architecture SPDX SBOM.
- **SHA-pinned, least-privilege CI/CD**: Every GitHub Action in `.github/workflows/` is pinned to a full 40-character commit SHA, audited with `zizmor` and `actionlint`, and run with top-level `permissions: {}`. Unprivileged PR build and E2E test jobs receive only `contents: read` and never hold registry, OIDC, or attestation write permissions.
- **Staged candidate verification before tag promotion**: Multi-arch builds (`linux/amd64`, `linux/arm64`) are pushed by digest only (`push-by-digest=true`), scanned by Trivy on **both** architectures (failing on any `CRITICAL` or `HIGH` CVE, with no `ignore-unfixed` bypass), signed, attested, and cryptographically verified before `oras tag` promotes the exact verified digest to production tags.
- **Keyless Cosign v3 signing (GitHub OIDC)**: Every multi-arch OCI image index and per-platform manifest is signed recursively with Cosign v3 (Sigstore bundle format stored as OCI 1.1 Referrers) via GitHub Actions OIDC.
- **Signed SLSA Build Provenance & Per-Architecture SPDX SBOMs**:
  - **SLSA Provenance**: Signed via `actions/attest-build-provenance` (`push-to-registry: true`, `create-storage-record: false`) against the multi-arch index digest.
  - **SPDX SBOMs**: Generated independently via Syft (`anchore/sbom-action`) for **both `linux/amd64` and `linux/arm64`** and signed against each platform's own manifest digest via `actions/attest` (`push-to-registry: true`, `create-storage-record: false`).
- **Continuous Vulnerability Scanning**: Trivy scans PR/push builds and runs weekly scans against both `linux/amd64` and `linux/arm64` manifests of the published GHCR `:latest` images, uploading SARIF findings to the GitHub Security tab and failing on any `CRITICAL` or `HIGH` vulnerability.

## Verifying Container Images

Always verify against an **immutable digest** (and deploy that exact digest) rather than trusting a mutable `:latest` tag across separate pull commands.

Replace `server` with `client` (and `linux/arm64` for Raspberry Pi vs `linux/amd64` for x86_64 hosts) as needed.

### 1. Resolve the index and platform manifest digests

```bash
IMAGE="ghcr.io/mafn/sshtunnel/server"
INDEX_DIGEST=$(oras resolve "${IMAGE}:latest")
ARCH="arm64" # or amd64
ARCH_DIGEST=$(oras manifest fetch "${IMAGE}@${INDEX_DIGEST}" \
  | jq -er --arg arch "$ARCH" '.manifests[] | select(.platform.os == "linux" and .platform.architecture == $arch) | .digest')

echo "Index: ${IMAGE}@${INDEX_DIGEST}"
echo "${ARCH}: ${IMAGE}@${ARCH_DIGEST}"
```

### 2. Verify Cosign v3 image signatures (index and platform manifest)

```bash
OIDC_ISSUER="https://token.actions.githubusercontent.com"
IDENTITY_RE="^https://github\.com/mafn/SSHTunnel/\.github/workflows/publish-containers\.yml@refs/(heads/main|tags/v.*)$"

cosign verify \
  --certificate-oidc-issuer "$OIDC_ISSUER" \
  --certificate-identity-regexp "$IDENTITY_RE" \
  "${IMAGE}@${INDEX_DIGEST}"

cosign verify \
  --certificate-oidc-issuer "$OIDC_ISSUER" \
  --certificate-identity-regexp "$IDENTITY_RE" \
  "${IMAGE}@${ARCH_DIGEST}"
```

### 3. Verify signed SLSA build provenance (index digest)

Using GitHub CLI (`gh`):

```bash
gh attestation verify "oci://${IMAGE}@${INDEX_DIGEST}" \
  --repo mafn/SSHTunnel
```

Or using Cosign v3:

```bash
cosign verify-attestation \
  --type "https://slsa.dev/provenance/v1" \
  --certificate-oidc-issuer "$OIDC_ISSUER" \
  --certificate-identity-regexp "$IDENTITY_RE" \
  "${IMAGE}@${INDEX_DIGEST}"
```

### 4. Verify signed per-architecture SPDX SBOM attestation

Using GitHub CLI (`gh`):

```bash
gh attestation verify "oci://${IMAGE}@${ARCH_DIGEST}" \
  --repo mafn/SSHTunnel \
  --predicate-type "https://spdx.dev/Document/v2.3"
```

Or using Cosign v3:

```bash
cosign verify-attestation \
  --type "https://spdx.dev/Document/v2.3" \
  --certificate-oidc-issuer "$OIDC_ISSUER" \
  --certificate-identity-regexp "$IDENTITY_RE" \
  "${IMAGE}@${ARCH_DIGEST}"
```

## Enforcing Verified Images in Deployment

Verifying `:latest` manually does not guarantee that a later `podman pull :latest` (or `AutoUpdate=registry`) retrieves the same digest. For high-assurance deployments:

1. **Verify with Cosign v3 + `gh attestation verify` first, then pin Quadlet units by verified digest** (omitting `AutoUpdate=registry` so unattended mutable tag pulls cannot bypass verification):
   ```ini
   [Container]
   Image=ghcr.io/mafn/sshtunnel/client@sha256:<verified-index-digest>
   ```
   When updating, resolve the candidate digest, run the Cosign v3 and `gh attestation verify` checks above against that exact digest, and only then update the digest in the `.container` unit and restart the service.

> [!NOTE]
> **Why Podman `/etc/containers/policy.json` (`sigstoreSigned`) is not recommended here:**
> Current Podman (`containers/image`) `sigstoreSigned` verification expects a Fulcio `subjectEmail` identity and legacy Sigstore attachment tags, whereas this project signs with GitHub Actions OIDC workflow URI identities and Cosign v3 OCI 1.1 Referrer bundles. Use Cosign v3 + `gh attestation verify` followed by digest-pinned deployment instead.

## Runtime Hardening Notes

- **SSH cryptography**: Both `server/sshd_config` and `client/ssh_config` enforce post-quantum hybrid (`mlkem768x25519-sha256`, `sntrup761x25519-sha512`) and Curve25519 key exchange, AEAD-only ciphers (`chacha20-poly1305`, `aes256-gcm`, `aes128-gcm`), and EtM-only MACs.
- **Least-privilege SSH server**: `AllowTcpForwarding remote`, `PermitTunnel no`, `PermitTTY no`, `AllowAgentForwarding no`, `AllowStreamLocalForwarding no`, no SFTP subsystem, and `/sbin/nologin` shell on the `tunnel` user.
- **Container isolation**: Client runs as dedicated non-root `UID 65532:65532` (avoiding collision with interactive host `UID 1000`) with `DropCapability=ALL` and `ReadOnly=true`. Server runs with `ReadOnly=true`, dedicated `tmpfs` mounts, `NoNewPrivileges=true`, and only the minimal capabilities required for OpenSSH privilege separation.
