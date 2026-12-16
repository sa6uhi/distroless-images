#!/usr/bin/env bash
set -euo pipefail

usage() {
  echo "Usage: $0 <image-ref> [expected-java-major] [java-profile]" >&2
  echo "  image-ref           Docker image reference to test (e.g., local/distroless/java:25 or local/distroless/java:25-extra)" >&2
  echo "  expected-java-major Optional Java major version (e.g., 17, 21, or 25) to run Java runtime checks" >&2
  echo "  java-profile        Optional Java profile: minimal (default), extra, or full" >&2
  exit 2
}

if [[ $# -lt 1 || $# -gt 3 ]]; then
  usage
fi

IMAGE_REF="$1"
EXPECTED_JAVA="${2:-}"
JAVA_PROFILE="${3:-minimal}"

if [[ "${JAVA_PROFILE}" != "minimal" && "${JAVA_PROFILE}" != "extra" && "${JAVA_PROFILE}" != "full" ]]; then
  echo "ERROR: java-profile must be 'minimal', 'extra', or 'full' (got '${JAVA_PROFILE}')" >&2
  exit 2
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP_DIR=""
EXPORT_CID=""

cleanup() {
  if [[ -n "${EXPORT_CID}" ]]; then
    docker rm -f "${EXPORT_CID}" >/dev/null 2>&1 || true
  fi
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
  echo "Expected Java major: ${EXPECTED_JAVA} (profile: ${JAVA_PROFILE})"
fi
echo "============================================================"

# ---------------------------------------------------------------------------
# 1. Image Configuration & OCI Labels
# ---------------------------------------------------------------------------
echo ""
echo "[1/5] Inspecting image configuration and OCI labels..."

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

REQUIRED_LABELS=(
  "org.opencontainers.image.title"
  "org.opencontainers.image.licenses"
  "org.opencontainers.image.source"
)

for label in "${REQUIRED_LABELS[@]}"; do
  label_tmpl="{{if .Config.Labels}}{{with index .Config.Labels \"${label}\"}}{{.}}{{end}}{{end}}"
  label_val="$(docker image inspect --format "${label_tmpl}" "${IMAGE_REF}")"
  if [[ -z "${label_val}" || "${label_val}" == "<no value>" ]]; then
    fail "Missing or empty required OCI label '${label}' on '${IMAGE_REF}'"
  fi
  pass "OCI label ${label}=${label_val}"
done

# ---------------------------------------------------------------------------
# 2. Filesystem Hardening & Scanner Metadata
# ---------------------------------------------------------------------------
echo ""
echo "[2/5] Checking filesystem hardening and scanner metadata..."

TMP_DIR="$(mktemp -d)"
chmod 0755 "${TMP_DIR}"

ROOTFS_TAR="${TMP_DIR}/rootfs.tar"
TAR_LIST="${TMP_DIR}/rootfs-list.txt"
TAR_PATHS="${TMP_DIR}/rootfs-paths.txt"

EXPORT_CID="$(docker create --entrypoint /bin/true "${IMAGE_REF}")"
docker export "${EXPORT_CID}" > "${ROOTFS_TAR}"
docker rm -f "${EXPORT_CID}" >/dev/null 2>&1 || true
EXPORT_CID=""

tar -tvf "${ROOTFS_TAR}" > "${TAR_LIST}"
tar -tf "${ROOTFS_TAR}" | sed 's|^\./||' > "${TAR_PATHS}"

suid_sgid_hits="$(awk '$1 ~ /^.[rwx-]{2}[sS]/ || $1 ~ /^.[rwx-]{5}[sS]/ { print }' "${TAR_LIST}")"
if [[ -n "${suid_sgid_hits}" ]]; then
  echo "${suid_sgid_hits}" >&2
  fail "Found SUID/SGID files inside '${IMAGE_REF}'"
fi
pass "Zero SUID/SGID files"

world_writable_hits="$(awk '
  $1 !~ /^l/ && $1 ~ /^.{8}w/ {
    path = $0
    sub(/^([^[:space:]]+[[:space:]]+){5}/, "", path)
    sub(/^\.\//, "", path)
    sub(/\/+$/, "", path)
    if (path != "tmp") {
      print
    }
  }
' "${TAR_LIST}")"
if [[ -n "${world_writable_hits}" ]]; then
  echo "${world_writable_hits}" >&2
  fail "Found world-writable entries outside /tmp inside '${IMAGE_REF}'"
fi
pass "Zero world-writable entries outside /tmp"

is_debian=false
is_alpine=false

if grep -Eq '^var/lib/dpkg/status\.d(/|$)' "${TAR_PATHS}"; then
  is_debian=true
fi
if grep -Fxq 'etc/alpine-release' "${TAR_PATHS}" && grep -Fxq 'lib/apk/db/installed' "${TAR_PATHS}"; then
  is_alpine=true
fi

if [[ "${is_debian}" == "false" && "${is_alpine}" == "false" ]]; then
  fail "No Debian (/var/lib/dpkg/status.d/) or Alpine (/etc/alpine-release + /lib/apk/db/installed) metadata found"
fi

if [[ "${is_debian}" == "true" ]]; then
  for dpkg_file in \
    "var/lib/dpkg/status.d/base-files" \
    "var/lib/dpkg/status.d/ca-certificates" \
    "var/lib/dpkg/status.d/tzdata"
  do
    if ! grep -Fxq "${dpkg_file}" "${TAR_PATHS}"; then
      fail "Missing Debian scanner metadata file: /${dpkg_file}"
    fi
  done
  pass "Debian scanner metadata verified (/var/lib/dpkg/status.d)"
fi

if [[ "${is_alpine}" == "true" ]]; then
  apk_db_member="$(tar -tf "${ROOTFS_TAR}" | grep -E '^(\./)?lib/apk/db/installed$' | head -n 1 || true)"
  if [[ -z "${apk_db_member}" ]]; then
    fail "Missing /lib/apk/db/installed member in Alpine tarball"
  fi

  APK_DB="${TMP_DIR}/apk-installed"
  tar -xOf "${ROOTFS_TAR}" "${apk_db_member}" > "${APK_DB}"

  for apk_pkg in "alpine-release" "ca-certificates-bundle" "tzdata"; do
    if ! grep -Eq "^P:${apk_pkg}\$" "${APK_DB}"; then
      fail "Missing required Alpine package stanza 'P:${apk_pkg}' in /lib/apk/db/installed"
    fi
  done

  for forbidden_apk_pkg in "busybox" "apk-tools"; do
    if grep -Eq "^P:${forbidden_apk_pkg}\$" "${APK_DB}"; then
      fail "Forbidden Alpine package stanza 'P:${forbidden_apk_pkg}' found in /lib/apk/db/installed"
    fi
  done
  pass "Alpine scanner metadata verified (/lib/apk/db/installed)"
fi

if [[ -n "${EXPECTED_JAVA}" ]]; then
  if [[ "${JAVA_PROFILE}" == "extra" || "${JAVA_PROFILE}" == "full" ]]; then
    for lib_re in '^(usr/)?lib/.*libfreetype\.so' '^(usr/)?lib/.*libfontconfig\.so' '^(usr/)?lib/.*libatomic\.so'; do
      if ! grep -Eq "${lib_re}" "${TAR_PATHS}"; then
        fail "Missing expected '${JAVA_PROFILE}' profile library matching /${lib_re}/"
      fi
    done
    if ! grep -Fxq 'etc/fonts/fonts.conf' "${TAR_PATHS}"; then
      fail "Missing /etc/fonts/fonts.conf in '${JAVA_PROFILE}' profile image"
    fi
    if ! grep -Eq '^usr/share/fonts/' "${TAR_PATHS}"; then
      fail "Missing /usr/share/fonts/ in '${JAVA_PROFILE}' profile image"
    fi
    if grep -Eq '^(usr/)?bin/fc-cache$' "${TAR_PATHS}"; then
      fail "Unexpected fc-cache binary found in '${JAVA_PROFILE}' profile image"
    fi
    pass "Profile '${JAVA_PROFILE}' font stack and libatomic verified (no fc-cache binary)"
  fi

  if [[ "${JAVA_PROFILE}" == "full" ]]; then
    for ssl_re in '^(usr/)?lib/.*libssl\.so' '^(usr/)?lib/.*libcrypto\.so'; do
      if ! grep -Eq "${ssl_re}" "${TAR_PATHS}"; then
        fail "Missing expected 'full' profile OpenSSL library matching /${ssl_re}/"
      fi
    done
    pass "Profile 'full' OpenSSL shared libraries verified (libssl + libcrypto)"
  fi

  if [[ "${JAVA_PROFILE}" == "minimal" ]]; then
    if grep -Eq '^(usr/)?lib/.*(libfontconfig\.so|libssl\.so)' "${TAR_PATHS}"; then
      fail "Unexpected extra/full OS library (libfontconfig or libssl) found in 'minimal' Java image"
    fi
    pass "Profile 'minimal' confirmed free of extra/full OS libraries (libfontconfig, libssl)"
  fi
fi

# ---------------------------------------------------------------------------
# 3. Absence of Shells, Package Managers, and Network Fetchers
# ---------------------------------------------------------------------------
echo ""
echo "[3/5] Verifying absence of shells, package managers, and network fetchers..."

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
# 4. Kubernetes restricted PSS Runtime Smoke Test (when expected-java-major is set)
# ---------------------------------------------------------------------------
echo ""
if [[ -n "${EXPECTED_JAVA}" ]]; then
  echo "[4/5] Running Java ${EXPECTED_JAVA} (${JAVA_PROFILE}) runtime smoke tests (Kubernetes restricted PSS)..."

  SMOKE_SRC="${SCRIPT_DIR}/java/SmokeTest.java"
  if [[ ! -f "${SMOKE_SRC}" ]]; then
    fail "Missing smoke test source: ${SMOKE_SRC}"
  fi

  TEST_CLASSES_DIR="${TMP_DIR}/java-classes"
  mkdir -p "${TEST_CLASSES_DIR}"
  # Ensure UID 65532 inside the distroless container can traverse and read compiled classes
  chmod 0755 "${TEST_CLASSES_DIR}"

  BUILDER_IMAGE="eclipse-temurin:${EXPECTED_JAVA}-jdk"
  echo "  Compiling SmokeTest.java using ${BUILDER_IMAGE}..."
  docker run --rm \
    -u "$(id -u):$(id -g)" \
    -v "${SCRIPT_DIR}/java:/src:ro" \
    -v "${TEST_CLASSES_DIR}:/out" \
    "${BUILDER_IMAGE}" \
    javac -d /out /src/SmokeTest.java

  chmod 0644 "${TEST_CLASSES_DIR}"/*.class

  echo "  Executing SmokeTest inside ${IMAGE_REF}..."
  docker run --rm \
    --read-only \
    --tmpfs /tmp:rw,noexec,nosuid,size=64m \
    --cap-drop=ALL \
    --security-opt=no-new-privileges:true \
    -v "${TEST_CLASSES_DIR}:/tests:ro" \
    "${IMAGE_REF}" \
    -cp /tests SmokeTest "${EXPECTED_JAVA}" "${JAVA_PROFILE}"
else
  echo "[4/5] Skipping Java runtime smoke tests (no expected-java-major provided)."
fi

# ---------------------------------------------------------------------------
# 5. Summary
# ---------------------------------------------------------------------------
echo ""
echo "[5/5] Summary"
echo "============================================================"
echo "PASS: All 5 smoke test stages succeeded for ${IMAGE_REF}"
echo "============================================================"
