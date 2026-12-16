#!/usr/bin/env bash
# extract-deb-libs.sh - Assemble a minimal, auditable, non-root Debian rootfs
# for `FROM scratch` distroless images.
#
# Features:
#   - Creates non-root user `nonroot` (UID/GID 65532), `/home/nonroot`, `/tmp` (1777)
#   - Handles Debian Trixie UsrMerge (`/lib -> usr/lib`, `/lib64 -> usr/lib64`)
#   - Dynamically resolves multiarch library paths via `dpkg-architecture -qDEB_HOST_MULTIARCH`
#   - Copies per-package `/var/lib/dpkg/status` stanzas into `/var/lib/dpkg/status.d/<pkg>`
#     so SBOM & CVE scanners (Trivy, Grype, Syft) have full visibility without shipping `dpkg`
#   - Enforces zero-shell / zero-package-manager invariants before exiting
#
# Usage:
#   extract-deb-libs.sh [--rootfs DIR] [--mode static|cc] [--profile minimal|extra|full] [--extra-pkg PKG]...

set -euo pipefail

ROOTFS="/rootfs"
MODE="static"
PROFILE="minimal"
EXTRA_PKGS=()

usage() {
  cat <<'EOF'
Usage: extract-deb-libs.sh [OPTIONS]

Options:
  --rootfs DIR                  Target rootfs directory (default: /rootfs)
  --mode static|cc              Rootfs profile:
                                  static: base files, nonroot user, ca-certificates, tzdata
                                  cc:     static + libc6, libgcc-s1, libstdc++6, zlib1g, dynamic linker
  --profile minimal|extra|full  Runtime library tier (default: minimal):
                                  minimal: base mode only
                                  extra:   adds libfreetype, fontconfig + prebuilt cache, DejaVu & Liberation fonts, libatomic
                                  full:    extra + OpenSSL (libssl3t64)
  --extra-pkg PKG               Extract shared libraries and dpkg status for an additional package (repeatable)
  -h, --help                    Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --rootfs)
      ROOTFS="$2"
      shift 2
      ;;
    --mode)
      MODE="$2"
      shift 2
      ;;
    --profile)
      PROFILE="$2"
      shift 2
      ;;
    --extra-pkg)
      EXTRA_PKGS+=("$2")
      shift 2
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

if [[ "${MODE}" != "static" && "${MODE}" != "cc" ]]; then
  echo "ERROR: --mode must be 'static' or 'cc' (got '${MODE}')" >&2
  exit 1
fi

if [[ "${PROFILE}" != "minimal" && "${PROFILE}" != "extra" && "${PROFILE}" != "full" ]]; then
  echo "ERROR: --profile must be 'minimal', 'extra', or 'full' (got '${PROFILE}')" >&2
  exit 1
fi

detect_multiarch() {
  if command -v dpkg-architecture >/dev/null 2>&1; then
    dpkg-architecture -qDEB_HOST_MULTIARCH
    return 0
  fi

  local arch
  arch="$(dpkg --print-architecture)"
  case "${arch}" in
    amd64)   echo "x86_64-linux-gnu" ;;
    arm64)   echo "aarch64-linux-gnu" ;;
    armhf)   echo "arm-linux-gnueabihf" ;;
    armel)   echo "arm-linux-gnueabi" ;;
    i386)    echo "i386-linux-gnu" ;;
    ppc64el) echo "powerpc64le-linux-gnu" ;;
    s390x)   echo "s390x-linux-gnu" ;;
    riscv64) echo "riscv64-linux-gnu" ;;
    *)
      echo "ERROR: Unsupported Debian architecture '${arch}' and dpkg-architecture is not installed" >&2
      exit 1
      ;;
  esac
}

MULTIARCH="$(detect_multiarch)"
echo "==> Building '${MODE}' distroless rootfs at '${ROOTFS}' (multiarch: ${MULTIARCH})"

