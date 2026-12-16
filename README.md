# distroless-images

Minimal, non-root `FROM scratch` container images built from **Debian 13 (`trixie`)** and **Alpine 3.25 (`musl`)** with zero shells and zero package managers.

---

## Overview

Production containers rarely need shells, package managers, or download tools. Removing unused binaries reduces image size and limits the attack surface.

`distroless-images` copies only required files into `FROM scratch`:

- **`FROM scratch` final stage**: Only required shared libraries, CA certificates, timezone data, and minimal `/etc` files exist.
- **Non-root user (`65532:65532`)**: Every image runs as `nonroot` (`UID 65532`, `GID 65532`) with zero SUID/SGID files.
- **Zero shells and package managers**: Images exclude `/bin/sh`, `/bin/ash`, `/bin/busybox`, `/bin/bash`, `apk`, `apt-get`, `dpkg`, `curl`, and `wget`.
- **Kubernetes `restricted` PSS ready**: Smoke tests verify read-only root, dropped capabilities, and `no-new-privileges`.
- **Pinned upstream digests**: [`versions.json`](versions.json) pins base OS and JDK digests and receives daily update pull requests.
- **Scanner metadata**: Debian images include `/var/lib/dpkg/status.d` entries. Alpine images include a filtered `/lib/apk/db/installed` database.

Read the [Architecture Guide](docs/ARCHITECTURE.md) for layout and build internals.

---

## Available Images

All 10 images default to `USER 65532:65532` and publish under `ghcr.io/sa6uhi/distroless-images`.

- Use **`static`** for statically linked binaries (for example, Go with `CGO_ENABLED=0` or static Rust `musl` binaries).
- Use **`cc`** for dynamically linked binaries that require `libc`, `libgcc`, `libstdc++`, or `zlib` (for example, C, C++, dynamic Rust, or Go with `CGO_ENABLED=1`).
- Use **`java`** for Java 17, 21, or 25 LTS applications.

| Image Tag (GHCR) | OS Variant | Platforms | Dockerfile | Contents |
| :--- | :--- | :--- | :--- | :--- |
| `ghcr.io/sa6uhi/distroless-images/static:latest` (`debian`, `debian13`) | Debian 13 (`trixie`) | `linux/amd64`, `linux/arm64` | [`images/base/static/debian/Dockerfile`](images/base/static/debian/Dockerfile) | `ca-certificates`, `tzdata`, `/etc/{passwd,group,nsswitch.conf,os-release}`, `/tmp`, `/var/lib/dpkg/status.d` |
| `ghcr.io/sa6uhi/distroless-images/static:alpine` | Alpine 3.25 (`musl`) | `linux/amd64`, `linux/arm64` | [`images/base/static/alpine/Dockerfile`](images/base/static/alpine/Dockerfile) | `ca-certificates-bundle`, `tzdata`, `/etc/{passwd,group,alpine-release,os-release}`, `/tmp`, `/lib/apk/db/installed` |
| `ghcr.io/sa6uhi/distroless-images/cc:latest` (`debian`, `debian13`) | Debian 13 (`trixie`) | `linux/amd64`, `linux/arm64` | [`images/base/cc/debian/Dockerfile`](images/base/cc/debian/Dockerfile) | `static:latest`, `libc6` (`glibc`), `libgcc-s1`, `libstdc++6`, `zlib1g`, dynamic linker |
| `ghcr.io/sa6uhi/distroless-images/cc:alpine` | Alpine 3.25 (`musl`) | `linux/amd64`, `linux/arm64` | [`images/base/cc/alpine/Dockerfile`](images/base/cc/alpine/Dockerfile) | `static:alpine`, `musl`, `libgcc`, `libstdc++`, `zlib` |
| `ghcr.io/sa6uhi/distroless-images/java:25` (`latest`, `25-debian`, `25-debian13`) | Debian 13 (`trixie`) | `linux/amd64`, `linux/arm64` | [`images/java/debian/Dockerfile`](images/java/debian/Dockerfile) | `cc:latest`, custom `jlink` Temurin JRE 25 LTS (`JAVA_HOME=/opt/java/jre`) |
| `ghcr.io/sa6uhi/distroless-images/java:25-alpine` | Alpine 3.25 (`musl`) | `linux/amd64`, `linux/arm64` | [`images/java/alpine/Dockerfile`](images/java/alpine/Dockerfile) | `cc:alpine`, custom `jlink` Temurin JRE 25 LTS (`JAVA_HOME=/opt/java/jre`) |
| `ghcr.io/sa6uhi/distroless-images/java:21` (`21-debian`, `21-debian13`) | Debian 13 (`trixie`) | `linux/amd64`, `linux/arm64` | [`images/java/debian/Dockerfile`](images/java/debian/Dockerfile) | `cc:latest`, custom `jlink` Temurin JRE 21 LTS (`JAVA_HOME=/opt/java/jre`) |
| `ghcr.io/sa6uhi/distroless-images/java:21-alpine` | Alpine 3.25 (`musl`) | `linux/amd64`, `linux/arm64` | [`images/java/alpine/Dockerfile`](images/java/alpine/Dockerfile) | `cc:alpine`, custom `jlink` Temurin JRE 21 LTS (`JAVA_HOME=/opt/java/jre`) |
| `ghcr.io/sa6uhi/distroless-images/java:17` (`17-debian`, `17-debian13`) | Debian 13 (`trixie`) | `linux/amd64`, `linux/arm64` | [`images/java/debian/Dockerfile`](images/java/debian/Dockerfile) | `cc:latest`, custom `jlink` Temurin JRE 17 LTS (`JAVA_HOME=/opt/java/jre`) |
| `ghcr.io/sa6uhi/distroless-images/java:17-alpine` | Alpine 3.25 (`musl`) | `linux/amd64` only | [`images/java/alpine/Dockerfile`](images/java/alpine/Dockerfile) | `cc:alpine`, custom `jlink` Temurin JRE 17 LTS (`JAVA_HOME=/opt/java/jre`) |

