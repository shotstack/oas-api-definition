#!/usr/bin/env bash
set -euo pipefail

# Run language-specific smoke tests on generated SDK code.
# Verifies that generated code compiles/imports without errors.
# Usage: smoke-test.sh <language> <sdk-dir>

LANGUAGE="${1:?Usage: smoke-test.sh <language> <sdk-dir>}"
SDK_DIR="${2:?Usage: smoke-test.sh <language> <sdk-dir>}"
SDK_DIR="$(cd "${SDK_DIR}" && pwd)"

# A GET /render/{id} response from the spec's examples. Its edit holds several
# asset types, so deserialising it exercises the asset unions.
RENDER_FIXTURE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/fixtures/render-response.json"
export RENDER_FIXTURE

echo "Running smoke tests for ${LANGUAGE} SDK at ${SDK_DIR}..."

case "${LANGUAGE}" in
  node|typescript)
    echo "→ TypeScript type-check..."
    cd "${SDK_DIR}"
    npm install --ignore-scripts 2>/dev/null || true
    # Use npx -p typescript to ensure we get the real TypeScript compiler, not the 'tsc' npm package
    npx -p typescript tsc --noEmit --skipLibCheck
    echo "→ Install check (packed tarball, empty project)..."
    tmp="$(mktemp -d)"
    # prepack builds dist/, which the SDK repo doesn't ignore: remove it so it isn't committed.
    (cd "${SDK_DIR}" && npm install --no-audit --no-fund -q && npm pack -q --pack-destination "${tmp}" && rm -rf dist)
    cd "${tmp}"
    npm init -y -q >/dev/null
    npm install --no-audit --no-fund -q "./shotstack-sdk-$(cat "${SDK_DIR}/.oas-version").tgz" typescript@5
    # A request against a local server: the key header and the edit body must arrive intact.
    node --input-type=module -e '
import http from "node:http";
import { client, postRender } from "shotstack-sdk";
const seen = await new Promise((resolve) => {
  const server = http.createServer((req, res) => {
    let body = "";
    req.on("data", (chunk) => (body += chunk));
    req.on("end", () => {
      res.setHeader("content-type", "application/json");
      res.end(JSON.stringify({ success: true, message: "Created", response: { id: "x" } }));
      server.close();
      resolve({ key: req.headers["x-api-key"], body: JSON.parse(body) });
    });
  });
  server.listen(0, async () => {
    client.setConfig({ baseUrl: `http://127.0.0.1:${server.address().port}`, headers: { "x-api-key": "k" } });
    await postRender({ body: { timeline: { tracks: [{ clips: [{ asset: { type: "video", src: "https://example.com/a.mp4" }, start: 0, length: 5 }] }] }, output: { format: "mp4", resolution: "sd" } } });
  });
});
if (seen.key !== "k" || seen.body.timeline.tracks[0].clips[0].asset.type !== "video") {
  console.error("Request did not arrive intact:", JSON.stringify(seen));
  process.exit(1);
}
console.log("Request:", JSON.stringify(seen.body));'
    # CommonJS consumers load ESM through require() from Node 22.
    if [ "$(node -p 'process.versions.node.split(".")[0]')" -ge 22 ]; then
      node -e 'require("shotstack-sdk")'
    fi
    printf '%s\n' 'import type { Edit } from "shotstack-sdk";' 'const e: Edit = { timeline: { tracks: [{ clips: [{ asset: { type: "video", src: "https://example.com/a.mp4", trim: 3 }, start: 0, length: 5 }] }] }, output: { format: "mp4" } };' 'export default e;' > c.ts
    npx -q tsc --noEmit --strict --module nodenext --moduleResolution nodenext c.ts
    rm -rf "${tmp}"
    echo "✓ Node/TypeScript smoke tests passed"
    ;;

  php)
    if ! command -v php &>/dev/null; then
      echo "✗ php not found — skipping (install PHP or use setup-php action in CI)"
      exit 1
    fi
    echo "→ PHP syntax check..."
    php_errors=0
    while IFS= read -r -d '' file; do
      if ! php -l "$file" 2>&1 | grep -q "No syntax errors"; then
        php -l "$file" 2>&1
        php_errors=$((php_errors + 1))
      fi
    done < <(find "${SDK_DIR}/src" -name "*.php" -print0)
    if [ "${php_errors}" -gt 0 ]; then
      echo "✗ ${php_errors} PHP syntax errors found"
      exit 1
    fi
    if grep -q '"version"' "${SDK_DIR}/composer.json"; then
      echo "✗ composer.json must not set a version: Packagist takes it from the tag"
      exit 1
    fi
    echo "→ Install check (Composer path repository, empty project)..."
    tmp="$(mktemp -d)"
    cd "${tmp}"
    composer init --no-interaction --quiet --name=smoke/php
    composer config repositories.sdk path "${SDK_DIR}"
    composer require --no-interaction --quiet "shotstack/shotstack-sdk-php:*@dev"
    cat > check.php <<'PHP'
