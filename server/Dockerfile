FROM alpine:3.25.1@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e

# Apply base image security updates (tradeoff: latest v3.25 security patches over strict bit-for-bit
# apk reproducibility; exact resolved package versions are recorded in the signed per-arch SPDX SBOM)
# and install minimal OpenSSH server (no bash, no sftp-server).
RUN apk upgrade --no-cache \
    && apk add --no-cache \
    openssh-server=~10.6_p2 \
    openssh-keygen=~10.6_p2

# Create necessary directories and a locked-down tunnel user (no interactive shell)
# -D: Don't assign a password
# passwd -u: Unlock the account so SSH public key authentication is permitted
RUN mkdir -p /run/sshd /etc/ssh-tunnel \
    && addgroup -g 65532 -S tunnel \
    && adduser -u 65532 -D -G tunnel -s /sbin/nologin tunnel \
    && passwd -u tunnel \
    && mkdir -p /home/tunnel/.ssh \
    && chmod 700 /home/tunnel/.ssh \
    && chown -R tunnel:tunnel /home/tunnel/.ssh

# Copy SSH daemon configuration outside /etc/ssh so /etc/ssh can be a tmpfs on read-only rootfs
COPY --chmod=0644 sshd_config /etc/ssh-tunnel/sshd_config

# Copy entrypoint script
COPY --chmod=0755 entrypoint.sh /entrypoint.sh

# Expose SSH port
EXPOSE 2222

# Expose forwarded port for Home Assistant tunnel
EXPOSE 8080

# Liveness check: confirm sshd is running and listening on port 2222
# (Check forwarded port 8080 externally for end-to-end tunnel readiness)
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD ["sh", "-c", "pgrep -x sshd >/dev/null && nc -z 127.0.0.1 2222"]

ENTRYPOINT ["/entrypoint.sh"]