# Normalize UsrMerge paths so /lib/* -> /usr/lib/* and /lib64/* -> /usr/lib64/*
# while preserving symlinks and dereferencing missing targets.
normalize_path() {
  local p="$1"
  case "${p}" in
    /lib/*)   echo "/usr${p}" ;;
    /lib64/*) echo "/usr${p}" ;;
    *)        echo "${p}" ;;
  esac
}

copy_file_to_rootfs() {
  local src="$1"
  [[ -e "${src}" || -L "${src}" ]] || return 0

  local dest
  dest="$(normalize_path "${src}")"
  mkdir -p "$(dirname "${ROOTFS}${dest}")"
  cp -a "${src}" "${ROOTFS}${dest}"

  # If src is a symlink, ensure its resolved target file is also present in ROOTFS
  if [[ -L "${src}" ]]; then
    local resolved
    resolved="$(readlink -f "${src}" || true)"
    if [[ -n "${resolved}" && -f "${resolved}" ]]; then
      local resolved_dest
      resolved_dest="$(normalize_path "${resolved}")"
      if [[ ! -e "${ROOTFS}${resolved_dest}" ]]; then
        mkdir -p "$(dirname "${ROOTFS}${resolved_dest}")"
        cp -a "${resolved}" "${ROOTFS}${resolved_dest}"
      fi
    fi
  fi
}

# Export a package's /var/lib/dpkg/status stanza into /var/lib/dpkg/status.d/<pkg>
# so Trivy, Grype, and Syft can accurately build SBOMs and scan for CVEs.
record_dpkg_status() {
  local pkg="$1"
  mkdir -p "${ROOTFS}/var/lib/dpkg/status.d"
  dpkg-query -s "${pkg}" > "${ROOTFS}/var/lib/dpkg/status.d/${pkg}"
  # Ensure stanza ends with a blank line per dpkg status.d conventions
  printf '\n' >> "${ROOTFS}/var/lib/dpkg/status.d/${pkg}"

  # Include Debian copyright notice when available for license auditability
  if [[ -f "/usr/share/doc/${pkg}/copyright" ]]; then
    mkdir -p "${ROOTFS}/usr/share/doc/${pkg}"
    cp -a "/usr/share/doc/${pkg}/copyright" "${ROOTFS}/usr/share/doc/${pkg}/copyright"
  fi
}

init_base_rootfs() {
  mkdir -p \
    "${ROOTFS}/etc" \
    "${ROOTFS}/tmp" \
    "${ROOTFS}/home/nonroot" \
    "${ROOTFS}/usr/lib" \
    "${ROOTFS}/var/lib/dpkg/status.d"

  # Sticky bit on /tmp for non-root temporary file creation
  chmod 1777 "${ROOTFS}/tmp"

  # Home directory owned by nonroot (65532:65532)
  chown 65532:65532 "${ROOTFS}/home/nonroot"
  chmod 0755 "${ROOTFS}/home/nonroot"

  # Mirror Debian Trixie UsrMerge top-level symlinks
  ln -sfn usr/lib "${ROOTFS}/lib"
  if [[ -e /usr/lib64 || -L /lib64 || -d /lib64 ]]; then
    mkdir -p "${ROOTFS}/usr/lib64"
    ln -sfn usr/lib64 "${ROOTFS}/lib64"
  fi

  # Minimal /etc/passwd and /etc/group with nonroot (65532:65532)
  cat > "${ROOTFS}/etc/passwd" <<'EOF'
root:x:0:0:root:/root:/sbin/nologin
nobody:x:65534:65534:nobody:/nonexistent:/sbin/nologin
nonroot:x:65532:65532:nonroot:/home/nonroot:/sbin/nologin
EOF
  chmod 0644 "${ROOTFS}/etc/passwd"

  cat > "${ROOTFS}/etc/group" <<'EOF'
root:x:0:
tty:x:5:
staff:x:50:
nobody:x:65534:
nonroot:x:65532:
EOF
  chmod 0644 "${ROOTFS}/etc/group"

  # Standard NSS resolution (files + DNS)
  cat > "${ROOTFS}/etc/nsswitch.conf" <<'EOF'
passwd:         files
group:          files
shadow:         files
hosts:          files dns
networks:       files
protocols:      db files
services:       db files
ethers:         db files
rpc:            db files
EOF
  chmod 0644 "${ROOTFS}/etc/nsswitch.conf"

  # OS identification for CVE/SBOM scanners (Debian Trixie)
  if [[ -f /usr/lib/os-release ]]; then
    copy_file_to_rootfs /usr/lib/os-release
  fi
  if [[ -e /etc/os-release || -L /etc/os-release ]]; then
    cp -a /etc/os-release "${ROOTFS}/etc/os-release"
  fi

  record_dpkg_status "base-files"
}

extract_ca_certificates() {
  mkdir -p "${ROOTFS}/etc/ssl" "${ROOTFS}/usr/share"
  cp -a /etc/ssl/certs "${ROOTFS}/etc/ssl/"
  if [[ -d /usr/share/ca-certificates ]]; then
    cp -a /usr/share/ca-certificates "${ROOTFS}/usr/share/"
  fi
  record_dpkg_status "ca-certificates"
}

extract_tzdata() {
  mkdir -p "${ROOTFS}/usr/share"
  cp -a /usr/share/zoneinfo "${ROOTFS}/usr/share/"
  if [[ -e /etc/localtime || -L /etc/localtime ]]; then
    cp -a /etc/localtime "${ROOTFS}/etc/localtime"
  else
    ln -sfn /usr/share/zoneinfo/UTC "${ROOTFS}/etc/localtime"
  fi
  if [[ -f /etc/timezone ]]; then
    cp -a /etc/timezone "${ROOTFS}/etc/timezone"
  fi
  record_dpkg_status "tzdata"
}

extract_lib_pkg() {
  local pkg="$1"
  echo "  -> Extracting shared libraries from package: ${pkg}"

  while IFS= read -r path; do
    # Skip directories (unless symlink)
    if [[ -d "${path}" && ! -L "${path}" ]]; then
      continue
    fi

    case "${path}" in
      /lib/"${MULTIARCH}"/*.so|/lib/"${MULTIARCH}"/*.so.*|\
      /usr/lib/"${MULTIARCH}"/*.so|/usr/lib/"${MULTIARCH}"/*.so.*|\
      /lib/ld-linux*.so*|/usr/lib/ld-linux*.so*|\
      /lib64/ld-linux*.so*|/usr/lib64/ld-linux*.so*|\
      /lib/ld-*.so*|/usr/lib/ld-*.so*|\
      /lib64/ld-*.so*|/usr/lib64/ld-*.so*)
        copy_file_to_rootfs "${path}"
        ;;
    esac
  done < <(dpkg -L "${pkg}")

  record_dpkg_status "${pkg}"
}

configure_ld_cache() {
  if [[ -f /etc/ld.so.conf ]]; then
    cp -a /etc/ld.so.conf "${ROOTFS}/etc/ld.so.conf"
  fi
  if [[ -d /etc/ld.so.conf.d ]]; then
    cp -a /etc/ld.so.conf.d "${ROOTFS}/etc/ld.so.conf.d"
  fi
  # Regenerate ld.so.cache scoped to ROOTFS when permitted; fall back to copying host cache
  if command -v ldconfig >/dev/null 2>&1; then
    ldconfig -r "${ROOTFS}" 2>/dev/null || cp -a /etc/ld.so.cache "${ROOTFS}/etc/ld.so.cache" 2>/dev/null || true
  fi
}

verify_distroless_invariants() {
  local forbidden=(
    "${ROOTFS}/bin/sh"
    "${ROOTFS}/bin/bash"
    "${ROOTFS}/usr/bin/sh"
    "${ROOTFS}/usr/bin/bash"
    "${ROOTFS}/usr/bin/apt"
    "${ROOTFS}/usr/bin/apt-get"
    "${ROOTFS}/usr/bin/dpkg"
    "${ROOTFS}/usr/bin/curl"
    "${ROOTFS}/usr/bin/wget"
  )
  for f in "${forbidden[@]}"; do
    if [[ -e "${f}" || -L "${f}" ]]; then
      echo "ERROR: Forbidden binary found in distroless rootfs: ${f}" >&2
      exit 1
    fi
  done
}

extract_extra_profile() {
  echo "  -> Extracting extra profile (fonts, freetype, fontconfig, libatomic)"
  local extra_lib_pkgs=(
    libfreetype6
    libpng16-16t64
    libbz2-1.0
    libbrotli1
    libfontconfig1
    libexpat1
    libatomic1
  )
  local pkg
  for pkg in "${extra_lib_pkgs[@]}"; do
    extract_lib_pkg "${pkg}"
  done

  if command -v fc-cache >/dev/null 2>&1; then
    fc-cache -f
  fi

  local dir
  for dir in /etc/fonts /usr/share/fontconfig /usr/share/fonts /var/cache/fontconfig; do
    if [[ -d "${dir}" ]]; then
      mkdir -p "${ROOTFS}$(dirname "${dir}")"
      cp -a "${dir}" "${ROOTFS}${dir}"
    fi
  done

  if [[ -d "${ROOTFS}/var/cache/fontconfig" ]]; then
    chown -R 0:0 "${ROOTFS}/var/cache/fontconfig"
    find "${ROOTFS}/var/cache/fontconfig" -type d -exec chmod 0755 {} +
    find "${ROOTFS}/var/cache/fontconfig" -type f -exec chmod 0644 {} +
  fi

  for pkg in fontconfig-config fonts-dejavu-core fonts-liberation; do
    record_dpkg_status "${pkg}"
  done
}

extract_full_profile() {
  echo "  -> Extracting full profile (OpenSSL shared libraries)"
  extract_lib_pkg libssl3t64
}

# --- Main ---
init_base_rootfs
extract_ca_certificates
extract_tzdata

need_ldconfig=false

if [[ "${MODE}" == "cc" ]]; then
  CC_PKGS=(libc6 libgcc-s1 libstdc++6 zlib1g)
  for pkg in "${CC_PKGS[@]}"; do
    extract_lib_pkg "${pkg}"
  done
  need_ldconfig=true
fi

if [[ "${PROFILE}" == "extra" || "${PROFILE}" == "full" ]]; then
  extract_extra_profile
  need_ldconfig=true
fi

if [[ "${PROFILE}" == "full" ]]; then
  extract_full_profile
  need_ldconfig=true
fi

for pkg in "${EXTRA_PKGS[@]}"; do
  extract_lib_pkg "${pkg}"
  need_ldconfig=true
done

if [[ "${need_ldconfig}" == "true" ]]; then
  configure_ld_cache
fi

verify_distroless_invariants
echo "==> Successfully assembled '${MODE}' (profile: ${PROFILE}) distroless rootfs at '${ROOTFS}'"
