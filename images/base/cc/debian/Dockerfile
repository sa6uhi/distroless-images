# syntax=docker/dockerfile:1
#
# Distroless C/C++ (cc) Base Image (Debian Trixie -> FROM scratch)
#
# Intended for dynamically linked C, C++, Rust (glibc), Go (CGO_ENABLED=1),
# and language runtime images (e.g. Java).
# Contains everything in `static` plus:
#   - Multi-arch runtime shared libraries: libc6, libgcc-s1, libstdc++6, zlib1g
#   - Architecture-appropriate dynamic linker (ld-linux-*)
#   - /etc/ld.so.conf, /etc/ld.so.conf.d, /etc/ld.so.cache
#   - /var/lib/dpkg/status.d/* metadata for all included packages
#   - ZERO shell, ZERO package manager, ZERO coreutils
#
# Build from repository root:
#   docker build -f images/base/cc/debian/Dockerfile -t local/distroless/cc:latest .

ARG DEBIAN_IMAGE=debian:trixie-slim@sha256:353279db7fe205451ab3aaf24621c31ce51c344b72fc8a1e9e8003dc03833747

FROM ${DEBIAN_IMAGE} AS rootfs

ENV DEBIAN_FRONTEND=noninteractive

RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
      ca-certificates \
      tzdata \
      libc6 \
      libgcc-s1 \
      libstdc++6 \
      zlib1g; \
    update-ca-certificates; \
    rm -rf /var/lib/apt/lists/*

COPY scripts/extract-deb-libs.sh /usr/local/bin/extract-deb-libs.sh

RUN set -eux; \
    chmod +x /usr/local/bin/extract-deb-libs.sh; \
    /usr/local/bin/extract-deb-libs.sh --rootfs /rootfs --mode cc

# -----------------------------------------------------------------------------
# Final minimal scratch image
# -----------------------------------------------------------------------------
FROM scratch

ARG DEBIAN_IMAGE=debian:trixie-slim@sha256:353279db7fe205451ab3aaf24621c31ce51c344b72fc8a1e9e8003dc03833747

LABEL org.opencontainers.image.title="distroless-cc" \
      org.opencontainers.image.description="Minimal non-root FROM scratch base image with glibc, libgcc, libstdc++, zlib, CA certs, tzdata, and dpkg status.d metadata (Debian Trixie)." \
      org.opencontainers.image.source="https://github.com/sa6uhi/distroless-images" \
      org.opencontainers.image.licenses="Apache-2.0" \
      org.opencontainers.image.vendor="distroless-images" \
      org.opencontainers.image.base.name="${DEBIAN_IMAGE}"

COPY --from=rootfs /rootfs /

ENV HOME=/home/nonroot \
    SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt

USER 65532:65532
