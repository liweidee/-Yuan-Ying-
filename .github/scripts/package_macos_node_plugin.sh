#!/usr/bin/env bash
set -euo pipefail

ARCH="${1:?usage: package_macos_node_plugin.sh <arm64|x64> [node-version]}"
NODE_VERSION="${2:-24.23.0}"

if [[ ! "${NODE_VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Invalid Node.js version: ${NODE_VERSION}" >&2
  exit 1
fi

case "${ARCH}" in
  arm64|x64) ;;
  *)
    echo "Unsupported macOS architecture: ${ARCH}" >&2
    exit 1
    ;;
esac

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT_DIR="${ROOT_DIR}/artifacts/macos-plugins"
mkdir -p "${OUT_DIR}"

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${WORK_DIR}"' EXIT

PLUGIN_ID="nodejs-macos-${ARCH}"
PLATFORM="macos-${ARCH}"
ARCHIVE="node-v${NODE_VERSION}-darwin-${ARCH}.tar.xz"
BASE_URL="https://nodejs.org/dist/v${NODE_VERSION}"

echo "Downloading Node.js ${NODE_VERSION} for macOS ${ARCH}"
curl --fail --location --retry 3 \
  --output "${WORK_DIR}/${ARCHIVE}" \
  "${BASE_URL}/${ARCHIVE}"
curl --fail --location --retry 3 \
  --output "${WORK_DIR}/SHASUMS256.txt" \
  "${BASE_URL}/SHASUMS256.txt"

EXPECTED_SHA="$(
  awk -v archive="${ARCHIVE}" '$2 == archive { print $1 }' \
    "${WORK_DIR}/SHASUMS256.txt"
)"
if [[ -z "${EXPECTED_SHA}" ]]; then
  echo "Cannot find checksum for ${ARCHIVE}" >&2
  exit 1
fi
ACTUAL_SHA="$(shasum -a 256 "${WORK_DIR}/${ARCHIVE}" | awk '{ print $1 }')"
if [[ "${EXPECTED_SHA}" != "${ACTUAL_SHA}" ]]; then
  echo "Node archive checksum mismatch" >&2
  exit 1
fi

tar -xf "${WORK_DIR}/${ARCHIVE}" -C "${WORK_DIR}"
NODE_ROOT="${WORK_DIR}/node-v${NODE_VERSION}-darwin-${ARCH}"
PLUGIN_ROOT="${WORK_DIR}/${PLUGIN_ID}"

NODE_ARCHS="$(lipo -archs "${NODE_ROOT}/bin/node")"
case "${ARCH}" in
  arm64) EXPECTED_ARCH="arm64" ;;
  x64) EXPECTED_ARCH="x86_64" ;;
esac
if [[ "${NODE_ARCHS}" != "${EXPECTED_ARCH}" ]]; then
  echo "Unexpected Node architecture: ${NODE_ARCHS}, expected ${EXPECTED_ARCH}" >&2
  exit 1
fi
echo "Verified Node architecture: ${NODE_ARCHS}"

mkdir -p \
  "${PLUGIN_ROOT}/bin" \
  "${PLUGIN_ROOT}/lib/node_modules"

cp "${NODE_ROOT}/bin/node" "${PLUGIN_ROOT}/bin/node"
cp "${NODE_ROOT}/LICENSE" "${PLUGIN_ROOT}/LICENSE"
cp -R \
  "${NODE_ROOT}/lib/node_modules/npm" \
  "${PLUGIN_ROOT}/lib/node_modules/npm"
chmod 755 "${PLUGIN_ROOT}/bin/node"

# Use a portable wrapper instead of the tar archive's npm symlink. The app's
# ZIP extractor must work on Windows, macOS and Android without relying on
# platform-specific symlink preservation.
cat > "${PLUGIN_ROOT}/bin/npm" <<'EOF'
#!/bin/sh
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
exec "${SCRIPT_DIR}/node" \
  "${SCRIPT_DIR}/../lib/node_modules/npm/bin/npm-cli.js" "$@"
EOF
chmod 755 "${PLUGIN_ROOT}/bin/npm"

if ! test -f "${PLUGIN_ROOT}/lib/node_modules/npm/bin/npm-cli.js"; then
  echo "npm CLI is missing from the Node archive" >&2
  exit 1
fi
if find "${PLUGIN_ROOT}" -type l -print -quit | grep -q .; then
  echo "Plugin package must not contain symbolic links" >&2
  exit 1
fi

cat > "${PLUGIN_ROOT}/plugin.json" <<EOF
{
  "name": "${PLUGIN_ID}",
  "version": "${NODE_VERSION}",
  "title": "Node.js 运行时（macOS ${ARCH}）",
  "desc": "Node.js ${NODE_VERSION} macOS ${ARCH} 独立运行时，不依赖系统 Node。",
  "author": "Node.js contributors",
  "runtime": "binary-runtime",
  "binaries": {
    "${PLATFORM}": "bin/node"
  },
  "installMode": "import",
  "platforms": [
    "${PLATFORM}"
  ],
  "category": "env"
}
EOF

ZIP_NAME="${PLUGIN_ID}-${NODE_VERSION}.zip"
(
  cd "${PLUGIN_ROOT}"
  zip -qry "${OUT_DIR}/${ZIP_NAME}" .
)

MD5_VALUE="$(md5 -q "${OUT_DIR}/${ZIP_NAME}")"
printf '%s  %s\n' "${MD5_VALUE}" "${ZIP_NAME}" \
  > "${OUT_DIR}/${ZIP_NAME}.md5"

echo "Created ${OUT_DIR}/${ZIP_NAME}"
echo "MD5 ${MD5_VALUE}"