<?php
require 'vendor/autoload.php';

use Shotstack\Client\Model\{Clip, Edit, Output, RenderResponse, Timeline, Track, VideoAsset};
use Shotstack\Client\ObjectSerializer;

$clip = new Clip(['asset' => new VideoAsset(['type' => 'video', 'src' => 'https://example.com/a.mp4']), 'start' => 0, 'length' => 5]);
$edit = new Edit([
    'timeline' => new Timeline(['tracks' => [new Track(['clips' => [$clip]])]]),
    'output' => new Output(['format' => 'mp4', 'resolution' => 'sd']),
]);
$json = json_encode(ObjectSerializer::sanitizeForSerialization($edit));
if (strpos($json, '"type":"video"') === false) {
    fwrite(STDERR, "Edit serialised without its asset type: $json\n");
    exit(1);
}

$render = ObjectSerializer::deserialize(json_decode(file_get_contents(getenv('RENDER_FIXTURE'))), RenderResponse::class);
if ($render->getResponse()->getId() !== '2abd5c11-0f3d-4c6d-ba20-235fc9b8e8b7') {
    fwrite(STDERR, "Render response did not deserialise\n");
    exit(1);
}
$tracks = $render->getResponse()->getData()->getTimeline()->getTracks();
$timings = [$tracks[0]->getClips()[0]->getLength(), $tracks[1]->getClips()[1]->getStart(), $tracks[2]->getClips()[0]->getLength()];
if ($timings !== [4, 11.5, 'end']) {
    fwrite(STDERR, "Clip timings lost: " . json_encode(ObjectSerializer::sanitizeForSerialization($timings)) . "\n");
    exit(1);
}
echo "Edit: $json\n";
PHP
    php check.php
    rm -rf "${tmp}"
    echo "✓ PHP smoke tests passed"
    ;;

  python)
    if ! command -v python3 &>/dev/null; then
      echo "✗ python3 not found — skipping"
      exit 1
    fi
    echo "→ Python syntax check..."
    py_errors=0
    while IFS= read -r -d '' file; do
      if ! python3 -m py_compile "$file" 2>/dev/null; then
        echo "  Syntax error: $file"
        py_errors=$((py_errors + 1))
      fi
    done < <(find "${SDK_DIR}/shotstack_sdk" -name "*.py" -not -path "*/test/*" -not -path "*/__pycache__/*" -print0)
    if [ "${py_errors}" -gt 0 ]; then
      echo "✗ ${py_errors} Python syntax errors found"
      exit 1
    fi
    echo "→ Install check (built wheel, empty virtualenv)..."
    tmp="$(mktemp -d)"
    version="$(cat "${SDK_DIR}/.oas-version")"
    # Builds the sdist, then the wheel from it, as a release does.
    uv build --quiet -o "${tmp}/dist" "${SDK_DIR}"
    if ! ls "${tmp}/dist/shotstack_sdk-${version}-"*.whl >/dev/null 2>&1; then
      echo "✗ Wheel is not version ${version}: $(ls "${tmp}/dist")"
      exit 1
    fi
    uv venv --quiet "${tmp}/venv"
    VIRTUAL_ENV="${tmp}/venv" uv pip install --quiet "${tmp}/dist/"*.whl
    cd "${tmp}"
    "${tmp}/venv/bin/python" -I - <<'PY'
import json
import os

from shotstack_sdk.api.edit_api import EditApi  # noqa: F401  (the API module must import)
from shotstack_sdk.api_client import ApiClient
from shotstack_sdk.model.clip import Clip
from shotstack_sdk.model.edit import Edit
from shotstack_sdk.model.output import Output
from shotstack_sdk.model.render_response import RenderResponse
from shotstack_sdk.model.timeline import Timeline
from shotstack_sdk.model.track import Track
from shotstack_sdk.model.video_asset import VideoAsset

