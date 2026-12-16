# syntax=docker/dockerfile:1
#
# Distroless Java Runtime Image (Eclipse Temurin Alpine jlink JRE + Alpine Linux cc -> FROM scratch)
#
# Multi-stage build producing a minimal, auditable, non-root Java 17 / 21 / 25 LTS runtime on musl:
#   - Stage `jdk`:    Creates a stripped, compressed custom JRE via `jlink`
#   - Stage `rootfs`: Assembles minimal Alpine Linux cc rootfs + apk db metadata
#   - Final stage:    `FROM scratch`, non-root user 65532:65532, immutable /app (root:root 0755),
#                     writable /tmp (1777) and /home/nonroot (65532:65532), ENTRYPOINT ["java"]
#
# Build from repository root:
#   docker build -f images/java/alpine/Dockerfile \
#     --build-arg JAVA_VERSION=25 \
#     --build-arg JDK_IMAGE=eclipse-temurin:25-jdk-alpine \
#     -t local/distroless/java:25-alpine .

ARG ALPINE_IMAGE=alpine:3.25@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc
ARG JDK_IMAGE=eclipse-temurin:25-jdk-alpine@sha256:22edbb1021420ae6e248519d1af07577742314d67d4c60fcbb2e285b7e47fa78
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
# Stage 2: Assemble minimal Alpine Linux cc rootfs with apk db metadata
# -----------------------------------------------------------------------------
FROM ${ALPINE_IMAGE} AS rootfs

ARG JAVA_PROFILE=minimal

RUN set -eux; \
    apk add --no-cache \
      ca-certificates-bundle \
      tzdata \
      musl \
      libgcc \
      libstdc++ \
      zlib; \
    if [ "${JAVA_PROFILE}" = "extra" ] || [ "${JAVA_PROFILE}" = "full" ]; then \
      apk add --no-cache \
        freetype \
        fontconfig \
        font-dejavu \
        font-liberation \
        libatomic; \
    fi; \
    if [ "${JAVA_PROFILE}" = "full" ]; then \
      apk add --no-cache \
        libssl3 \
        libcrypto3 \
        musl-locales \
        musl-locales-lang; \
    fi

COPY scripts/extract-apk-libs.sh /usr/local/bin/extract-apk-libs.sh

RUN set -eux; \
    chmod +x /usr/local/bin/extract-apk-libs.sh; \
    /usr/local/bin/extract-apk-libs.sh --rootfs /rootfs --mode cc --profile "${JAVA_PROFILE}"; \
    # Immutable application directory owned by root:root (0755)
    mkdir -p /rootfs/app; \
    chown 0:0 /rootfs/app; \
    chmod 0755 /rootfs/app

# -----------------------------------------------------------------------------
# Stage 3: Final minimal scratch Java image
# -----------------------------------------------------------------------------
FROM scratch

ARG ALPINE_IMAGE=alpine:3.25@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc
ARG JDK_IMAGE=eclipse-temurin:25-jdk-alpine@sha256:22edbb1021420ae6e248519d1af07577742314d67d4c60fcbb2e285b7e47fa78
ARG JAVA_VERSION=25
ARG JAVA_PROFILE=minimal

LABEL org.opencontainers.image.title="distroless-java" \
      org.opencontainers.image.description="Minimal non-root FROM scratch Java ${JAVA_VERSION} (${JAVA_PROFILE}) runtime image built with jlink on an Alpine Linux cc rootfs." \
      org.opencontainers.image.version="${JAVA_VERSION}-alpine" \
      org.opencontainers.image.source="https://github.com/sa6uhi/distroless-images" \
      org.opencontainers.image.licenses="Apache-2.0" \
      org.opencontainers.image.vendor="distroless-images" \
      org.opencontainers.image.base.name="${ALPINE_IMAGE}" \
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
