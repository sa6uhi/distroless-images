# distroless-images

Minimal, non-root `FROM scratch` container images for **Debian 13 (`trixie`, `glibc`)** and **Alpine 3.25 (`musl`)**. The images contain no shells, no package managers, and no download tools.

- Every image runs as `65532:65532` (`nonroot`).
- [`versions.json`](versions.json) pins all upstream base and JDK digests. A daily workflow opens update pull requests.
- CI rebuilds all images every day to get OS security fixes.
- Cosign signs every image. Trivy and Grype scan every image.
- CVE scanners can read the package metadata (`/var/lib/dpkg/status.d` on Debian, `/lib/apk/db/installed` on Alpine).

---

## Images

All images are in `ghcr.io/sa6uhi/distroless-images`:

- **`static`**: CA certificates, `tzdata`, and minimal `/etc` files. Use it for static binaries (Go with `CGO_ENABLED=0`, static Rust).
- **`cc`**: `static` plus `libc`, `libgcc`, `libstdc++`, and `zlib`. Use it for dynamic C, C++, Rust, or Go (`CGO_ENABLED=1`) binaries.
- **`java`**: `cc` plus a `jlink` Temurin JRE for Java 17, 21, or 25 LTS. The entrypoint is `java`.

Each Java version has three tiers. The [Extending Guide](docs/EXTENDING.md) lists the contents of each tier.

- **Default**: Headless services and APIs.
- **`extra`**: Adds fonts and `fontconfig` for PDF, image, and Office document libraries.
- **`full`**: Adds OpenSSL to `extra` for native TLS.

All images support `linux/amd64` and `linux/arm64`. The Java 17 Alpine images (all tiers) support `linux/amd64` only, because upstream Temurin 17 Alpine has no `arm64` build.

### Tags

- **`static` and `cc`**: `latest` (Debian) and `alpine`.
- **`java`**: `<version>[-<tier>]` for Debian and `<version>[-<tier>]-alpine` for Alpine. Examples: `25`, `21-extra`, `17-full-alpine`.
- **Java 25 shortcuts**: `latest`, `alpine`, `extra`, `extra-alpine`, `full`, and `full-alpine`.
- **Debian aliases**: Each Debian tag also has `-debian` and `-debian13` forms (for example, `25-debian13`). Use `-debian13` to stay on Debian 13 after a new Debian release.
- **Pin tags**: Each build also gets `<tag>-<variant>-YYYYMMDD` and `<tag>-<variant>-sha-<commit>` (for example, `25-debian-20261228`).

Daily rebuilds move all tags except date tags. For an immutable reference, pull by digest. Each [release](https://github.com/sa6uhi/distroless-images/releases) lists the digests.

---

## Debian or Alpine

Use Debian by default. Use Alpine only for static binaries or for workloads that you tested on `musl`:

- Most prebuilt JNI libraries (Netty `epoll`, RocksDB, Snappy, Zstd, gRPC) need `glibc`.
- The `musl` allocator and smaller default thread stacks can make busy JVMs slower.
- `musl` resolves DNS search domains differently, which can cause problems in Kubernetes.
- Alpine scans can miss unpatched CVEs. See [CVE data](docs/ARCHITECTURE.md#cve-data-alpine-secfixes-and-debian-tracker).

---

## Quickstart

Keep build tools (Maven, Gradle, the Go compiler, full JDKs) in the build stage. The runtime stage has no shell, so use the JSON exec form for `ENTRYPOINT` and `CMD`.

### Java 25 (Maven)

```dockerfile
# syntax=docker/dockerfile:1

FROM maven:3.9-eclipse-temurin-25 AS builder
WORKDIR /src
COPY pom.xml .
RUN mvn -B dependency:go-offline
COPY src src
RUN mvn -B package -DskipTests

# Use :25-alpine for Alpine, or :21 or :17 for an earlier LTS
FROM ghcr.io/sa6uhi/distroless-images/java:25
WORKDIR /app
COPY --from=builder --chown=65532:65532 /src/target/app.jar /app/app.jar
EXPOSE 8080
# ENTRYPOINT is ["java"]
CMD ["-XX:MaxRAMPercentage=75.0", "-jar", "/app/app.jar"]
```

For Gradle, change only the build stage (for example, `FROM gradle:9-jdk25` and `gradle --no-daemon bootJar`).

### Go (`CGO_ENABLED=0`)

```dockerfile
# syntax=docker/dockerfile:1

FROM golang:1 AS builder
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /out/server ./cmd/server

# Use :alpine for Alpine
FROM ghcr.io/sa6uhi/distroless-images/static:latest
COPY --from=builder --chown=65532:65532 /out/server /server
EXPOSE 8080
ENTRYPOINT ["/server"]
```

---

## Verify Images

```bash
ID_ARGS=(--certificate-oidc-issuer "https://token.actions.githubusercontent.com"
         --certificate-identity-regexp "^https://github.com/sa6uhi/distroless-images/")
IMAGE=ghcr.io/sa6uhi/distroless-images/java:25

# Cosign signature
cosign verify "${ID_ARGS[@]}" "$IMAGE"

# SPDX SBOM attestation
cosign verify-attestation --type spdxjson "${ID_ARGS[@]}" "$IMAGE"

# SLSA build provenance
gh attestation verify "oci://$IMAGE" --repo sa6uhi/distroless-images
```

---

## Build Locally

```bash
make build-all && make test
```

Run `make help` to see all targets. Read [CONTRIBUTING.md](CONTRIBUTING.md) for the full workflow.

---

## Further Reading

- [Architecture Guide](docs/ARCHITECTURE.md): Layout, rootfs assembly, JRE build, and CI/CD.
- [Extending Guide](docs/EXTENDING.md): Java tiers, native library overlays, and JNI notes.
- [CONTRIBUTING.md](CONTRIBUTING.md) and [AGENTS.md](AGENTS.md): Contribution rules.
- [SECURITY.md](SECURITY.md): Vulnerability reporting.
- [Apache License 2.0](LICENSE)
