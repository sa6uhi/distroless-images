# distroless-images

Transparent, auditable, non-root `FROM scratch` distroless container base images built from **Debian 13 (`trixie`)** (`glibc`) with pinned versions, zero shells, and zero package managers.

---

## Why This Project Exists

Production containers rarely need `bash`, `apt-get`, `dpkg`, `curl`, or a full Linux userspace. Shipping them inflates image sizes, expands the CVE surface, and gives attackers ready-made living-off-the-land tools if an application is ever compromised.

`distroless-images` provides a clean, open-source set of minimal runtime images where **every file copied into `FROM scratch` is explicit and auditable**:

- **`FROM scratch` final stage**: No hidden base layers—only the exact runtime libraries, CA certificates, timezone data, and minimal `/etc` files required.
- **Non-root by default (`65532:65532`)**: Every image runs as unprivileged user `nonroot` (`UID 65532`, `GID 65532`).
- **Zero shell & zero package manager**: No `/bin/sh`, `/bin/bash`, `apt-get`, `dpkg`, `curl`, or `wget`.
- **Pinned versions**: Upstream runtimes and base digests are explicitly pinned and refreshed via automated PRs.
- **Scanner-friendly**: Preserves `/var/lib/dpkg/status.d` metadata so Trivy, Grype, and Syft report accurate vulnerability and SBOM results.

---

## Available Images

All images are assembled from **Debian 13 (`trixie`)** packages and run as non-root `65532:65532`.

| Image | Dockerfile | Contents | Default User | Status |
| :--- | :--- | :--- | :--- | :--- |
| `base/static` | [`images/base/static/Dockerfile`](images/base/static/Dockerfile) | Debian 13 (`trixie`) `ca-certificates`, `tzdata`, `/etc/passwd`, `/etc/group`, `/tmp` | `65532:65532` | Available |
| `base/cc` | [`images/base/cc/Dockerfile`](images/base/cc/Dockerfile) | `base/static` + Debian 13 (`trixie`) `glibc`, `libgcc`, `libstdc++`, `zlib` | `65532:65532` | Available |
| `java:17` (LTS) | [`images/java/Dockerfile`](images/java/Dockerfile) | `base/cc` + custom `jlink` Eclipse Temurin JRE 17 (`JAVA_HOME=/opt/java/jre`) | `65532:65532` | Available |
| `java:21` (LTS) | [`images/java/Dockerfile`](images/java/Dockerfile) | `base/cc` + custom `jlink` Eclipse Temurin JRE 21 (`JAVA_HOME=/opt/java/jre`) | `65532:65532` | Available |
| `java:25` (LTS) | [`images/java/Dockerfile`](images/java/Dockerfile) | `base/cc` + custom `jlink` Eclipse Temurin JRE 25 (`JAVA_HOME=/opt/java/jre`) | `65532:65532` | Available |

### Roadmap

- `go` — Static Go runtime image (built on `base/static`)
- `node` — Minimal Node.js LTS runtime (built on `base/cc`)
- `python` — Minimal Python runtime (built on `base/cc`)
- `rust` — Static & `glibc` Rust runtime images (built on `base/static` and `base/cc`)

---

## Why Debian 13 (`trixie` / `glibc`) Over Alpine (`musl`) for Java?

While Alpine Linux is popular for small containers, **`glibc` (Debian 13 `trixie`) is strongly preferred for production JVM workloads**:

1. **Official JVM & JNI compatibility**: OpenJDK / Eclipse Temurin is primarily developed, tested, and tuned against `glibc`. Native libraries (Netty epoll, RocksDB, Snappy, Zstd, gRPC, Protobuf, AWS CRT) ship prebuilt `glibc` binaries that frequently fail or require recompilation on `musl`.
2. **Allocator & threading performance**: `musl`'s `malloc` and smaller default thread stack sizes have historically caused subtle performance regressions and `StackOverflowError` / segfault issues under high-concurrency JVM workloads.
3. **DNS resolver behavior**: `musl` differs from `glibc` in `ndots`, search-domain handling, and TCP fallback, which can cause unexpected DNS latency or failures in Kubernetes clusters.
4. **Minimal size without `musl`**: Because we build `FROM scratch` and copy only the exact `glibc` shared libraries and a trimmed `jlink` JRE, we achieve Alpine-class image sizes without sacrificing `glibc` compatibility.

