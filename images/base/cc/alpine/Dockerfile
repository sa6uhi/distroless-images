# syntax=docker/dockerfile:1
#
# Distroless C/C++ (cc) Base Image (Alpine Linux -> FROM scratch)
#
# Intended for dynamically linked C, C++, Rust (musl), Go (CGO_ENABLED=1),
# and language runtime images (e.g. Java on Alpine/musl).
# Contains everything in `static` plus:
#   - musl dynamic linker and libc (ld-musl-*, libc.musl-*)
#   - C/C++ runtime shared libraries: libgcc, libstdc++, zlib
#   - /lib/apk/db/installed metadata for all included packages
#   - ZERO shell, ZERO package manager, ZERO coreutils
#
# Build from repository root:
#   docker build -f images/base/cc/alpine/Dockerfile -t local/distroless/cc:alpine .

ARG ALPINE_IMAGE=alpine:3.25@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc

FROM ${ALPINE_IMAGE} AS rootfs

RUN set -eux; \
    apk add --no-cache \
      ca-certificates-bundle \
      tzdata \
      musl \
      libgcc \
      libstdc++ \
      zlib

COPY scripts/extract-apk-libs.sh /usr/local/bin/extract-apk-libs.sh

RUN set -eux; \
    chmod +x /usr/local/bin/extract-apk-libs.sh; \
    /usr/local/bin/extract-apk-libs.sh --rootfs /rootfs --mode cc

# -----------------------------------------------------------------------------
# Final minimal scratch image
# -----------------------------------------------------------------------------
FROM scratch

ARG ALPINE_IMAGE=alpine:3.25@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc

LABEL org.opencontainers.image.title="distroless-cc" \
      org.opencontainers.image.description="Minimal non-root FROM scratch base image with musl, libgcc, libstdc++, zlib, CA certs, tzdata, and apk db metadata (Alpine Linux)." \
      org.opencontainers.image.source="https://github.com/sa6uhi/distroless-images" \
      org.opencontainers.image.licenses="Apache-2.0" \
      org.opencontainers.image.vendor="distroless-images" \
      org.opencontainers.image.base.name="${ALPINE_IMAGE}"

COPY --from=rootfs /rootfs /

ENV HOME=/home/nonroot \
    SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt

USER 65532:65532
