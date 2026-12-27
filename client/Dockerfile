FROM alpine:3.25.1@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e

# Apply base image security updates and install minimal OpenSSH client and autossh (no bash, no curl)
RUN apk upgrade --no-cache \
    && apk add --no-cache \
    openssh-client-default=~10.6_p2 \
    autossh=~1.4g

# Create dedicated non-root user for tunnel client
RUN addgroup -g 1000 -S tunnel \
    && adduser -u 1000 -S -G tunnel -s /sbin/nologin -H tunnel \
    && mkdir -p /etc/ssh-tunnel

# Copy SSH client configuration and scripts
COPY --chmod=0644 ssh_config /etc/ssh-tunnel/ssh_config
COPY --chmod=0755 connect.sh /connect.sh
COPY --chmod=0755 healthcheck.sh /healthcheck.sh

USER 1000:1000

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
    CMD ["/healthcheck.sh"]

ENTRYPOINT ["/connect.sh"]
