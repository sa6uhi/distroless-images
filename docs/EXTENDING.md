# Extending Distroless Images

This guide covers the Java runtime tiers, how to add native libraries to an image, and JNI libraries with `/tmp`.

---

## Java Runtime Tiers

All tiers use `FROM scratch`, run as `65532:65532`, and contain no shell. Use the smallest tier that your application needs.

| Tier | Tags (Java 25) | Adds | Use for |
| :--- | :--- | :--- | :--- |
| Default | `java:25`, `java:25-alpine` | `cc` + Temurin `jlink` JRE | Headless services, REST and gRPC APIs, Kafka workers |
| `extra` | `java:25-extra`, `java:25-extra-alpine` | `libfreetype`, `fontconfig` (prebuilt cache), DejaVu and Liberation fonts, `libatomic` | OpenPDF, iText, Apache POI, JasperReports, PDFBox, `ImageIO` |
| `full` | `java:25-full`, `java:25-full-alpine` | `extra` + OpenSSL (`libssl3`, `libcrypto3`), and `musl-locales` on Alpine | Netty `tcnative`, Tomcat Native, native database drivers |

Java 17 and 21 have the same tiers.

---

## Adding Native Libraries

Do not add app-specific libraries (for example, `libpq5`, `libgomp1`, or `ffmpeg`) to the shared images. Install the package in a builder stage and copy its files into your image. Use the same OS as the runtime image (`debian:trixie-slim` or `alpine:3.25`).

Example: `libpq5` on Debian 13. The `status.d` entry lets CVE scanners see the package.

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

To build a tier locally, set `JAVA_PROFILE`:

```bash
make build-java-25 JAVA_PROFILE=extra && make test-debian JAVA_PROFILE=extra
make build-java-25-alpine JAVA_PROFILE=full && make test-alpine JAVA_PROFILE=full
```

---

## JNI Libraries and `/tmp` (`noexec`)

Some Java libraries extract native `.so` files to `java.io.tmpdir` (`/tmp`) and load them at startup. Examples are `rocksdbjni` (Kafka Streams), `snappy-java`, `zstd-jni`, Netty native `epoll`, `sqlite-jdbc`, and `jna`.

If Kubernetes mounts `/tmp` with `noexec`, loading fails with `Operation not permitted`. To fix this, mount a separate `emptyDir` without `noexec` (for example, at `/var/tmp/jni`) and set `-Djava.io.tmpdir=/var/tmp/jni`.