asset = VideoAsset(type="video", src="https://example.com/a.mp4")
edit = Edit(
    timeline=Timeline(tracks=[Track(clips=[Clip(asset=asset, start=0.0, length=5.0)])]),
    output=Output(format="mp4", resolution="sd"),
)
serialised = json.dumps(ApiClient().sanitize_for_serialization(edit))
assert '"type": "video"' in serialised, serialised

# Merge-field placeholders stand in for numbers in templates. trim accepts only numbers in the spec.
VideoAsset(type="video", src="https://example.com/a.mp4", trim="{{ TRIM }}")


class Response:
    data = open(os.environ["RENDER_FIXTURE"]).read()


render = ApiClient().deserialize(Response(), (RenderResponse,), True)
assert render.response.id == "2abd5c11-0f3d-4c6d-ba20-235fc9b8e8b7", render

# Leftovers from another generator version must not ship.
package = os.path.dirname(__import__("shotstack_sdk").__file__)
stale = [f for f in os.listdir(package) if f.endswith(".py") and "pydantic" in open(os.path.join(package, f)).read()]
assert not stale, f"modules from another generator: {stale}"
print("Edit:", serialised)
PY
    rm -rf "${tmp}"
    echo "✓ Python smoke tests passed"
    ;;

  ruby)
    if ! command -v ruby &>/dev/null; then
      echo "✗ ruby not found — skipping"
      exit 1
    fi
    echo "→ Ruby syntax check..."
    ruby_errors=0
    while IFS= read -r -d '' file; do
      if ! ruby -c "$file" 2>/dev/null | grep -q "Syntax OK"; then
        ruby -c "$file" 2>&1
        ruby_errors=$((ruby_errors + 1))
      fi
    done < <(find "${SDK_DIR}/lib" -name "*.rb" -print0)
    if [ "${ruby_errors}" -gt 0 ]; then
      echo "✗ ${ruby_errors} Ruby syntax errors found"
      exit 1
    fi
    echo "→ Install check (built gem, empty GEM_HOME)..."
    tmp="$(mktemp -d)"
    version="$(cat "${SDK_DIR}/.oas-version")"
    (cd "${SDK_DIR}" && gem build --silent shotstack.gemspec -o "${tmp}/shotstack.gem")
    stray="$(gem spec "${tmp}/shotstack.gem" files | grep '^- ' | grep -vE '^- (lib/|README\.md$)' || true)"
    if [ -n "${stray}" ]; then
      echo "✗ Gem packs files outside lib/: $(echo "${stray}" | head -3 | tr '\n' ' ')"
      exit 1
    fi
    GEM_HOME="${tmp}/gems" gem install --silent "${tmp}/shotstack.gem"
    if ! GEM_HOME="${tmp}/gems" gem list shotstack | grep -q "(${version})"; then
      echo "✗ Gem is not version ${version}: $(GEM_HOME="${tmp}/gems" gem list shotstack)"
      exit 1
    fi
    cd "${tmp}"
    GEM_HOME="${tmp}/gems" GEM_PATH="${tmp}/gems" ruby - <<'RUBY'
require "json"
require "shotstack"

asset = Shotstack::VideoAsset.new(type: "video", src: "https://example.com/a.mp4")
edit = Shotstack::Edit.new(
  timeline: Shotstack::Timeline.new(tracks: [Shotstack::Track.new(clips: [Shotstack::Clip.new(asset: asset, start: 0, length: 5)])]),
  output: Shotstack::Output.new(format: "mp4", resolution: "sd")
)
json = edit.to_hash.to_json
abort("Edit serialised without its asset type: #{json}") unless json.include?('"type":"video"')

render = Shotstack::RenderResponse.build_from_hash(JSON.parse(File.read(ENV.fetch("RENDER_FIXTURE"))))
abort("Render response did not deserialise") unless render.response.id == "2abd5c11-0f3d-4c6d-ba20-235fc9b8e8b7"
tracks = render.response.data.timeline.tracks
timings = [tracks[0].clips[0].length, tracks[1].clips[1].start, tracks[2].clips[0].length]
abort("Clip timings lost: #{timings.inspect}") unless timings == [4, 11.5, "end"]
puts "Edit: #{json}"
RUBY
    rm -rf "${tmp}"
    echo "✓ Ruby smoke tests passed"
    ;;

  *)
    echo "Unknown language: ${LANGUAGE}" >&2
    echo "Supported: node, php, python, ruby" >&2
    exit 1
    ;;
esac
