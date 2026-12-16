# Extending Distroless Images

This guide explains the three Java runtime tiers, multi-stage library overlays, and runtime temporary directory rules for native JNI libraries.

---

## Java Runtime Tiers

All Java tiers end with `FROM scratch`, run as `USER 65532:65532`, and exclude shells and package managers. Choose the smallest tier that satisfies your application dependencies.

| Tier | GHCR Tags (Java 25 Example) | Included Native Libraries | Intended Workloads |
| :--- | :--- | :--- | :--- |
| **Default (`minimal`)** | `java:25`, `java:25-alpine` | `cc` (`libc`, `libgcc`, `libstdc++`, `zlib`) + Temurin `jlink` JRE | Headless microservices, REST/gRPC APIs, Kafka workers |
| **`extra`** | `java:25-extra`, `java:25-extra-alpine` | Default + `libfreetype`, `fontconfig` (prebuilt cache), DejaVu and Liberation fonts, `libatomic` | OpenPDF, iText, Apache POI, JasperReports, PDFBox, `ImageIO` |
| **`full`** | `java:25-full`, `java:25-full-alpine` | `extra` + OpenSSL (`libssl3`, `libcrypto3`) and `musl-locales` (Alpine) | Native TLS/OpenSSL JNI (Netty `tcnative`, Tomcat Native, native DB drivers) |

The same `-extra` and `-full` tags exist for Java 21 and Java 17 on both Debian and Alpine.

---

## Adding App-Specific Native Libraries (Multi-Stage Overlay)

Do not add specialized native libraries (such as `libpq5`, `libgomp1`, `libsqlite3`, `ffmpeg`, or `tesseract`) to shared base images. Instead, install the required package in a matching builder stage and copy the files into your final image.

### Example: Adding `libpq5` on Debian 13

```dockerfile
# syntax=docker/dockerfile:1

FROM debian:trixie-slim AS native-deps
ENV DEBIAN_FRONTEND=noninteractive
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends libpq5; \
    mkdir -p /overlay/usr/lib /overlay/var/lib/dpkg/status.d; \
    dpkg -L libpq5 | grep -E '\.so(\.|$)' | xargs -r -I{} cp -a --parents {} /overlay/; \
    dpkg-query -s libpq5 > /overlay/var/lib/dpkg/status.d/libpq5; \
    rm -rf /var/lib/apt/lists/*

FROM ghcr.io/sa6uhi/distroless-images/java:25
COPY --from=native-deps /overlay/ /
COPY --chown=65532:65532 target/app.jar /app/app.jar
CMD ["-jar", "/app/app.jar"]
```

Always match the builder OS to the runtime image (`debian:trixie-slim` for Debian images, `alpine:3.25` for Alpine images).

---

## Building Custom Images with `EXTRA_PKGS` or `JAVA_PROFILE`

Build any Java tier locally with `Makefile`:

```bash
# Build and test Java 25 extra (Debian)
make build-java-25 JAVA_PROFILE=extra
make test-debian JAVA_PROFILE=extra

# Build and test Java 25 full (Alpine)
make build-java-25-alpine JAVA_PROFILE=full
make test-alpine JAVA_PROFILE=full
```

For custom forks, `scripts/extract-deb-libs.sh` and `scripts/extract-apk-libs.sh` also accept repeatable `--extra-pkg <pkg>` flags to extract shared libraries and scanner metadata.

---

## Native JNI Libraries and `/tmp` (`noexec`)

Several Java libraries extract native `.so` files into `java.io.tmpdir` (`/tmp`) at startup and load them with `dlopen`:

- Kafka Streams (`rocksdbjni`)
- `snappy-java`
- `zstd-jni`
- Netty native `epoll` transport
- `sqlite-jdbc` and `jna`

When Kubernetes mounts `/tmp` with `noexec`, `dlopen` fails with `Operation not permitted`. To keep `/tmp` locked down while allowing JNI loading, mount a dedicated `emptyDir` without `noexec` and pass `-Djava.io.tmpdir=/var/tmp/jni` (or remove `noexec` from the `/tmp` `emptyDir` mount) in your pod specification.
