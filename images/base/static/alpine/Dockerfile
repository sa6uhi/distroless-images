# syntax=docker/dockerfile:1
#
# Distroless Static Base Image (Alpine Linux -> FROM scratch)
#
# Intended for statically linked binaries (Go with CGO_ENABLED=0, Rust musl, etc.).
# Contains:
#   - CA certificates (/etc/ssl/certs/ca-certificates.crt, /etc/ssl/cert.pem)
#   - Timezone data (/usr/share/zoneinfo, /etc/localtime)
#   - Non-root user `nonroot` (UID/GID 65532), /home/nonroot, /tmp (1777)
#   - /etc/passwd, /etc/group, /etc/alpine-release, /etc/os-release
#   - /lib/apk/db/installed metadata for Trivy/Grype/Syft SBOM & CVE scanning
#   - ZERO shell, ZERO package manager, ZERO coreutils
#
# Build from repository root:
#   docker build -f images/base/static/alpine/Dockerfile -t local/distroless/static:alpine .

ARG ALPINE_IMAGE=alpine:3.25@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc

FROM ${ALPINE_IMAGE} AS rootfs

RUN set -eux; \
    apk add --no-cache \
      ca-certificates-bundle \
      tzdata

COPY scripts/extract-apk-libs.sh /usr/local/bin/extract-apk-libs.sh

RUN set -eux; \
    chmod +x /usr/local/bin/extract-apk-libs.sh; \
    /usr/local/bin/extract-apk-libs.sh --rootfs /rootfs --mode static

# -----------------------------------------------------------------------------
# Final minimal scratch image
# -----------------------------------------------------------------------------
FROM scratch

ARG ALPINE_IMAGE=alpine:3.25@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc

LABEL org.opencontainers.image.title="distroless-static" \
      org.opencontainers.image.description="Minimal non-root FROM scratch base image for statically linked binaries (Alpine Linux CA certs, tzdata, apk db metadata)." \
      org.opencontainers.image.source="https://github.com/sa6uhi/distroless-images" \
      org.opencontainers.image.licenses="Apache-2.0" \
      org.opencontainers.image.vendor="distroless-images" \
      org.opencontainers.image.base.name="${ALPINE_IMAGE}"

COPY --from=rootfs /rootfs /

ENV HOME=/home/nonroot \
    SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt

USER 65532:65532
