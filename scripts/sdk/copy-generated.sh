#!/usr/bin/env bash
set -euo pipefail

# Copy freshly generated SDK code into an SDK repo checkout.
# Usage: copy-generated.sh <language> <generated-dir> <sdk-dir>

LANGUAGE="${1:?Usage: copy-generated.sh <language> <generated-dir> <sdk-dir>}"
GENERATED_DIR="$(cd "${2:?Usage: copy-generated.sh <language> <generated-dir> <sdk-dir>}" && pwd)"
SDK_DIR="${3:?Usage: copy-generated.sh <language> <generated-dir> <sdk-dir>}"
export GENERATED_DIR

cd "${SDK_DIR}"
if [ "${LANGUAGE}" = "node" ] || [ "${LANGUAGE}" = "typescript" ]; then
  # Remove old generated code (both new hey-api and old openapi-generator output)
  rm -rf src/generated/ src/api/ src/model/ dist/
  rm -f src/*.js src/ApiClient.js
  mkdir -p src/generated/
  cp -r ${GENERATED_DIR}/src/generated/* src/generated/
  [ -f ${GENERATED_DIR}/src/index.ts ] && cp ${GENERATED_DIR}/src/index.ts src/index.ts
  # Always overwrite tsconfig with the generated one (hey-api needs specific settings)
  [ -f ${GENERATED_DIR}/tsconfig.json ] && cp ${GENERATED_DIR}/tsconfig.json tsconfig.json
  cp ${GENERATED_DIR}/package.json package.json
elif [ "${LANGUAGE}" = "php" ]; then
  rm -rf src/Api/ src/Model/ src/ApiException.php src/Configuration.php src/HeaderSelector.php src/ObjectSerializer.php
  cp -r ${GENERATED_DIR}/src/* src/
  cp ${GENERATED_DIR}/composer.json composer.json
elif [ "${LANGUAGE}" = "python" ]; then
  rm -rf shotstack_sdk/
  cp -r ${GENERATED_DIR}/shotstack_sdk shotstack_sdk
  cp ${GENERATED_DIR}/setup.py ${GENERATED_DIR}/requirements.txt .
  [ -f ${GENERATED_DIR}/setup.cfg ] && cp ${GENERATED_DIR}/setup.cfg setup.cfg
elif [ "${LANGUAGE}" = "ruby" ]; then
  rm -rf lib/
  cp -r ${GENERATED_DIR}/lib lib
  cp ${GENERATED_DIR}/shotstack.gemspec shotstack.gemspec
fi
echo "Copy complete for ${LANGUAGE}"
