#!/usr/bin/env bash
set -euo pipefail

# Regenerate one SDK checkout from this repo's spec, then check it.
# Runs the same steps locally as the regenerate-sdk workflow does in CI.
# Needs `pnpm install` in this repo and the language's toolchain on PATH.
# Usage: regenerate.sh <language> <sdk-dir> <oas-version> [sdk-version]

LANGUAGE="${1:?Usage: regenerate.sh <language> <sdk-dir> <oas-version> [sdk-version]}"
SDK_DIR="$(cd "${2:?Usage: regenerate.sh <language> <sdk-dir> <oas-version> [sdk-version]}" && pwd)"
OAS_VERSION="${3:?Usage: regenerate.sh <language> <sdk-dir> <oas-version> [sdk-version]}"
SDK_VERSION="${4:-${OAS_VERSION}}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OAS_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${WORK_DIR}"' EXIT

(cd "${OAS_ROOT}" && bash scripts/sdk/bundle-spec.sh "${WORK_DIR}/spec.json")

# The generators run from the SDK checkout: generate-python.sh pins its
# generator version in the working directory's openapitools.json.
(cd "${SDK_DIR}" && bash "${SCRIPT_DIR}/generate-${LANGUAGE}.sh" "${WORK_DIR}/spec.json" "${WORK_DIR}/generated" "${SDK_VERSION}")

bash "${SCRIPT_DIR}/copy-generated.sh" "${LANGUAGE}" "${WORK_DIR}/generated" "${SDK_DIR}"

if [ -f "${SDK_DIR}/scripts/post-generate.sh" ]; then
  (cd "${SDK_DIR}" && bash scripts/post-generate.sh)
fi

bash "${SCRIPT_DIR}/smoke-test.sh" "${LANGUAGE}" "${SDK_DIR}"
node "${SCRIPT_DIR}/conformance-check.mjs" "${WORK_DIR}/spec.json" "${LANGUAGE}" "${SDK_DIR}"

echo "${OAS_VERSION}" > "${SDK_DIR}/.oas-version"
