# syntax=docker/dockerfile:1
#
# Distroless Java Runtime Image (Eclipse Temurin jlink JRE + Debian Trixie cc -> FROM scratch)
#
# Multi-stage build producing a minimal, auditable, non-root Java 17 / 21 / 25 LTS runtime:
#   - Stage `jdk`:    Creates a stripped, compressed custom JRE via `jlink`
#   - Stage `rootfs`: Assembles minimal Debian Trixie cc rootfs + dpkg status.d metadata
#   - Final stage:    `FROM scratch`, non-root user 65532:65532, immutable /app (root:root 0755),
#                     writable /tmp (1777) and /home/nonroot (65532:65532), ENTRYPOINT ["java"]
#
# Build from repository root:
#   docker build -f images/java/debian/Dockerfile \
#     --build-arg JAVA_VERSION=25 \
#     --build-arg JDK_IMAGE=eclipse-temurin:25-jdk \
#     -t local/distroless/java:25 .

ARG DEBIAN_IMAGE=debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979
ARG JDK_IMAGE=eclipse-temurin:25-jdk@sha256:a3004be8af9de358fb952d3535a3c3475d16d32430b9dff29f91a6fb8f9c8677
ARG JAVA_VERSION=25
ARG JAVA_PROFILE=minimal
ARG JLINK_MODULES=ALL-MODULE-PATH

# -----------------------------------------------------------------------------
# Stage 1: Build minimal JRE with jlink
# -----------------------------------------------------------------------------
FROM ${JDK_IMAGE} AS jdk

ARG JAVA_VERSION=25
ARG JLINK_MODULES=ALL-MODULE-PATH

COPY scripts/build-jre.sh /usr/local/bin/build-jre.sh

RUN set -eux; \
    chmod +x /usr/local/bin/build-jre.sh; \
    JAVA_VERSION="${JAVA_VERSION}" JLINK_MODULES="${JLINK_MODULES}" /usr/local/bin/build-jre.sh

# -----------------------------------------------------------------------------
# Stage 2: Assemble minimal Debian Trixie cc rootfs with dpkg status.d metadata
# -----------------------------------------------------------------------------
FROM ${DEBIAN_IMAGE} AS rootfs

ARG JAVA_PROFILE=minimal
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
    if [ "${JAVA_PROFILE}" = "extra" ] || [ "${JAVA_PROFILE}" = "full" ]; then \
      apt-get install -y --no-install-recommends \
        libfreetype6 \
        libfontconfig1 \
        fontconfig-config \
        fontconfig \
        fonts-dejavu-core \
        fonts-liberation \
        libatomic1; \
    fi; \
    if [ "${JAVA_PROFILE}" = "full" ]; then \
      apt-get install -y --no-install-recommends \
        libssl3t64; \
    fi; \
    update-ca-certificates; \
    rm -rf /var/lib/apt/lists/*

COPY scripts/extract-deb-libs.sh /usr/local/bin/extract-deb-libs.sh

RUN set -eux; \
    chmod +x /usr/local/bin/extract-deb-libs.sh; \
    /usr/local/bin/extract-deb-libs.sh --rootfs /rootfs --mode cc --profile "${JAVA_PROFILE}"; \
    # Immutable application directory owned by root:root (0755)
    mkdir -p /rootfs/app; \
    chown 0:0 /rootfs/app; \
    chmod 0755 /rootfs/app

# -----------------------------------------------------------------------------
# Stage 3: Final minimal scratch Java image
# -----------------------------------------------------------------------------
FROM scratch

ARG DEBIAN_IMAGE=debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979
ARG JDK_IMAGE=eclipse-temurin:25-jdk@sha256:a3004be8af9de358fb952d3535a3c3475d16d32430b9dff29f91a6fb8f9c8677
ARG JAVA_VERSION=25
ARG JAVA_PROFILE=minimal

LABEL org.opencontainers.image.title="distroless-java" \
      org.opencontainers.image.description="Minimal non-root FROM scratch Java ${JAVA_VERSION} (${JAVA_PROFILE}) runtime image built with jlink on a Debian Trixie cc rootfs." \
      org.opencontainers.image.version="${JAVA_VERSION}" \
      org.opencontainers.image.source="https://github.com/sa6uhi/distroless-images" \
      org.opencontainers.image.licenses="Apache-2.0" \
      org.opencontainers.image.vendor="distroless-images" \
      org.opencontainers.image.base.name="${DEBIAN_IMAGE}" \
      org.distroless-images.jdk.source="${JDK_IMAGE}" \
      org.distroless-images.java.profile="${JAVA_PROFILE}"

COPY --from=rootfs /rootfs /
COPY --from=jdk /opt/java/jre /opt/java/jre

ENV JAVA_HOME=/opt/java/jre \
    PATH=/opt/java/jre/bin \
    LANG=C.UTF-8 \
    HOME=/home/nonroot \
    XDG_CACHE_HOME=/tmp \
    SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt

WORKDIR /app
USER 65532:65532

ENTRYPOINT ["java"]