> **Note (`java:17-alpine`):** Upstream `eclipse-temurin:17-jdk-alpine` supports `linux/amd64` only. All other Debian and Alpine images publish both `linux/amd64` and `linux/arm64`.

### Java Runtime Tiers (`minimal`, `extra`, `full`)

Every Java LTS version (`17`, `21`, `25`) publishes three non-root `FROM scratch` tiers for both Debian and Alpine:

- **Default (`java:25`, `java:25-alpine`)**: Minimal `cc` rootfs + Temurin `jlink` JRE for headless microservices and APIs.
- **`extra` (`java:25-extra`, `java:25-extra-alpine`)**: Adds `libfreetype`, `fontconfig` (prebuilt cache), DejaVu and Liberation fonts, and `libatomic` for OpenPDF, iText, Apache POI, JasperReports, and `ImageIO`.
- **`full` (`java:25-full`, `java:25-full-alpine`)**: Adds OpenSSL shared libraries (`libssl3`, `libcrypto3`) and `musl-locales` (Alpine) on top of `extra` for native TLS/JNI workloads.

Read the [Extending Guide](docs/EXTENDING.md) for tier details, multi-stage library overlays, and JNI `/tmp` (`noexec`) notes.

### Roadmap

Planned runtimes follow the multi-variant layout (`images/<runtime>/{debian,alpine}/Dockerfile`):

- `go`: Static and CGO Go runtime images (`base/static` and `base/cc`)
- `node`: Minimal Node.js LTS runtime images (`base/cc`)
- `python`: Minimal Python runtime images (`base/cc`)
- `rust`: Static and dynamically linked Rust runtime images (`base/static` and `base/cc`)

---

## Debian (`glibc`) vs. Alpine (`musl`)

Use **Debian (`glibc`)** by default for JVM services and dynamically linked applications. Use **Alpine (`musl`)** for static binaries (`static:alpine`) or workloads tested on `musl`.

| Factor | Debian 13 (`trixie` / `glibc`) | Alpine 3.25 (`musl`) |
| :--- | :--- | :--- |
| **Native and JNI libraries** | Works with prebuilt `glibc` libraries (Netty `epoll`, BoringSSL, RocksDB, Snappy, Zstd, gRPC). | Prebuilt `glibc` JNI libraries often fail without `musl` builds or recompilation. |
| **JVM allocator and threading** | Uses standard `glibc` allocator and thread stack sizes tuned for server JVMs. | `musl` `malloc` and smaller default thread stacks can degrade performance under high concurrency. |
| **Kubernetes DNS** | Uses standard `glibc` `ndots`, sequential search domains, and TCP fallback. | `musl` sends parallel DNS search queries and handles `ndots` differently in Kubernetes. |
| **Image size** | Small (`FROM scratch` with required `glibc` libraries and trimmed `jlink` JRE). | Smallest (`musl` C library has a smaller footprint than `glibc`). |
| **CVE scanning** | Debian Security Tracker tracks both fixed and unfixed CVEs in `/var/lib/dpkg/status.d`. | Alpine `secfixes` records fixed CVEs; unpatched upstream CVEs may not appear in scans. |

---

## Quickstarts

Use multi-stage builds for all applications. Keep Maven, Gradle, the Go compiler, full JDKs, and shells in the builder stage only. Keeping build tools out of runtime images reduces image size, removes build-tool CVEs, and limits post-compromise risk.

### Java 25 (Maven)

```dockerfile
# syntax=docker/dockerfile:1

# --- Build stage ---
FROM maven:3.9-eclipse-temurin-25 AS builder
WORKDIR /src

COPY pom.xml .
RUN mvn -B dependency:go-offline

COPY src src
RUN mvn -B package -DskipTests

# --- Runtime stage (distroless) ---
# Replace :25 with :25-alpine to use the Alpine (musl) variant
FROM ghcr.io/sa6uhi/distroless-images/java:25

WORKDIR /app
COPY --from=builder --chown=65532:65532 /src/target/app.jar /app/app.jar

EXPOSE 8080

# ENTRYPOINT is ["java"] and USER is 65532:65532
CMD ["-XX:MaxRAMPercentage=75.0", "-jar", "/app/app.jar"]
```

