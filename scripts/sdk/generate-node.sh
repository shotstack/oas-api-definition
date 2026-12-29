#!/usr/bin/env bash
set -euo pipefail

# Generate Node/TypeScript SDK using @hey-api/openapi-ts
# Usage: generate-node.sh <spec-file> <output-dir> <version>
#
# Uses hey-api: fetch-based HTTP and tree-shakeable exports, compiled to ESM.

SPEC_FILE="${1:?Usage: generate-node.sh <spec-file> <output-dir> <version>}"
OUTPUT_DIR="${2:?Usage: generate-node.sh <spec-file> <output-dir> <version>}"
VERSION="${3:?Usage: generate-node.sh <spec-file> <output-dir> <version>}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OAS_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

echo "Generating Node/TypeScript SDK v${VERSION}..."

mkdir -p "${OUTPUT_DIR}/src/generated"

# The bundled spec: from the YAML sources, hey-api reads the asset discriminator
# mapping and the oneOf refs as different schemas and types every asset as never.
# Run npx from the OAS root so it finds the locally-installed hey-api package.
cd "${OAS_ROOT}"
SDK_SPEC="${SPEC_FILE}" SDK_OUTPUT="${OUTPUT_DIR}/src/generated" \
  npx @hey-api/openapi-ts --file "${SCRIPT_DIR}/openapi-ts.sdk.config.mjs"
cd -

# Write package.json for the generated SDK
cat > "${OUTPUT_DIR}/package.json" << EOF
{
  "name": "shotstack-sdk",
  "version": "${VERSION}",
  "description": "Official Node SDK for the Shotstack Cloud Video Editing API",
  "type": "module",
  "main": "./dist/index.js",
  "module": "./dist/index.js",
  "types": "./dist/index.d.ts",
  "exports": {
    ".": {
      "types": "./dist/index.d.ts",
      "default": "./dist/index.js"
    }
  },
  "files": ["dist"],
  "scripts": {
    "build": "tsc",
    "prepack": "npm run build"
  },
  "license": "MIT",
  "repository": {
    "type": "git",
    "url": "https://github.com/shotstack/shotstack-sdk-node.git"
  },
  "keywords": ["shotstack", "video", "video-editing", "video-api", "cloud-video"],
  "engines": {
    "node": ">=18"
  },
  "devDependencies": {
    "typescript": "^5.7.0"
  }
}
EOF

# Write tsconfig.json
cat > "${OUTPUT_DIR}/tsconfig.json" << EOF
{
  "compilerOptions": {
    "target": "ES2022",
    "module": "NodeNext",
    "moduleResolution": "NodeNext",
    "declaration": true,
    "outDir": "./dist",
    "rootDir": "./src",
    "strict": true,
    "skipLibCheck": true,
    "esModuleInterop": true
  },
  "include": ["src/**/*"]
}
EOF

# Write index.ts that re-exports everything
cat > "${OUTPUT_DIR}/src/index.ts" << 'EOF'
export * from './generated/types.gen.js';
export * from './generated/sdk.gen.js';
export { client } from './generated/client.gen.js';
EOF

echo "Node/TypeScript SDK generated at ${OUTPUT_DIR}"
