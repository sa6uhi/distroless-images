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
#   docker build -f images/java/Dockerfile \
#     --build-arg JAVA_VERSION=25 \
#     --build-arg JDK_IMAGE=eclipse-temurin:25-jdk \
#     -t local/distroless/java:25 .

ARG DEBIAN_IMAGE=debian:trixie-slim
ARG JDK_IMAGE=eclipse-temurin:25-jdk
ARG JAVA_VERSION=25
ARG JLINK_MODULES=ALL-MODULE-PATH

# -----------------------------------------------------------------------------
# Stage 1: Build minimal JRE with jlink
# -----------------------------------------------------------------------------
FROM ${JDK_IMAGE} AS jdk

ARG JAVA_VERSION=25
ARG JLINK_MODULES=ALL-MODULE-PATH

RUN set -eux; \
    # Java 21+ (including Java 25 LTS) supports --compress=zip-6 (clean, no deprecation warning); \
    # Java 17 uses --compress=2. \
    if [ "${JAVA_VERSION}" -ge 21 ] 2>/dev/null; then \
      COMPRESS_FLAG="--compress=zip-6"; \
    else \
      COMPRESS_FLAG="--compress=2"; \
    fi; \
    MODULES="${JLINK_MODULES}"; \
    if [ "${MODULES}" = "ALL-MODULE-PATH" ]; then \
      # Build a full headless/runtime JRE: include all standard Java SE & runtime JDK modules, \
      # excluding JDK-only build/dev tools (and jdk.jlink, which JEP 493 forbids linking without jmods). \
      MODULES="$(java --list-modules \
        | sed 's/@.*//' \
        | grep -Ev '^(jdk\.jlink|jdk\.jpackage|jdk\.javadoc|jdk\.jshell|jdk\.compiler|jdk\.jdeps|jdk\.jartool|jdk\.editpad|jdk\.jconsole)$' \
        | paste -sd,)"; \
    fi; \
    if [ -d "${JAVA_HOME}/jmods" ]; then \
      jlink \
        --module-path "${JAVA_HOME}/jmods" \
        --add-modules "${MODULES}" \
        --strip-debug \
        --no-man-pages \
        --no-header-files \
        "${COMPRESS_FLAG}" \
        --output /opt/java/jre; \
    else \
      jlink \
        --add-modules "${MODULES}" \
        --strip-debug \
        --no-man-pages \
        --no-header-files \
        "${COMPRESS_FLAG}" \
        --output /opt/java/jre; \
    fi; \
    # Ensure release metadata exists for SBOM / runtime introspection \
    if [ ! -f /opt/java/jre/release ] && [ -f /opt/java/openjdk/release ]; then \
      cp -a /opt/java/openjdk/release /opt/java/jre/release; \
    fi; \
    /opt/java/jre/bin/java -version

# -----------------------------------------------------------------------------
# Stage 2: Assemble minimal Debian Trixie cc rootfs with dpkg status.d metadata
# -----------------------------------------------------------------------------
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
    /usr/local/bin/extract-deb-libs.sh --rootfs /rootfs --mode cc; \
    # Immutable application directory owned by root:root (0755)
    mkdir -p /rootfs/app; \
    chown 0:0 /rootfs/app; \
    chmod 0755 /rootfs/app

# -----------------------------------------------------------------------------
# Stage 3: Final minimal scratch Java image
# -----------------------------------------------------------------------------
FROM scratch

ARG DEBIAN_IMAGE=debian:trixie-slim
ARG JDK_IMAGE=eclipse-temurin:25-jdk
ARG JAVA_VERSION=25

LABEL org.opencontainers.image.title="distroless-java" \
      org.opencontainers.image.description="Minimal non-root FROM scratch Java ${JAVA_VERSION} runtime image built with jlink on a Debian Trixie cc rootfs." \
      org.opencontainers.image.version="${JAVA_VERSION}" \
      org.opencontainers.image.source="https://github.com/distroless-images/distroless-images" \
      org.opencontainers.image.licenses="Apache-2.0" \
      org.opencontainers.image.vendor="distroless-images" \
      org.opencontainers.image.base.name="${DEBIAN_IMAGE}" \
      org.distroless-images.jdk.source="${JDK_IMAGE}"

COPY --from=rootfs /rootfs /
COPY --from=jdk /opt/java/jre /opt/java/jre

ENV JAVA_HOME=/opt/java/jre \
    PATH=/opt/java/jre/bin \
    LANG=C.UTF-8 \
    HOME=/home/nonroot \
    SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt

WORKDIR /app
USER 65532:65532

ENTRYPOINT ["java"]
