#!/bin/sh
# Download a Paper server jar from the PaperMC API, checking the Java version
# it requires and the jar's checksum.
# Usage: download-paper.sh <minecraft version> <build|latest> <java version> <output dir>
set -eu

VERSION="${1:?usage: download-paper.sh <version> <build> <java version> <output dir>}"
BUILD="${2:?usage: download-paper.sh <version> <build> <java version> <output dir>}"
JAVA_VERSION="${3:?usage: download-paper.sh <version> <build> <java version> <output dir>}"
OUT_DIR="${4:?usage: download-paper.sh <version> <build> <java version> <output dir>}"
API="https://fill.papermc.io/v3/projects/paper"

echo "==> Downloading Paper"
echo "    Version    : ${VERSION}"
echo "    Build      : ${BUILD}"
echo "    Output dir : ${OUT_DIR}"

if ! version_json="$(curl -fsSL "${API}/versions/${VERSION}")"; then
    echo "    Error: Paper has no version ${VERSION}" >&2
    exit 1
fi

java_min="$(echo "${version_json}" | jq -r '.version.java.version.minimum')"
if [ "${JAVA_VERSION}" -lt "${java_min}" ]; then
    echo "    Error: Paper ${VERSION} requires Java ${java_min}+, image uses Java ${JAVA_VERSION}" >&2
    exit 1
fi

if ! build_json="$(curl -fsSL "${API}/versions/${VERSION}/builds/${BUILD}")"; then
    echo "    Error: Paper ${VERSION} has no build ${BUILD}" >&2
    exit 1
fi

channel="$(echo "${build_json}" | jq -r '.channel')"
name="$(echo "${build_json}" | jq -r '.downloads."server:default".name')"
url="$(echo "${build_json}" | jq -r '.downloads."server:default".url')"
sha256="$(echo "${build_json}" | jq -r '.downloads."server:default".checksums.sha256')"

echo "    Jar        : ${name} (${channel})"
if [ "${channel}" != "STABLE" ]; then
    echo "    Warning: build ${BUILD} is not a stable build" >&2
fi

mkdir -p "${OUT_DIR}"
curl -fsSL -o "${OUT_DIR}/${name}" "${url}"
echo "${sha256}  ${OUT_DIR}/${name}" | sha256sum -c -
