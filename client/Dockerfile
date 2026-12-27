FROM alpine:3.25.1@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e

# Apply base image security updates (tradeoff: latest v3.25 security patches over strict bit-for-bit
# apk reproducibility; exact resolved package versions are recorded in the signed per-arch SPDX SBOM)
# and install minimal OpenSSH client and autossh (no bash, no curl).
RUN apk upgrade --no-cache \
    && apk add --no-cache \
    openssh-client-default=~10.6_p2 \
    autossh=~1.4g

# Create dedicated non-root user (UID/GID 65532 avoids collision with interactive host UID 1000)
RUN addgroup -g 65532 -S tunnel \
    && adduser -u 65532 -S -G tunnel -s /sbin/nologin -H tunnel \
    && mkdir -p /etc/ssh-tunnel

# Copy SSH client configuration and scripts
COPY --chmod=0644 ssh_config /etc/ssh-tunnel/ssh_config
COPY --chmod=0755 connect.sh /connect.sh
COPY --chmod=0755 healthcheck.sh /healthcheck.sh

USER 65532:65532

# Local process liveness check (verify end-to-end tunnel readiness on the server forwarded port)
HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
    CMD ["/healthcheck.sh"]

ENTRYPOINT ["/connect.sh"]
