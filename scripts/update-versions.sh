#!/usr/bin/env bash
# Resolves the latest upstream multi-arch manifest list digests for base and
# runtime images defined in versions.json and atomically updates versions.json.
#
# Usage:
#   ./scripts/update-versions.sh [--dry-run] [--file <path>]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
VERSIONS_FILE="${REPO_ROOT}/versions.json"
DRY_RUN=false

usage() {
  cat <<'EOF'
Usage: update-versions.sh [OPTIONS]

Resolve latest upstream manifest digests for all base and runtime images in
versions.json and atomically update the file.

Options:
  --dry-run       Show planned digest updates without modifying versions.json
  --file <path>   Path to versions.json (default: <repo-root>/versions.json)
  -h, --help      Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)
      DRY_RUN=true
      shift
      ;;
    --file)
      [[ $# -ge 2 ]] || { echo "Error: --file requires a path argument" >&2; exit 2; }
      VERSIONS_FILE="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if ! command -v jq >/dev/null 2>&1; then
  echo "Error: required dependency 'jq' is not installed." >&2
  exit 1
fi

if [[ ! -f "$VERSIONS_FILE" ]]; then
  echo "Error: versions file not found: $VERSIONS_FILE" >&2
  exit 1
fi

is_valid_digest() {
  [[ "${1:-}" =~ ^sha256:[0-9a-f]{64}$ ]]
}

# Resolve manifest list digest via Docker Hub Registry v2 API (curl + jq).
resolve_via_registry_api() {
  local image="$1"
  local registry="registry-1.docker.io"
  local repo tag ref_without_tag

  if ! command -v curl >/dev/null 2>&1; then
    return 1
  fi

  # Strip any existing @digest if present
  image="${image%%@*}"

  # Split tag (default: latest)
  if [[ "${image##*/}" == *:* ]]; then
    tag="${image##*:}"
    ref_without_tag="${image%:*}"
  else
    tag="latest"
    ref_without_tag="$image"
  fi

  # Detect custom registry vs Docker Hub
  local first_segment="${ref_without_tag%%/*}"
  if [[ "$ref_without_tag" == */* ]] && [[ "$first_segment" == *.* || "$first_segment" == *:* || "$first_segment" == "localhost" ]]; then
    registry="$first_segment"
    repo="${ref_without_tag#*/}"
  else
    if [[ "$ref_without_tag" == */* ]]; then
      repo="$ref_without_tag"
    else
      repo="library/${ref_without_tag}"
    fi
  fi

  local auth_header=""
  if [[ "$registry" == "registry-1.docker.io" || "$registry" == "docker.io" ]]; then
    registry="registry-1.docker.io"
    local token
    token="$(curl -fsSL "https://auth.docker.io/token?service=registry.docker.io&scope=repository:${repo}:pull" | jq -er '.token')" || return 1
    auth_header="Authorization: Bearer ${token}"
  fi

  local accept_header="application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json"
  local headers digest
  if [[ -n "$auth_header" ]]; then
    headers="$(curl -fsSI -H "$auth_header" -H "Accept: ${accept_header}" "https://${registry}/v2/${repo}/manifests/${tag}")" || return 1
  else
    headers="$(curl -fsSI -H "Accept: ${accept_header}" "https://${registry}/v2/${repo}/manifests/${tag}")" || return 1
  fi

  digest="$(printf '%s\n' "$headers" | awk 'BEGIN{IGNORECASE=1} /^docker-content-digest:/ {gsub(/\r/, "", $2); print $2; exit}')"
  if is_valid_digest "$digest"; then
    printf '%s\n' "$digest"
    return 0
  fi
  return 1
}

# Resolve multi-arch manifest list digest with fallback chain:
#   1. docker buildx imagetools inspect
#   2. crane digest
#   3. Registry v2 HTTP API (curl + jq)
resolve_digest() {
  local image="$1"
  local digest=""

  if command -v docker >/dev/null 2>&1 && docker buildx version >/dev/null 2>&1; then
    digest="$(docker buildx imagetools inspect --format '{{.Manifest.Digest}}' "$image" 2>/dev/null | tr -d '[:space:]' || true)"
    if ! is_valid_digest "$digest"; then
      digest="$(docker buildx imagetools inspect "$image" 2>/dev/null | awk '/^Digest:/ {print $2; exit}' || true)"
    fi
    if is_valid_digest "$digest"; then
      printf '%s\n' "$digest"
      return 0
    fi
  fi

  if command -v crane >/dev/null 2>&1; then
    digest="$(crane digest "$image" 2>/dev/null | tr -d '[:space:]' || true)"
    if is_valid_digest "$digest"; then
      printf '%s\n' "$digest"
      return 0
    fi
  fi

  if digest="$(resolve_via_registry_api "$image")" && is_valid_digest "$digest"; then
    printf '%s\n' "$digest"
    return 0
  fi

  echo "Error: failed to resolve digest for '${image}' via docker buildx, crane, or registry API." >&2
  return 1
}

TMP_FILE=""
cleanup() {
  if [[ -n "$TMP_FILE" ]]; then
    rm -f "$TMP_FILE" "${TMP_FILE}.next"
  fi
}
trap cleanup EXIT

TMP_FILE="$(mktemp "${VERSIONS_FILE}.XXXXXX")"
cp "$VERSIONS_FILE" "$TMP_FILE"

CHANGES=0

# Discover and update every { "image": ..., "digest": ... } entry anywhere in versions.json
mapfile -t entry_paths < <(jq -c 'paths(type == "object" and has("image") and has("digest"))' "$TMP_FILE")

if [[ "${#entry_paths[@]}" -eq 0 ]]; then
  echo "Error: no {image, digest} entries found in ${VERSIONS_FILE}." >&2
  exit 1
fi

for p in "${entry_paths[@]}"; do
  img="$(jq -er --argjson p "$p" 'getpath($p).image' "$TMP_FILE")"
  if [[ -z "$img" ]]; then
    echo "Error: empty image field at path ${p} in ${VERSIONS_FILE}." >&2
    exit 1
  fi

  old_dig="$(jq -r --argjson p "$p" 'getpath($p).digest // ""' "$TMP_FILE")"
  new_dig="$(resolve_digest "$img")"

  if [[ "$old_dig" != "$new_dig" ]]; then
    printf 'UPDATE  %-32s %s -> %s\n' "$img" "${old_dig:-<unpinned>}" "$new_dig"
    jq --argjson p "$p" --arg d "$new_dig" 'setpath($p + ["digest"]; $d)' "$TMP_FILE" > "${TMP_FILE}.next"
    mv "${TMP_FILE}.next" "$TMP_FILE"
    CHANGES=$((CHANGES + 1))
  else
    printf 'CURRENT %-32s %s\n' "$img" "$new_dig"
  fi
done

sync_dockerfile_args() {
  local versions_file="$1"
  local debian_ref alpine_ref jdk25_deb_ref jdk25_alp_ref
  debian_ref="$(jq -er '.base.debian | "\(.image)@\(.digest)"' "$versions_file")"
  alpine_ref="$(jq -er '.base.alpine | "\(.image)@\(.digest)"' "$versions_file")"
  jdk25_deb_ref="$(jq -er '.runtimes.java["25"].debian | "\(.image)@\(.digest)"' "$versions_file")"
  jdk25_alp_ref="$(jq -er '.runtimes.java["25"].alpine | "\(.image)@\(.digest)"' "$versions_file")"

  local df
  while IFS= read -r df; do
    sed -E -i \
      -e "s|^(ARG DEBIAN_IMAGE=).*|\\1${debian_ref}|" \
      -e "s|^(ARG ALPINE_IMAGE=).*|\\1${alpine_ref}|" \
      -e "s|^(ARG JDK_IMAGE=eclipse-temurin:25-jdk)(@sha256:[0-9a-f]{64})?\$|ARG JDK_IMAGE=${jdk25_deb_ref}|" \
      -e "s|^(ARG JDK_IMAGE=eclipse-temurin:25-jdk-alpine)(@sha256:[0-9a-f]{64})?\$|ARG JDK_IMAGE=${jdk25_alp_ref}|" \
      "$df"
  done < <(find "${REPO_ROOT}/images" -type f -name 'Dockerfile' | sort)
}

if [[ "$CHANGES" -eq 0 ]]; then
  echo "All image digests in ${VERSIONS_FILE} are already up to date."
  exit 0
fi

if [[ "$DRY_RUN" == true ]]; then
  echo "Dry run: ${CHANGES} digest(s) would be updated in ${VERSIONS_FILE} (no changes written)."
  exit 0
fi

# Preserve original permissions when atomically replacing versions.json
chmod --reference="$VERSIONS_FILE" "$TMP_FILE" 2>/dev/null || chmod 0644 "$TMP_FILE"
mv "$TMP_FILE" "$VERSIONS_FILE"
TMP_FILE=""
sync_dockerfile_args "$VERSIONS_FILE"
echo "Updated ${CHANGES} digest(s) in ${VERSIONS_FILE} and synced Dockerfile default ARGs."
