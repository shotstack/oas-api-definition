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
  if [ -f ${GENERATED_DIR}/package.json ]; then
    node -e "
      const pkg = JSON.parse(require('fs').readFileSync('package.json', 'utf-8'));
      const gen = JSON.parse(require('fs').readFileSync(process.env.GENERATED_DIR + '/package.json', 'utf-8'));
      pkg.version = gen.version;
      // Ensure modern TypeScript for hey-api generated code
      if (!pkg.devDependencies) pkg.devDependencies = {};
      pkg.devDependencies.typescript = '^5.7.0';
      // Remove outdated deps from old openapi-generator SDK
      delete pkg.dependencies?.['es6-promise'];
      delete pkg.dependencies?.['url-parse'];
      delete pkg.devDependencies?.['@types/url-parse'];
      require('fs').writeFileSync('package.json', JSON.stringify(pkg, null, 2) + '\n');
    "
  fi
elif [ "${LANGUAGE}" = "php" ]; then
  rm -rf src/Api/ src/Model/ src/ApiException.php src/Configuration.php src/HeaderSelector.php src/ObjectSerializer.php
  cp -r ${GENERATED_DIR}/src/* src/
  cp ${GENERATED_DIR}/composer.json composer.json
elif [ "${LANGUAGE}" = "python" ]; then
  rm -rf shotstack_sdk/api/ shotstack_sdk/model/ shotstack_sdk/models/
  cp -r ${GENERATED_DIR}/shotstack_sdk/* shotstack_sdk/
  # Generator v5.4.0 outputs to models/ but SDK expects model/
  if [ -d shotstack_sdk/models ] && [ ! -d shotstack_sdk/model ]; then
    mv shotstack_sdk/models shotstack_sdk/model
    mkdir -p shotstack_sdk/models
    echo "from shotstack_sdk.model import *" > shotstack_sdk/models/__init__.py
  fi
elif [ "${LANGUAGE}" = "ruby" ]; then
  rm -rf lib/shotstack/api/ lib/shotstack/models/
  cp -r ${GENERATED_DIR}/lib/shotstack/* lib/shotstack/
fi
echo "Copy complete for ${LANGUAGE}"
