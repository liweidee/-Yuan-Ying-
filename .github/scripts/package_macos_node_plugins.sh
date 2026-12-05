#!/usr/bin/env bash
set -euo pipefail

NODE_VERSION="${1:-24.23.0}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT_DIR="${ROOT_DIR}/artifacts/macos-plugins"

bash "${ROOT_DIR}/.github/scripts/package_macos_node_plugin.sh" \
  arm64 "${NODE_VERSION}"
bash "${ROOT_DIR}/.github/scripts/package_macos_node_plugin.sh" \
  x64 "${NODE_VERSION}"

ARM64_ZIP="nodejs-macos-arm64-${NODE_VERSION}.zip"
X64_ZIP="nodejs-macos-x64-${NODE_VERSION}.zip"
ARM64_MD5="$(awk '{ print $1 }' "${OUT_DIR}/${ARM64_ZIP}.md5")"
X64_MD5="$(awk '{ print $1 }' "${OUT_DIR}/${X64_ZIP}.md5")"
ARM64_SIZE="$(stat -f%z "${OUT_DIR}/${ARM64_ZIP}")"
X64_SIZE="$(stat -f%z "${OUT_DIR}/${X64_ZIP}")"

(
  cd "${OUT_DIR}"
  shasum -a 256 "${ARM64_ZIP}" "${X64_ZIP}" > SHA256SUMS.txt
)

cat > "${OUT_DIR}/macos-node-plugins-market-fragment.json" <<EOF
{
  "plugins": [
    {
      "id": "nodejs-macos-arm64",
      "name": "Node.js 运行时（macOS ARM64）",
      "version": "${NODE_VERSION}",
      "author": "Node.js contributors",
      "desc": "Node.js ${NODE_VERSION} macOS ARM64 独立运行时，不依赖系统 Node。",
      "type": "import",
      "size": ${ARM64_SIZE},
      "url": "packages/${ARM64_ZIP}",
      "tags": ["运行时", "引擎"],
      "platforms": ["macos-arm64"],
      "category": "env",
      "md5": "${ARM64_MD5}"
    },
    {
      "id": "nodejs-macos-x64",
      "name": "Node.js 运行时（macOS Intel）",
      "version": "${NODE_VERSION}",
      "author": "Node.js contributors",
      "desc": "Node.js ${NODE_VERSION} macOS Intel 独立运行时，不依赖系统 Node。",
      "type": "import",
      "size": ${X64_SIZE},
      "url": "packages/${X64_ZIP}",
      "tags": ["运行时", "引擎"],
      "platforms": ["macos-x64"],
      "category": "env",
      "md5": "${X64_MD5}"
    }
  ]
}
EOF

echo "Created macOS Node.js plugin packages and market fragment"
