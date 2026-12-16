#!/bin/sh
# extract-apk-libs.sh - Assemble a minimal, auditable, non-root Alpine rootfs
# for `FROM scratch` distroless images.
#
# Strict POSIX sh (runs in Alpine BusyBox ash without bash).
#
# Features:
#   - Creates non-root user `nonroot` (UID/GID 65532), `/home/nonroot`, `/tmp` (1777)
#   - Copies Alpine release metadata (/etc/alpine-release, /etc/os-release, /usr/lib/os-release)
#   - Extracts CA certificates (/etc/ssl/cert.pem, /etc/ssl/certs/ca-certificates.crt) and tzdata
#   - Extracts musl dynamic linker & C/C++ shared libraries from APK packages via `apk info -L`
#   - Filters `/lib/apk/db/installed` to only shipped packages for SBOM & CVE scanners
#   - Enforces zero-shell / zero-package-manager invariants before exiting
#
# Usage:
#   extract-apk-libs.sh [--rootfs DIR] [--mode static|cc] [--profile minimal|extra|full] [--extra-pkg PKG]...

set -eu

ROOTFS="/rootfs"
MODE="static"
PROFILE="minimal"
EXTRA_PKGS=""

usage() {
  cat <<'EOF'
Usage: extract-apk-libs.sh [OPTIONS]

Options:
  --rootfs DIR                  Target rootfs directory (default: /rootfs)
  --mode static|cc              Rootfs profile:
                                  static: base files, nonroot user, ca-certificates-bundle, tzdata
                                  cc:     static + musl, libgcc, libstdc++, zlib
  --profile minimal|extra|full  Runtime library tier (default: minimal):
                                  minimal: base mode only
                                  extra:   adds freetype, fontconfig + prebuilt cache, DejaVu & Liberation fonts, libatomic
                                  full:    extra + OpenSSL (libssl3, libcrypto3) + musl-locales
  --extra-pkg PKG               Extract shared libraries and apk db stanza for an additional package (repeatable)
  -h, --help                    Show this help message
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --rootfs)
      if [ "$#" -lt 2 ]; then
        echo "ERROR: --rootfs requires a directory argument" >&2
        exit 1
      fi
      ROOTFS="$2"
      shift 2
      ;;
    --rootfs=*)
      ROOTFS="${1#*=}"
      shift
      ;;
    --mode)
      if [ "$#" -lt 2 ]; then
        echo "ERROR: --mode requires an argument ('static' or 'cc')" >&2
        exit 1
      fi
      MODE="$2"
      shift 2
      ;;
    --mode=*)
      MODE="${1#*=}"
      shift
      ;;
    --profile)
      if [ "$#" -lt 2 ]; then
        echo "ERROR: --profile requires an argument ('minimal', 'extra', or 'full')" >&2
        exit 1
      fi
      PROFILE="$2"
      shift 2
      ;;
    --profile=*)
      PROFILE="${1#*=}"
      shift
      ;;
    --extra-pkg)
      if [ "$#" -lt 2 ]; then
        echo "ERROR: --extra-pkg requires a package name" >&2
        exit 1
      fi
      if [ -z "${EXTRA_PKGS}" ]; then
        EXTRA_PKGS="$2"
      else
        EXTRA_PKGS="${EXTRA_PKGS} $2"
      fi
      shift 2
      ;;
    --extra-pkg=*)
      val="${1#*=}"
      if [ -z "${EXTRA_PKGS}" ]; then
        EXTRA_PKGS="${val}"
      else
        EXTRA_PKGS="${EXTRA_PKGS} ${val}"
      fi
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

if [ "${MODE}" != "static" ] && [ "${MODE}" != "cc" ]; then
  echo "ERROR: --mode must be 'static' or 'cc' (got '${MODE}')" >&2
  exit 1
fi

if [ "${PROFILE}" != "minimal" ] && [ "${PROFILE}" != "extra" ] && [ "${PROFILE}" != "full" ]; then
  echo "ERROR: --profile must be 'minimal', 'extra', or 'full' (got '${PROFILE}')" >&2
  exit 1
fi

