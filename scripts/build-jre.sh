#!/bin/sh
# build-jre.sh - Build a minimal, stripped custom JRE using jlink.
#
# Strict POSIX sh (compatible with both Debian dash and Alpine BusyBox ash).
# Supports Java 17 (--compress=2), Java 21 (--compress=zip-6), and
# Java 25 LTS (including JEP 493 runtime-image linking without jmods/).
#
# Usage:
#   build-jre.sh [--java-version VER] [--modules MODULES] [--output DIR]
#
# Environment variables (overridden by CLI flags if provided):
#   JAVA_VERSION   Java major version (default: 25)
#   JLINK_MODULES  Comma-separated module list or ALL-MODULE-PATH (default: ALL-MODULE-PATH)
#   OUTPUT_DIR     Target JRE directory (default: /opt/java/jre)

set -eu

JAVA_VERSION="${JAVA_VERSION:-25}"
JLINK_MODULES="${JLINK_MODULES:-ALL-MODULE-PATH}"
OUTPUT_DIR="${OUTPUT_DIR:-/opt/java/jre}"

usage() {
  cat <<'EOF'
Usage: build-jre.sh [OPTIONS]

Options:
  --java-version VER   Java major version (default: $JAVA_VERSION or 25)
  --modules MODULES    Comma-separated modules or ALL-MODULE-PATH (default: $JLINK_MODULES or ALL-MODULE-PATH)
  --output DIR         Target JRE output directory (default: $OUTPUT_DIR or /opt/java/jre)
  -h, --help           Show this help message
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --java-version)
      if [ "$#" -lt 2 ]; then
        echo "ERROR: --java-version requires a value" >&2
        exit 1
      fi
      JAVA_VERSION="$2"
      shift 2
      ;;
    --java-version=*)
      JAVA_VERSION="${1#*=}"
      shift
      ;;
    --modules)
      if [ "$#" -lt 2 ]; then
        echo "ERROR: --modules requires a value" >&2
        exit 1
      fi
      JLINK_MODULES="$2"
      shift 2
      ;;
    --modules=*)
      JLINK_MODULES="${1#*=}"
      shift
      ;;
    --output)
      if [ "$#" -lt 2 ]; then
        echo "ERROR: --output requires a value" >&2
        exit 1
      fi
      OUTPUT_DIR="$2"
      shift 2
      ;;
    --output=*)
      OUTPUT_DIR="${1#*=}"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: Unknown argument: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [ -n "${JAVA_HOME:-}" ] && [ -d "${JAVA_HOME}/bin" ]; then
  case ":${PATH}:" in
    *":${JAVA_HOME}/bin:"*) ;;
    *) PATH="${JAVA_HOME}/bin:${PATH}"; export PATH ;;
  esac
fi

# Java 21+ (including Java 25 LTS) supports --compress=zip-6 (no deprecation warning);
# Java 17 uses --compress=2.
if [ "${JAVA_VERSION}" -ge 21 ] 2>/dev/null; then
  COMPRESS_FLAG="--compress=zip-6"
else
  COMPRESS_FLAG="--compress=2"
fi

MODULES="${JLINK_MODULES}"
if [ "${MODULES}" = "ALL-MODULE-PATH" ]; then
  # Build a full headless/runtime JRE: include all standard Java SE & runtime JDK modules,
  # excluding JDK-only build/dev tools (and jdk.jlink, which JEP 493 forbids linking without jmods).
  MODULES="$(java --list-modules \
    | sed 's/@.*//' \
    | grep -Ev '^(jdk\.jlink|jdk\.jpackage|jdk\.javadoc|jdk\.jshell|jdk\.compiler|jdk\.jdeps|jdk\.jartool|jdk\.editpad|jdk\.jconsole)$' \
    | tr '\n' ',' \
    | sed 's/,$//')"
fi

if [ -z "${MODULES}" ]; then
  echo "ERROR: Computed JRE module list is empty" >&2
  exit 1
fi

echo "==> Building JRE (Java ${JAVA_VERSION}, ${COMPRESS_FLAG}, output=${OUTPUT_DIR})"
mkdir -p "$(dirname "${OUTPUT_DIR}")"

if [ -n "${JAVA_HOME:-}" ] && [ -d "${JAVA_HOME}/jmods" ]; then
  jlink \
    --module-path "${JAVA_HOME}/jmods" \
    --add-modules "${MODULES}" \
    --strip-debug \
    --no-man-pages \
    --no-header-files \
    "${COMPRESS_FLAG}" \
    --output "${OUTPUT_DIR}"
else
  # JEP 493 runtime-image linking (e.g. Java 25 without jmods/)
  jlink \
    --add-modules "${MODULES}" \
    --strip-debug \
    --no-man-pages \
    --no-header-files \
    "${COMPRESS_FLAG}" \
    --output "${OUTPUT_DIR}"
fi

# Ensure release metadata exists for SBOM / runtime introspection
if [ ! -f "${OUTPUT_DIR}/release" ]; then
  if [ -n "${JAVA_HOME:-}" ] && [ -f "${JAVA_HOME}/release" ]; then
    cp -a "${JAVA_HOME}/release" "${OUTPUT_DIR}/release"
  elif [ -f /opt/java/openjdk/release ]; then
    cp -a /opt/java/openjdk/release "${OUTPUT_DIR}/release"
  fi
fi

"${OUTPUT_DIR}/bin/java" -version