### Java 25 (Gradle)

```dockerfile
# syntax=docker/dockerfile:1

# --- Build stage ---
FROM gradle:9-jdk25 AS builder
WORKDIR /src

COPY build.gradle* settings.gradle* ./
RUN gradle --no-daemon dependencies

COPY src src
RUN gradle --no-daemon bootJar -x test

# --- Runtime stage (distroless) ---
FROM ghcr.io/sa6uhi/distroless-images/java:25

WORKDIR /app
COPY --from=builder --chown=65532:65532 /src/build/libs/app.jar /app/app.jar

EXPOSE 8080

# ENTRYPOINT is ["java"] and USER is 65532:65532
CMD ["-XX:MaxRAMPercentage=75.0", "-jar", "/app/app.jar"]
```

### Go Static Binary (`CGO_ENABLED=0`)

```dockerfile
# syntax=docker/dockerfile:1

# --- Build stage ---
FROM golang:1 AS builder
WORKDIR /src

COPY go.mod go.sum ./
RUN go mod download

COPY . .
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /out/server ./cmd/server

# --- Runtime stage (distroless) ---
# Replace :latest with :alpine to use the Alpine variant
FROM ghcr.io/sa6uhi/distroless-images/static:latest

COPY --from=builder --chown=65532:65532 /out/server /server

EXPOSE 8080

# USER is 65532:65532; always use JSON exec form because no shell exists
ENTRYPOINT ["/server"]
```

Use `:21`, `:21-alpine`, `:17`, or `:17-alpine` to target earlier Java LTS versions.

---

## Security and Supply-Chain Verification

- **Runtime hardening**: Images enforce `USER 65532:65532`, zero SUID/SGID files, and zero world-writable files outside `/tmp`. Java tests pass under `--read-only --cap-drop=ALL --security-opt=no-new-privileges:true`.
- **Split PR and publish workflows**: `.github/workflows/pr.yml` (`PR Validation & Security Scans`) runs read-only PR checks with read-only cache (`cache-from`). `.github/workflows/build-and-publish.yml` (`Build, Sign, and Release Images`) runs on trusted events only.
- **PR gates and dual CVE scans**: CI runs `hadolint`, `shellcheck`, `actionlint`, `zizmor`, policy checks, and SHA-256 verified CI tools. Images pass dual CVE scans with both Trivy and Grype.
- **Branch protection and SHA pinning**: Branch `main` requires `PR Gate (All Checks)`. Every action pins a 40-character commit SHA, with a 7-day Dependabot `cooldown`.
- **Runtime monitoring and audit**: Workflows include `harden-runner` and OpenSSF Scorecard (`scorecard.yml`), which activate when the repository is public.
- **Provenance and SBOMs**: CI generates Buildx provenance, Cosign keyless signatures, Cosign SPDX SBOM attestations, and GitHub SLSA Build Provenance (active when public).

Verify image signatures, SPDX SBOM attestations, and SLSA provenance before deployment:

```bash
# Verify Cosign keyless signature (Debian default and Alpine)
cosign verify \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  --certificate-identity-regexp "^https://github.com/sa6uhi/distroless-images/" \
  ghcr.io/sa6uhi/distroless-images/java:25

cosign verify \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  --certificate-identity-regexp "^https://github.com/sa6uhi/distroless-images/" \
  ghcr.io/sa6uhi/distroless-images/java:25-alpine

# Verify Cosign SPDX SBOM attestation
cosign verify-attestation \
  --type spdxjson \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  --certificate-identity-regexp "^https://github.com/sa6uhi/distroless-images/" \
  ghcr.io/sa6uhi/distroless-images/java:25

# Verify GitHub SLSA Build Provenance
gh attestation verify \
  oci://ghcr.io/sa6uhi/distroless-images/java:25 \
  --repo sa6uhi/distroless-images
```

---

## Local Build and Test

Run `Makefile` targets to build local `local/distroless/*` images and execute smoke tests:

```bash
# Build all 10 Debian and Alpine images and run all smoke tests
make build-all && make test

# Build all Alpine images (static:alpine, cc:alpine, java:{17,21,25}-alpine)
make build-alpine

# Build Java 25 Alpine only
make build-java-25-alpine
```

Run `./tests/smoke-test.sh` directly against any local image tag:

```bash
# Test Java images (config, zero forbidden binaries, Java runtime checks)
./tests/smoke-test.sh local/distroless/java:25 25
./tests/smoke-test.sh local/distroless/java:25-alpine 25

# Test base images (config and zero forbidden binaries)
./tests/smoke-test.sh local/distroless/static:latest
./tests/smoke-test.sh local/distroless/static:alpine
```

---

## Further Reading

- Agent and contributor rules: [AGENTS.md](AGENTS.md)
- Architecture and CI/CD details: [Architecture Guide](docs/ARCHITECTURE.md)
- Java tiers and custom overlays: [Extending Guide](docs/EXTENDING.md)
- Contribution rules: [CONTRIBUTING.md](CONTRIBUTING.md)
- Vulnerability reporting: [SECURITY.md](SECURITY.md)
- License: [Apache License 2.0](LICENSE)