---

## Quickstart

Use a **multi-stage `Dockerfile`** to compile and package your fat JAR in an official Maven or Gradle builder image, then copy **only the resulting JAR** into our distroless Java 25 runtime image.

> **Why aren't Maven or Gradle included in our distroless images?**
> Build tools (Maven, Gradle, `javac`, full JDKs, shells, and dependency downloaders) belong strictly in the **build stage**, never in a production runtime image. Shipping them in production bloats image size by hundreds of megabytes, pulls in unnecessary CVEs from build plugins and transitive tools, and gives an attacker compilers, shells, and network fetchers if the container is compromised. Multi-stage builds give you full build ergonomics at compile time and a tiny, locked-down runtime at deploy time.

### Maven (Multi-Stage)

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
FROM ghcr.io/<owner>/distroless-images/java:25

WORKDIR /app
COPY --from=builder --chown=65532:65532 /src/target/app.jar /app/app.jar

EXPOSE 8080

# ENTRYPOINT is already ["java"] and USER is 65532:65532
CMD ["-XX:MaxRAMPercentage=75.0", "-jar", "/app/app.jar"]
```

### Gradle (Multi-Stage)

```dockerfile
# syntax=docker/dockerfile:1

# --- Build stage ---
FROM gradle:8-jdk25 AS builder
WORKDIR /src

COPY build.gradle* settings.gradle* ./
RUN gradle --no-daemon dependencies

COPY src src
RUN gradle --no-daemon bootJar -x test

# --- Runtime stage (distroless) ---
FROM ghcr.io/<owner>/distroless-images/java:25

WORKDIR /app
COPY --from=builder --chown=65532:65532 /src/build/libs/app.jar /app/app.jar

EXPOSE 8080

# ENTRYPOINT is already ["java"] and USER is 65532:65532
CMD ["-XX:MaxRAMPercentage=75.0", "-jar", "/app/app.jar"]
```

> **Note:** Replace `<owner>` with the repository owner or your own registry namespace if self-hosting (or swap `:25` for `:21` or `:17` to match your target LTS release). Because the image has no shell, always use the JSON exec form for `CMD` / `ENTRYPOINT`.

---

## Security & Supply Chain Guarantees

- **Non-root execution**: Hardcoded `USER 65532:65532` (`nonroot:nonroot`). Root filesystem `/` is not writable by the runtime user; `/tmp` is writable for temporary files.
- **Accurate vulnerability scanning**: Package metadata is preserved in `/var/lib/dpkg/status.d` so scanners like **Trivy**, **Grype**, and **Syft** accurately identify every Debian 13 (`trixie`) package version included in the image.
- **Nightly rebuilds**: Images are rebuilt nightly to pick up upstream Debian 13 (`trixie`) security patches quickly.
- **Automated dependency updates**: Upstream JDK and base image updates are tracked and proposed via automated pull requests.
- **Keyless signing with Cosign**: Published images are signed via Sigstore Cosign keyless OIDC signing tied to GitHub Actions provenance.
- **SPDX SBOMs**: Every published image includes an attached SPDX Software Bill of Materials (SBOM) for full supply-chain visibility.

---

## Verifying Image Signatures

Verify published images with [Cosign](https://docs.sigstore.dev/cosign/system_config/installation/) before deploying:

```bash
cosign verify \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  --certificate-identity-regexp "^https://github.com/<owner>/distroless-images/" \
  ghcr.io/<owner>/distroless-images/java:25
```

---

## Local Build & Test

Build and run the full smoke test suite locally using the `Makefile`:

```bash
# Build Java 25 distroless image and run smoke tests (also supports java-21 and java-17)
make build-java-25 && make test
```

You can also invoke the smoke test runner directly against any locally built image:

```bash
# Test a Java image (inspect config, verify no shells/pkg managers, run Java runtime checks)
./tests/smoke-test.sh local/distroless/java:25 25

# Test a base image (inspect config & verify no shells/pkg managers)
./tests/smoke-test.sh local/distroless/static:latest
```

---

## Contributing & Security

- Found a security issue? Please review [SECURITY.md](SECURITY.md) for private disclosure instructions.
- Want to contribute a new runtime or improvement? See [CONTRIBUTING.md](CONTRIBUTING.md).
- Licensed under the [Apache License 2.0](LICENSE).
