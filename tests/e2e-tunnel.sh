#!/usr/bin/env bash
set -euo pipefail

# End-to-end integration tests for the hardened SSH tunnel server & client containers.
# Tests:
#   1. Reverse SSH forwarding under --read-only, minimal capabilities, and non-root client UID 65532
#   2. Server and client healthchecks
#   3. Rejection of interactive shell execution on server (nologin / PermitTTY no)
#   4. Failure when known_hosts is missing under StrictHostKeyChecking=yes
#   5. Failure when known_hosts contains an incorrect server host key
#   6. Automatic autossh reconnection after server restart

SERVER_IMAGE="${SERVER_IMAGE:-ssh-tunnel-server:e2e}"
CLIENT_IMAGE="${CLIENT_IMAGE:-ssh-tunnel-client:e2e}"
ALPINE_BASE=$(awk '/^FROM / {print $2; exit}' ./server/Dockerfile)

RUN_ID="e2e-$$"
NET_NAME="ssh-tunnel-${RUN_ID}"
SRV_NAME="ssh-srv-${RUN_ID}"
CLI_NAME="ssh-cli-${RUN_ID}"
BACKEND_NAME="http-backend-${RUN_ID}"
TMP_DIR=$(mktemp -d)

cleanup() {
    docker rm -f "$CLI_NAME" "$SRV_NAME" "$BACKEND_NAME" "${CLI_NAME}-missing" "${CLI_NAME}-badkey" >/dev/null 2>&1 || true
    docker network rm "$NET_NAME" >/dev/null 2>&1 || true
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT

wait_for_tunnel() {
    local attempts=20
    local i=0
    while [ "$i" -lt "$attempts" ]; do
        resp=$(docker run --rm --network "$NET_NAME" "$ALPINE_BASE" \
            sh -c "wget -qO- -T 2 http://${SRV_NAME}:8080 2>/dev/null || true")
        if [ "$resp" = "TUNNEL_WORKS" ]; then
            return 0
        fi
        i=$((i + 1))
        sleep 1
    done
    return 1
}

echo "==> Building server and client images..."
docker build -q -t "$SERVER_IMAGE" ./server >/dev/null
docker build -q -t "$CLIENT_IMAGE" ./client >/dev/null

echo "==> Generating test SSH keys..."
mkdir -p "$TMP_DIR/server-keys" "$TMP_DIR/client-keys" "$TMP_DIR/client-keys-missing" "$TMP_DIR/client-keys-badkey"
ssh-keygen -q -t ed25519 -f "$TMP_DIR/server-keys/ssh_host_ed25519_key" -N ""
ssh-keygen -q -t ed25519 -f "$TMP_DIR/client-keys/id_ed25519" -N ""
ssh-keygen -q -t ed25519 -f "$TMP_DIR/wrong_host_key" -N ""

cp "$TMP_DIR/client-keys/id_ed25519.pub" "$TMP_DIR/server-keys/authorized_keys"
printf '[%s]:2222 %s\n' "$SRV_NAME" "$(cat "$TMP_DIR/server-keys/ssh_host_ed25519_key.pub")" \
    > "$TMP_DIR/client-keys/known_hosts"

# Prepare missing-known_hosts and wrong-host-key directories
cp "$TMP_DIR/client-keys/id_ed25519" "$TMP_DIR/client-keys-missing/id_ed25519"
cp "$TMP_DIR/client-keys/id_ed25519" "$TMP_DIR/client-keys-badkey/id_ed25519"
printf '[%s]:2222 %s\n' "$SRV_NAME" "$(cat "$TMP_DIR/wrong_host_key.pub")" \
    > "$TMP_DIR/client-keys-badkey/known_hosts"

# Make test key files readable by non-root UID 65532 inside the test container
# (production hosts use chown -R 65532:65532 + chmod 600/700; CI runners are non-root).
chmod 755 "$TMP_DIR" "$TMP_DIR/server-keys" "$TMP_DIR/client-keys" "$TMP_DIR/client-keys-missing" "$TMP_DIR/client-keys-badkey"
chmod 644 "$TMP_DIR/client-keys/id_ed25519" "$TMP_DIR/client-keys/known_hosts" \
    "$TMP_DIR/client-keys-missing/id_ed25519" \
    "$TMP_DIR/client-keys-badkey/id_ed25519" "$TMP_DIR/client-keys-badkey/known_hosts" \
    "$TMP_DIR/server-keys/ssh_host_ed25519_key.pub"
chmod 600 "$TMP_DIR/server-keys/ssh_host_ed25519_key" "$TMP_DIR/server-keys/authorized_keys"

docker network create "$NET_NAME" >/dev/null

echo "==> Starting dummy backend HTTP server on port 8123..."
docker run -d --name "$BACKEND_NAME" --network "$NET_NAME" "$ALPINE_BASE" \
    sh -c 'while true; do printf "HTTP/1.1 200 OK\r\nContent-Length: 12\r\n\r\nTUNNEL_WORKS" | nc -l -p 8123; done' >/dev/null

echo "==> Starting hardened server container (--read-only, minimal caps)..."
docker run -d --name "$SRV_NAME" --network "$NET_NAME" \
    -v "$TMP_DIR/server-keys:/ssh-keys:ro" \
    --security-opt no-new-privileges:true \
    --cap-drop ALL \
    --cap-add SETUID \
    --cap-add SETGID \
    --cap-add CHOWN \
    --cap-add DAC_OVERRIDE \
    --cap-add SYS_CHROOT \
    --read-only \
    --tmpfs /tmp:size=100m,noexec,nosuid,nodev \
    --tmpfs /run:size=10m,noexec,nosuid,nodev \
    --tmpfs /etc/ssh:size=10m,noexec,nosuid,nodev \
    --tmpfs /home/tunnel/.ssh:size=10m,noexec,nosuid,nodev \
    "$SERVER_IMAGE" >/dev/null

sleep 2
echo "==> Test 1: Verifying server healthcheck..."
docker exec "$SRV_NAME" sh -c 'pgrep -x sshd >/dev/null && nc -z 127.0.0.1 2222'

echo "==> Test 2: Verifying missing known_hosts fails cleanly..."
if docker run --rm --name "${CLI_NAME}-missing" --network "$NET_NAME" \
    -v "$TMP_DIR/client-keys-missing:/ssh-keys:ro" \
    -e "SERVER_HOST=${SRV_NAME}" \
    -e SERVER_PORT=2222 \
    -e "LOCAL_HOMEASSISTANT_HOST=${BACKEND_NAME}" \
    --security-opt no-new-privileges:true \
    --cap-drop ALL \
    --read-only \
    --tmpfs /tmp:size=50m,noexec,nosuid,nodev \
    "$CLIENT_IMAGE" >/dev/null 2>&1; then
    echo "FAIL: Client unexpectedly succeeded without known_hosts" >&2
    exit 1
fi
echo "PASS: Missing known_hosts rejected"

echo "==> Test 3: Verifying wrong server host key is rejected..."
docker run -d --name "${CLI_NAME}-badkey" --network "$NET_NAME" \
    -v "$TMP_DIR/client-keys-badkey:/ssh-keys:ro" \
    -e "SERVER_HOST=${SRV_NAME}" \
    -e SERVER_PORT=2222 \
    -e "LOCAL_HOMEASSISTANT_HOST=${BACKEND_NAME}" \
    --security-opt no-new-privileges:true \
    --cap-drop ALL \
    --read-only \
    --tmpfs /tmp:size=50m,noexec,nosuid,nodev \
    "$CLIENT_IMAGE" >/dev/null
sleep 3
bad_resp=$(docker run --rm --network "$NET_NAME" "$ALPINE_BASE" \
    sh -c "wget -qO- -T 2 http://${SRV_NAME}:8080 2>/dev/null || true")
docker rm -f "${CLI_NAME}-badkey" >/dev/null 2>&1 || true
if [ "$bad_resp" = "TUNNEL_WORKS" ]; then
    echo "FAIL: Tunnel was established despite wrong host key!" >&2
    exit 1
fi
echo "PASS: Wrong host key rejected"

echo "==> Test 4: Starting hardened non-root client container (UID 65532, --read-only, DropCapability=ALL)..."
docker run -d --name "$CLI_NAME" --network "$NET_NAME" \
    -v "$TMP_DIR/client-keys:/ssh-keys:ro" \
    -e "SERVER_HOST=${SRV_NAME}" \
    -e SERVER_PORT=2222 \
    -e SERVER_USER=tunnel \
    -e "LOCAL_HOMEASSISTANT_HOST=${BACKEND_NAME}" \
    -e LOCAL_HOMEASSISTANT_PORT=8123 \
    -e REMOTE_PORT=8080 \
    --security-opt no-new-privileges:true \
    --cap-drop ALL \
    --read-only \
    --tmpfs /tmp:size=50m,noexec,nosuid,nodev \
    "$CLIENT_IMAGE" >/dev/null

client_uid=$(docker exec "$CLI_NAME" id -u)
if [ "$client_uid" != "65532" ]; then
    echo "FAIL: Expected client UID 65532, got ${client_uid}" >&2
    exit 1
fi

if ! wait_for_tunnel; then
    echo "FAIL: Reverse tunnel did not forward HTTP traffic" >&2
    docker logs "$SRV_NAME" >&2 || true
    docker logs "$CLI_NAME" >&2 || true
    exit 1
fi
docker exec "$CLI_NAME" /healthcheck.sh
echo "PASS: Reverse tunnel forwarded HTTP traffic and client healthcheck passed (UID ${client_uid})"

echo "==> Test 5: Verifying interactive command execution is denied by /sbin/nologin..."
if docker exec "$CLI_NAME" ssh \
    -F /etc/ssh-tunnel/ssh_config \
    -i /tmp/.ssh/id_ed25519 \
    -o UserKnownHostsFile=/tmp/.ssh/known_hosts \
    -p 2222 "tunnel@${SRV_NAME}" true >/dev/null 2>&1; then
    echo "FAIL: Server allowed shell command execution for tunnel user!" >&2
    exit 1
fi
echo "PASS: Interactive shell execution denied"

echo "==> Test 6: Verifying automatic autossh reconnection after server restart..."
docker restart "$SRV_NAME" >/dev/null
if ! wait_for_tunnel; then
    echo "FAIL: Client failed to reconnect after server restart" >&2
    docker logs "$SRV_NAME" >&2 || true
    docker logs "$CLI_NAME" >&2 || true
    exit 1
fi
echo "PASS: Client reconnected automatically after server restart"

echo "ALL E2E TESTS PASSED!"