copy_to_rootfs() {
  src="$1"
  [ -e "${src}" ] || [ -L "${src}" ] || return 0
  if [ -d "${src}" ] && [ ! -L "${src}" ]; then
    return 0
  fi

  cur="${src}"
  hops=0
  while [ "${hops}" -lt 16 ]; do
    dest="${ROOTFS}${cur}"
    if [ ! -e "${dest}" ] && [ ! -L "${dest}" ]; then
      mkdir -p "$(dirname "${dest}")"
      cp -a "${cur}" "${dest}"
    fi

    [ -L "${cur}" ] || break

    link_target="$(readlink "${cur}" 2>/dev/null || true)"
    [ -n "${link_target}" ] || break
    case "${link_target}" in
      /*) next="${link_target}" ;;
      *)  next="$(dirname "${cur}")/${link_target}" ;;
    esac

    if [ -L "${next}" ]; then
      next_dir="$(dirname "${next}")"
      next_base="$(basename "${next}")"
      if [ -d "${next_dir}" ]; then
        cur="$(cd "${next_dir}" && pwd)/${next_base}"
      else
        cur="${next}"
      fi
    elif [ -e "${next}" ]; then
      cur="$(readlink -f "${cur}" 2>/dev/null || true)"
      [ -n "${cur}" ] || break
    else
      break
    fi

    hops=$((hops + 1))
  done

  # Always ensure the final resolved target file is present in ROOTFS
  if [ -L "${src}" ]; then
    resolved="$(readlink -f "${src}" 2>/dev/null || true)"
    if [ -n "${resolved}" ] && [ -e "${resolved}" ] && [ ! -d "${resolved}" ]; then
      resolved_dest="${ROOTFS}${resolved}"
      if [ ! -e "${resolved_dest}" ] && [ ! -L "${resolved_dest}" ]; then
        mkdir -p "$(dirname "${resolved_dest}")"
        cp -a "${resolved}" "${resolved_dest}"
      fi
    fi
  fi
}

init_base_rootfs() {
  mkdir -p \
    "${ROOTFS}/etc" \
    "${ROOTFS}/tmp" \
    "${ROOTFS}/home/nonroot" \
    "${ROOTFS}/lib" \
    "${ROOTFS}/usr/lib" \
    "${ROOTFS}/lib/apk/db"

  # Sticky bit on /tmp for non-root temporary file creation
  chmod 1777 "${ROOTFS}/tmp"

  # Home directory owned by nonroot (65532:65532)
  chown 65532:65532 "${ROOTFS}/home/nonroot"
  chmod 0755 "${ROOTFS}/home/nonroot"

  # Minimal /etc/passwd and /etc/group with nonroot (65532:65532)
  # Note: Do NOT create glibc-only /etc/nsswitch.conf on Alpine (musl).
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

  # OS identification & security metadata for CVE/SBOM scanners (Alpine Linux)
  copy_to_rootfs /etc/alpine-release
  copy_to_rootfs /etc/os-release
  copy_to_rootfs /usr/lib/os-release
  if [ -e /etc/secfixes.d/alpine ] || [ -L /etc/secfixes.d/alpine ]; then
    copy_to_rootfs /etc/secfixes.d/alpine
  fi
}

extract_ca_certificates() {
  mkdir -p "${ROOTFS}/etc/ssl/certs"

  if [ -e /etc/ssl/cert.pem ] || [ -L /etc/ssl/cert.pem ]; then
    copy_to_rootfs /etc/ssl/cert.pem
  fi
  if [ -e /etc/ssl/certs/ca-certificates.crt ] || [ -L /etc/ssl/certs/ca-certificates.crt ]; then
    copy_to_rootfs /etc/ssl/certs/ca-certificates.crt
  fi

  # Ensure SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt always resolves to a concrete file
  if [ ! -e "${ROOTFS}/etc/ssl/certs/ca-certificates.crt" ] && [ -e /etc/ssl/cert.pem ]; then
    cp -L /etc/ssl/cert.pem "${ROOTFS}/etc/ssl/certs/ca-certificates.crt"
  fi

  if [ ! -e "${ROOTFS}/etc/ssl/certs/ca-certificates.crt" ]; then
    echo "ERROR: Failed to extract CA certificates to ${ROOTFS}/etc/ssl/certs/ca-certificates.crt" >&2
    exit 1
  fi
}

extract_tzdata() {
  mkdir -p "${ROOTFS}/usr/share"
  cp -a /usr/share/zoneinfo "${ROOTFS}/usr/share/"
  if [ -e /etc/localtime ] || [ -L /etc/localtime ]; then
    copy_to_rootfs /etc/localtime
  else
    ln -sf /usr/share/zoneinfo/UTC "${ROOTFS}/etc/localtime"
  fi
}

extract_lib_pkg() {
  pkg="$1"
  if ! apk info -e "${pkg}" >/dev/null 2>&1; then
    echo "ERROR: Package '${pkg}' is not installed" >&2
    exit 1
  fi

  echo "  -> Extracting shared libraries from package: ${pkg}"
  pkg_files="$(apk info -L "${pkg}" | tail -n +2)"

  printf '%s\n' "${pkg_files}" | while IFS= read -r relpath; do
    [ -n "${relpath}" ] || continue
    relpath="${relpath#/}"
    if [ -d "/${relpath}" ] && [ ! -L "/${relpath}" ]; then
      continue
    fi

    case "${relpath}" in
      lib/ld-musl-*.so*|lib/libc.musl-*.so*|\
      lib/*.so|lib/*.so.*|\
      usr/lib/*.so|usr/lib/*.so.*)
        copy_to_rootfs "/${relpath}"
        ;;
    esac
  done
}

write_apk_db() {
  mkdir -p "${ROOTFS}/lib/apk/db"

  if [ ! -f /lib/apk/db/installed ]; then
    echo "ERROR: Host /lib/apk/db/installed not found" >&2
    exit 1
  fi

  awk -v pkgs=" ${SHIPPED_PKGS} " '
    BEGIN { RS = ""; ORS = "\n\n" }
    {
      n = split($0, lines, "\n")
      for (i = 1; i <= n; i++) {
        if (substr(lines[i], 1, 2) == "P:") {
          pkg = substr(lines[i], 3)
          if (index(pkgs, " " pkg " ") > 0) {
            print $0
          }
          break
        }
      }
    }
  ' /lib/apk/db/installed > "${ROOTFS}/lib/apk/db/installed"

  if [ ! -s "${ROOTFS}/lib/apk/db/installed" ]; then
    echo "ERROR: Filtered ${ROOTFS}/lib/apk/db/installed is empty" >&2
    exit 1
  fi

  for pkg in ${SHIPPED_PKGS}; do
    if ! grep -Fxq "P:${pkg}" "${ROOTFS}/lib/apk/db/installed"; then
      echo "ERROR: Expected package stanza 'P:${pkg}' missing from ${ROOTFS}/lib/apk/db/installed" >&2
      exit 1
    fi
  done
}

verify_distroless_invariants() {
  for bin in \
    /bin/sh \
    /bin/ash \
    /bin/busybox \
    /bin/bash \
    /usr/bin/sh \
    /usr/bin/bash \
    /sbin/apk \
    /usr/bin/apk \
    /usr/bin/curl \
    /usr/bin/wget
  do
    target="${ROOTFS}${bin}"
    if [ -e "${target}" ] || [ -L "${target}" ]; then
      echo "ERROR: Forbidden binary found in distroless rootfs: ${target}" >&2
      exit 1
    fi
  done
}

extract_extra_profile() {
  echo "  -> Extracting extra profile (fonts, freetype, fontconfig, libatomic)"
  for pkg in freetype libpng libbz2 brotli-libs fontconfig libexpat libatomic; do
    extract_lib_pkg "${pkg}"
    SHIPPED_PKGS="${SHIPPED_PKGS} ${pkg}"
  done

  if command -v fc-cache >/dev/null 2>&1; then
    fc-cache -f
  fi

  for dir in /etc/fonts /usr/share/fontconfig /usr/share/fonts /var/cache/fontconfig; do
    if [ -d "${dir}" ]; then
      mkdir -p "${ROOTFS}$(dirname "${dir}")"
      cp -a "${dir}" "${ROOTFS}${dir}"
    fi
  done

  if [ -d "${ROOTFS}/var/cache/fontconfig" ]; then
    chown -R 0:0 "${ROOTFS}/var/cache/fontconfig"
    find "${ROOTFS}/var/cache/fontconfig" -type d -exec chmod 0755 {} +
    find "${ROOTFS}/var/cache/fontconfig" -type f -exec chmod 0644 {} +
  fi

  for pkg in font-dejavu font-liberation; do
    if apk info -e "${pkg}" >/dev/null 2>&1; then
      SHIPPED_PKGS="${SHIPPED_PKGS} ${pkg}"
    fi
  done
}

extract_full_profile() {
  echo "  -> Extracting full profile (OpenSSL shared libraries and musl locales)"
  for pkg in libssl3 libcrypto3; do
    extract_lib_pkg "${pkg}"
    SHIPPED_PKGS="${SHIPPED_PKGS} ${pkg}"
  done

  if apk info -e libintl >/dev/null 2>&1; then
    extract_lib_pkg libintl
    SHIPPED_PKGS="${SHIPPED_PKGS} libintl"
  fi

  for dir in /usr/share/i18n/locales/musl /usr/share/locale; do
    if [ -d "${dir}" ]; then
      mkdir -p "${ROOTFS}$(dirname "${dir}")"
      cp -a "${dir}" "${ROOTFS}${dir}"
    fi
  done

  for pkg in musl-locales musl-locales-lang; do
    if apk info -e "${pkg}" >/dev/null 2>&1; then
      SHIPPED_PKGS="${SHIPPED_PKGS} ${pkg}"
    fi
  done
}

# --- Main ---
echo "==> Building '${MODE}' (profile: ${PROFILE}) Alpine distroless rootfs at '${ROOTFS}'"

init_base_rootfs
extract_ca_certificates
extract_tzdata

SHIPPED_PKGS="alpine-release ca-certificates-bundle tzdata"

if [ "${MODE}" = "cc" ]; then
  for pkg in musl libgcc libstdc++ zlib; do
    extract_lib_pkg "${pkg}"
    SHIPPED_PKGS="${SHIPPED_PKGS} ${pkg}"
  done
fi

if [ "${PROFILE}" = "extra" ] || [ "${PROFILE}" = "full" ]; then
  extract_extra_profile
fi

if [ "${PROFILE}" = "full" ]; then
  extract_full_profile
fi

if [ -n "${EXTRA_PKGS}" ]; then
  for pkg in ${EXTRA_PKGS}; do
    extract_lib_pkg "${pkg}"
    SHIPPED_PKGS="${SHIPPED_PKGS} ${pkg}"
  done
fi

write_apk_db
verify_distroless_invariants
echo "==> Successfully assembled '${MODE}' (profile: ${PROFILE}) Alpine distroless rootfs at '${ROOTFS}'"
