#!/bin/bash
# Usage: ./build.sh [npm-registry-url]   (or set NPM_REGISTRY, CA_DIR, CLAUDE_VERSION, PLAYWRIGHT)
cd "$(dirname "$0")" || exit 1
mkdir -p certs
rm -f certs/*.crt
if [ -n "$CA_DIR" ]; then cp "$CA_DIR"/*.crt certs/ || exit 1; fi
docker build ${BUILD_NETWORK:+--network "$BUILD_NETWORK"} \
  ${1:+--build-arg NPM_REGISTRY="$1"} ${NPM_REGISTRY:+--build-arg NPM_REGISTRY="$NPM_REGISTRY"} \
  ${CLAUDE_VERSION:+--build-arg CLAUDE_VERSION="$CLAUDE_VERSION"} \
  ${PLAYWRIGHT:+--build-arg PLAYWRIGHT="$PLAYWRIGHT"} \
  ${REFLECTOR:+--build-arg REFLECTOR="$REFLECTOR"} \
  -t "${AID_IMAGE:-aid:latest}" .
