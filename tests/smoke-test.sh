#!/usr/bin/env bash
set -euo pipefail

usage() {
  echo "Usage: $0 <image-ref> [expected-java-major]" >&2
  echo "  image-ref           Docker image reference to test (e.g., local/distroless/java:25 or local/distroless/java:25-alpine)" >&2
  echo "  expected-java-major Optional Java major version (e.g., 17, 21, or 25) to run Java runtime checks" >&2
  exit 2
}

if [[ $# -lt 1 || $# -gt 2 ]]; then
  usage
fi

IMAGE_REF="$1"
EXPECTED_JAVA="${2:-}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP_DIR=""

cleanup() {
  if [[ -n "${TMP_DIR}" && -d "${TMP_DIR}" ]]; then
    rm -rf "${TMP_DIR}"
  fi
}
trap cleanup EXIT

pass() {
  echo "  [PASS] $*"
}

fail() {
  echo "  [FAIL] $*" >&2
  exit 1
}

echo "============================================================"
echo "Smoke testing image: ${IMAGE_REF}"
if [[ -n "${EXPECTED_JAVA}" ]]; then
  echo "Expected Java major: ${EXPECTED_JAVA}"
fi
echo "============================================================"

# ---------------------------------------------------------------------------
# 1. Inspect image metadata (non-root user & image size)
# ---------------------------------------------------------------------------
echo ""
echo "[1/3] Inspecting image configuration..."

if ! docker image inspect "${IMAGE_REF}" >/dev/null 2>&1; then
  fail "Image '${IMAGE_REF}' not found locally. Build or pull it first."
fi

IMAGE_USER="$(docker image inspect --format '{{.Config.User}}' "${IMAGE_REF}")"
if [[ "${IMAGE_USER}" != "65532:65532" ]]; then
  fail "Expected Config.User to be '65532:65532', got '${IMAGE_USER}'"
fi
pass "Config.User is '${IMAGE_USER}' (non-root)"

IMAGE_SIZE_BYTES="$(docker image inspect --format '{{.Size}}' "${IMAGE_REF}")"
IMAGE_SIZE_MB="$(awk -v bytes="${IMAGE_SIZE_BYTES}" 'BEGIN {printf "%.2f", bytes / 1048576}')"
pass "Image size: ${IMAGE_SIZE_MB} MB (${IMAGE_SIZE_BYTES} bytes)"

# ---------------------------------------------------------------------------
# 2. Verify no shell, package manager, or download utilities exist
# ---------------------------------------------------------------------------
echo ""
echo "[2/3] Verifying absence of shells and package managers..."

FORBIDDEN_BINARIES=(
  "/bin/sh"
  "/bin/ash"
  "/bin/busybox"
  "/bin/bash"
  "/sbin/apk"
  "/usr/bin/apk"
  "/usr/bin/apt-get"
  "/usr/bin/dpkg"
  "/usr/bin/curl"
  "/usr/bin/wget"
)

for bin in "${FORBIDDEN_BINARIES[@]}"; do
  case "${bin}" in
    /bin/sh|/bin/ash|/bin/bash)
      probe_args=(-c "true")
      ;;
    /bin/busybox)
      probe_args=(--help)
      ;;
    *)
      probe_args=(--version)
      ;;
  esac

  if docker run --rm --entrypoint "${bin}" "${IMAGE_REF}" "${probe_args[@]}" >/dev/null 2>&1; then
    fail "Forbidden binary '${bin}' executed successfully inside '${IMAGE_REF}'"
  else
    pass "Absent / non-executable: ${bin}"
  fi
done

# ---------------------------------------------------------------------------
# 3. Java runtime smoke test (when expected-java-major is specified)
# ---------------------------------------------------------------------------
echo ""
if [[ -n "${EXPECTED_JAVA}" ]]; then
  echo "[3/3] Running Java ${EXPECTED_JAVA} runtime smoke tests..."

  SMOKE_SRC="${SCRIPT_DIR}/java/SmokeTest.java"
  if [[ ! -f "${SMOKE_SRC}" ]]; then
    fail "Missing smoke test source: ${SMOKE_SRC}"
  fi

  TMP_DIR="$(mktemp -d)"
  # Ensure UID 65532 inside the distroless container can traverse and read compiled classes
  chmod 0755 "${TMP_DIR}"

  BUILDER_IMAGE="eclipse-temurin:${EXPECTED_JAVA}-jdk"
  echo "  Compiling SmokeTest.java using ${BUILDER_IMAGE}..."
  docker run --rm \
    -u "$(id -u):$(id -g)" \
    -v "${SCRIPT_DIR}/java:/src:ro" \
    -v "${TMP_DIR}:/out" \
    "${BUILDER_IMAGE}" \
    javac -d /out /src/SmokeTest.java

  chmod 0644 "${TMP_DIR}"/*.class

  echo "  Executing SmokeTest inside ${IMAGE_REF}..."
  docker run --rm \
    -v "${TMP_DIR}:/tests:ro" \
    "${IMAGE_REF}" \
    -cp /tests SmokeTest "${EXPECTED_JAVA}"
else
  echo "[3/3] Skipping Java runtime smoke tests (no expected-java-major provided)."
fi

echo ""
echo "============================================================"
echo "PASS: All smoke tests succeeded for ${IMAGE_REF}"
echo "============================================================"
