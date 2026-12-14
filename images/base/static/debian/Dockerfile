# syntax=docker/dockerfile:1
#
# Distroless Static Base Image (Debian Trixie -> FROM scratch)
#
# Intended for statically linked binaries (Go with CGO_ENABLED=0, Rust musl, etc.).
# Contains:
#   - CA certificates (/etc/ssl/certs/ca-certificates.crt)
#   - Timezone data (/usr/share/zoneinfo)
#   - Non-root user `nonroot` (UID/GID 65532), /home/nonroot, /tmp (1777)
#   - /etc/passwd, /etc/group, /etc/nsswitch.conf, /etc/os-release
#   - /var/lib/dpkg/status.d/* metadata for Trivy/Grype/Syft SBOM & CVE scanning
#   - ZERO shell, ZERO package manager, ZERO coreutils
#
# Build from repository root:
#   docker build -f images/base/static/debian/Dockerfile -t local/distroless/static:latest .

ARG DEBIAN_IMAGE=debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0

FROM ${DEBIAN_IMAGE} AS rootfs

ENV DEBIAN_FRONTEND=noninteractive

RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
      ca-certificates \
      tzdata; \
    update-ca-certificates; \
    rm -rf /var/lib/apt/lists/*

COPY scripts/extract-deb-libs.sh /usr/local/bin/extract-deb-libs.sh

RUN set -eux; \
    chmod +x /usr/local/bin/extract-deb-libs.sh; \
    /usr/local/bin/extract-deb-libs.sh --rootfs /rootfs --mode static

# -----------------------------------------------------------------------------
# Final minimal scratch image
# -----------------------------------------------------------------------------
FROM scratch

ARG DEBIAN_IMAGE=debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0

LABEL org.opencontainers.image.title="distroless-static" \
      org.opencontainers.image.description="Minimal non-root FROM scratch base image for statically linked binaries (Debian Trixie CA certs, tzdata, dpkg status.d metadata)." \
      org.opencontainers.image.source="https://github.com/sa6uhi/distroless-images" \
      org.opencontainers.image.licenses="Apache-2.0" \
      org.opencontainers.image.vendor="distroless-images" \
      org.opencontainers.image.base.name="${DEBIAN_IMAGE}"

COPY --from=rootfs /rootfs /

ENV HOME=/home/nonroot \
    SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt

USER 65532:65532
