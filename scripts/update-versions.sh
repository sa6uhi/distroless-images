#!/usr/bin/env bash
# Resolves the latest upstream multi-arch manifest list digests for base images
# defined in versions.json and atomically updates versions.json.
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

Resolve latest upstream multi-arch manifest list digests for images in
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

for cmd in jq; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Error: required dependency '$cmd' is not installed." >&2
    exit 1
  fi
done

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
  if [[ -n "$TMP_FILE" && -f "$TMP_FILE" ]]; then
    rm -f "$TMP_FILE"
  fi
}
trap cleanup EXIT

TMP_FILE="$(mktemp "${VERSIONS_FILE}.XXXXXX")"
cp "$VERSIONS_FILE" "$TMP_FILE"

CHANGES=0

# 1. Update Debian base image digest
debian_image="$(jq -er '.debian.image' "$TMP_FILE")"
old_debian_digest="$(jq -r '.debian.digest // ""' "$TMP_FILE")"
new_debian_digest="$(resolve_digest "$debian_image")"

if [[ "$old_debian_digest" != "$new_debian_digest" ]]; then
  printf 'UPDATE  %-28s %s -> %s\n' "$debian_image" "${old_debian_digest:-<unpinned>}" "$new_debian_digest"
  jq --arg d "$new_debian_digest" '.debian.digest = $d' "$TMP_FILE" > "${TMP_FILE}.next"
  mv "${TMP_FILE}.next" "$TMP_FILE"
  CHANGES=$((CHANGES + 1))
else
  printf 'CURRENT %-28s %s\n' "$debian_image" "$new_debian_digest"
fi

# 2. Update all Java JDK base image digests defined in versions.json
mapfile -t java_versions < <(jq -r '.java | keys[]' "$TMP_FILE")
for jver in "${java_versions[@]}"; do
  jdk_image="$(jq -er --arg v "$jver" '.java[$v].jdk_image' "$TMP_FILE")"
  old_jdk_digest="$(jq -r --arg v "$jver" '.java[$v].jdk_digest // ""' "$TMP_FILE")"
  new_jdk_digest="$(resolve_digest "$jdk_image")"

  if [[ "$old_jdk_digest" != "$new_jdk_digest" ]]; then
    printf 'UPDATE  %-28s %s -> %s\n' "$jdk_image" "${old_jdk_digest:-<unpinned>}" "$new_jdk_digest"
    jq --arg v "$jver" --arg d "$new_jdk_digest" '.java[$v].jdk_digest = $d' "$TMP_FILE" > "${TMP_FILE}.next"
    mv "${TMP_FILE}.next" "$TMP_FILE"
    CHANGES=$((CHANGES + 1))
  else
    printf 'CURRENT %-28s %s\n' "$jdk_image" "$new_jdk_digest"
  fi
done

if [[ "$CHANGES" -eq 0 ]]; then
  echo "All base image digests in ${VERSIONS_FILE} are already up to date."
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
echo "Updated ${CHANGES} digest(s) in ${VERSIONS_FILE}."
