#!/usr/bin/env bash
 set -Eeuo pipefail
 
 readonly CONTAINER_NAME="dvwa"
 readonly IMAGE="vulnerables/web-dvwa"
 readonly URL="http://127.0.0.1/"
 
 fail() {
   echo "ERROR: $*" >&2
   docker ps -a --filter "name=^/${CONTAINER_NAME}$" >&2 || true
   docker logs --tail 100 "$CONTAINER_NAME" >&2 || true
   exit 1
 }
 
 trap 'fail "Installation failed at line $LINENO."' ERR
 export DEBIAN_FRONTEND=noninteractive
 
 apt-get update
 apt-get install -y --no-install-recommends docker.io curl ca-certificates
 
 systemctl enable docker
 systemctl start docker
 systemctl is-active --quiet docker || fail "Docker is not active"
 
 docker pull "$IMAGE"
 docker rm -f "$CONTAINER_NAME" >/dev/null 2>&1 || true
 
 docker run -d \
   --name "$CONTAINER_NAME" \
   --restart unless-stopped \
   -p 80:80 \
   "$IMAGE" >/dev/null
 
 for attempt in $(seq 1 60); do
   if curl --silent --show-error --fail --max-time 5 "$URL" >/dev/null; then
     echo "DVWA is ready at $URL"
     exit 0
   fi
   docker inspect -f '{{.State.Running}}' "$CONTAINER_NAME" 2>/dev/null | grep -q true || fail "DVWA stopped before becoming ready"
   sleep 2
 done
 
 fail "DVWA did not become ready within 120 seconds"