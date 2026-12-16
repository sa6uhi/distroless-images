# Architecture Guide

This guide explains the repository layout, rootfs assembly, JRE build process, platform matrix, tagging policy, and CI/CD workflows for `distroless-images`. See [AGENTS.md](../AGENTS.md) for mandatory contributor rules.

---

## Repository Layout

The repository organizes images by runtime first and OS variant second:

```text
distroless-images/
├── images/
│   ├── base/
│   │   ├── static/
│   │   │   ├── debian/Dockerfile      # Debian 13 (trixie) static base -> FROM scratch
│   │   │   └── alpine/Dockerfile      # Alpine 3.25 (musl) static base -> FROM scratch
│   │   └── cc/
│   │       ├── debian/Dockerfile      # Debian 13 (trixie) glibc/libstdc++ -> FROM scratch
│   │       └── alpine/Dockerfile      # Alpine 3.25 (musl) musl/libstdc++ -> FROM scratch
│   └── java/
│       ├── debian/Dockerfile          # Temurin jlink JRE + Debian cc rootfs
│       └── alpine/Dockerfile          # Temurin jlink JRE + Alpine cc rootfs
├── scripts/
│   ├── extract-deb-libs.sh            # Debian rootfs and /var/lib/dpkg/status.d builder
│   ├── extract-apk-libs.sh            # Alpine rootfs and filtered /lib/apk/db/installed builder
│   ├── build-jre.sh                   # POSIX sh jlink JRE builder (Java 17/21/25)
│   └── update-versions.sh             # Upstream digest resolver for versions.json
├── tests/
│   ├── smoke-test.sh                  # 5-stage security, scanner DB, and PSS runtime tests
│   └── java/SmokeTest.java            # Offline Java, UID, filesystem, tzdata, and CA checks
├── docs/
│   └── ARCHITECTURE.md
├── AGENTS.md                          # Agent and contributor invariants
├── versions.json                      # Pinned upstream base and runtime image digests
├── Makefile                           # Local build and test targets
└── .github/
    ├── dependabot.yml                 # Weekly grouped GitHub Actions updates (7-day cooldown)
    └── workflows/
        ├── auto-update.yml            # Daily digest update PR workflow (01:30 UTC)
        ├── build-and-publish.yml      # Trusted build, sign, and release workflow
        ├── pr.yml                     # Untrusted read-only PR validation and security scans
        └── scorecard.yml              # OpenSSF Scorecard security audit
```

### Adding Future Runtimes

Runtime-first grouping (`images/<runtime>/<variant>/Dockerfile`) keeps OS variants of one runtime together. Shared build scripts stay centralized in `scripts/`.

To add a future runtime (`go`, `node`, `python`, or `rust`):

1. Create `images/<runtime>/debian/Dockerfile` and `images/<runtime>/alpine/Dockerfile`.
2. Add upstream image and digest entries under `.runtimes.<runtime>` in `versions.json`.

`scripts/update-versions.sh` uses `jq` path discovery to find every `{image, digest}` object in `versions.json`. New runtimes plug into `.runtimes.<runtime>` and `images/<runtime>/<variant>/Dockerfile` without modifying `scripts/update-versions.sh` or existing workflow jobs.

---

## Rootfs Assembly and Scanner Metadata

Each Dockerfile assembles an explicit `/rootfs` directory in a builder stage. The script verifies that `/rootfs` contains no shells or package managers. The final stage copies `/rootfs` into `FROM scratch`.

Every image sets `USER 65532:65532` (`nonroot:nonroot`). Each rootfs provides `/home/nonroot`, writable `/tmp` (`1777`), `/etc/passwd`, and `/etc/group`.

### Debian 13 (`trixie` / `glibc`): `scripts/extract-deb-libs.sh`

`scripts/extract-deb-libs.sh` builds Debian rootfs trees for `--mode static` and `--mode cc`:

- **Multiarch resolution**: Detects the target architecture triple with `dpkg-architecture -qDEB_HOST_MULTIARCH` (or a `dpkg --print-architecture` map fallback).
- **UsrMerge layout**: Creates `/lib -> usr/lib` (and `/lib64 -> usr/lib64` when present). It normalizes `/lib*` paths to `/usr/lib*` and copies symlink targets.
- **Profiles**: `--mode static` copies `base-files`, `ca-certificates`, `tzdata`, and `/etc/nsswitch.conf`. `--mode cc` adds `libc6`, `libgcc-s1`, `libstdc++6`, `zlib1g`, the dynamic linker, and `/etc/ld.so.cache`.
- **Scanner metadata**: Writes `dpkg-query -s` stanzas into `/var/lib/dpkg/status.d/<pkg>` and copies `/etc/os-release`. Trivy, Grype, and Syft read this metadata without `dpkg` in the image.

### Alpine 3.25 (`musl`): `scripts/extract-apk-libs.sh`

`scripts/extract-apk-libs.sh` runs under POSIX `sh` for `--mode static` and `--mode cc`:

- **Packages**: `--mode static` copies `alpine-release`, `ca-certificates-bundle`, and `tzdata`. `--mode cc` adds `musl`, `libgcc`, `libstdc++`, and `zlib` shared libraries plus the `musl` dynamic loader.
- **OS files**: Preserves `/etc/alpine-release`, `/etc/os-release`, and `/usr/lib/os-release`. It omits `glibc`-only `/etc/nsswitch.conf`.
- **Filtered APK database**: Writes `/lib/apk/db/installed` with stanzas only for packages actually shipped in `/rootfs`. It excludes `busybox` and `apk-tools` so scanners do not report removed tools.

### CVE Scanner Caveat: Alpine `secfixes` vs. Debian CVE Tracker

Debian and Alpine publish vulnerability data differently:

- **Debian Security Tracker** tracks both fixed and unfixed CVEs against package versions in `/var/lib/dpkg/status.d`. Scanners report known unpatched vulnerabilities in Debian images.
- **Alpine `secfixes`** primarily records CVEs that have fixed Alpine packages. Unpatched upstream CVEs without a `secfixes` entry usually do not appear in scans of `/lib/apk/db/installed`.

A zero-finding Alpine scan means no unapplied Alpine security fixes exist in `secfixes`. It does not guarantee zero unpatched upstream CVEs.

---

## Shared JRE Builder (`scripts/build-jre.sh`)

`images/java/debian/Dockerfile` and `images/java/alpine/Dockerfile` share `scripts/build-jre.sh`. The script uses POSIX `sh` so it runs on Debian `dash` and Alpine `ash`.

- **Java 17 and Java 21 (`jmods`)**: When `${JAVA_HOME}/jmods` exists, `build-jre.sh` passes `--module-path "${JAVA_HOME}/jmods"` to `jlink`.
- **Java 25 (JEP 493)**: When `${JAVA_HOME}/jmods` does not exist, `build-jre.sh` runs `jlink` directly against packaged runtime modules (JEP 493).
- **Compression and stripping**: The script sets `--compress=2` for Java 17 and `--compress=zip-6` for Java 21 and 25. It passes `--strip-debug`, `--no-man-pages`, and `--no-header-files`.
- **Module filtering**: When `JLINK_MODULES` is `ALL-MODULE-PATH`, it runs `java --list-modules` and excludes JDK dev tools: `jdk.jlink`, `jdk.jpackage`, `jdk.javadoc`, `jdk.jshell`, `jdk.compiler`, `jdk.jdeps`, `jdk.jartool`, `jdk.editpad`, and `jdk.jconsole`. It also preserves `/opt/java/jre/release`.

---

## Multi-Arch and Tagging Policy

### Supported Platforms

Nine of the ten images build and publish multi-arch OCI manifests for `linux/amd64,linux/arm64`:

- `static:latest`, `static:alpine`
- `cc:latest`, `cc:alpine`
- `java:25`, `java:25-alpine`, `java:21`, `java:21-alpine`, `java:17`

`java:17-alpine` builds for `linux/amd64` only. Upstream `eclipse-temurin:17-jdk-alpine` publishes `linux/amd64` only and provides no `linux/arm64` build.

### GHCR Tagging Conventions

CI publishes all images under `ghcr.io/<owner>/distroless-images/<image>`:

- **Debian (`glibc`) is the default**: `static:latest` (`debian`, `debian13`), `cc:latest` (`debian`, `debian13`), `java:latest` (`debian`, `debian13`), `java:25` (`25-debian`, `25-debian13`), `java:21` (`21-debian`, `21-debian13`), and `java:17` (`17-debian`, `17-debian13`).
- **Alpine (`musl`) uses `alpine` tags**: `static:alpine`, `cc:alpine`, `java:25-alpine` (`alpine`), `java:21-alpine`, and `java:17-alpine`.
- **Java runtime tiers (`extra`, `full`)**: Each Java LTS version also publishes `-extra` (fonts, `libfreetype`, `fontconfig`, `libatomic`) and `-full` (`extra` + OpenSSL `libssl3`/`libcrypto3`, plus `musl-locales` on Alpine) tags for both Debian and Alpine. See [Extending Guide](EXTENDING.md).
- **Immutable tags**: Published builds also push date-stamped and commit-SHA tags alongside OCI digests.

### CI/CD Automation Loops

Four automated loops enforce security gates, updates, provenance, and continuous auditing:

1. **Untrusted PR validation (`.github/workflows/pr.yml`, `PR Validation & Security Scans`)**: Runs with `contents: read` only and read-only GHCR registry cache (`cache-from`, no `cache-to`). A `detect-changes` job selects only affected lint jobs and images from the canonical matrix in `build-and-publish.yml`, while always running policy and repository secret scans. Builds affected images for `linux/amd64`, runs `./tests/smoke-test.sh`, and runs dual CVE scans (Trivy and Grype). Exposes `PR Gate (All Checks)`, which `main` branch protection requires.
2. **Daily digest updates (`01:30 UTC`) and Dependabot (`.github/workflows/auto-update.yml`, `.github/dependabot.yml`)**: `update-versions.sh` refreshes upstream base and JDK digests daily and opens a PR using `AUTO_UPDATE_TOKEN` (when configured) so PR checks run automatically. Dependabot groups GitHub Actions SHA updates weekly (`Monday 04:00 UTC`) with a 7-day `cooldown`.
3. **Trusted build, sign, and release (`.github/workflows/build-and-publish.yml`, `Build, Sign, and Release Images`)**: Runs only on `main` (ignoring docs-only and non-build workflow changes), `v*` tags, `schedule` (`03:00 UTC`), and `workflow_dispatch`.
   - **Build, test, and dual scan**: Builds target architectures using GHCR registry cache (`buildcache:<name>`, or `no-cache` on `schedule` runs to fetch OS package fixes), pulls each digest for `./tests/smoke-test.sh`, and runs both Trivy and Grype CVE scans.
   - **Provenance and signing**: Generates SPDX SBOMs, signs with Cosign OIDC, attaches Cosign SPDX SBOM attestations, and attaches GitHub SLSA Build Provenance (active when public).
   - **Releases**: Publishes GitHub Releases with `sbom-*.spdx.json` files on `main`, scheduled rebuilds, `v*` tags, and manual runs.
4. **Supply-chain controls and audit (`.github/workflows/scorecard.yml`, `harden-runner`)**: Workflows verify SHA-256 checksums for downloaded CI tools and configure `harden-runner` and OpenSSF Scorecard (both active when public, weekly on `Monday 05:15 UTC` and on pushes to `main`).

### Runtime Hardening Suite (`tests/smoke-test.sh`)

`tests/smoke-test.sh` enforces five verification stages on every image:

1. **Image configuration and OCI labels**: Verifies `USER 65532:65532`, reports size, and requires `title`, `licenses`, and `source` OCI labels.
2. **Filesystem hardening and scanner metadata**: Exports the rootfs via `docker create --entrypoint /bin/true`. It verifies zero SUID/SGID files, zero world-writable entries outside `/tmp`, valid Debian or Alpine metadata without `busybox` or `apk-tools`, and profile-scoped native libraries (`minimal`, `extra`, or `full`).
3. **Forbidden binary exclusion**: Verifies that 10 shells, package managers, and fetchers cannot execute inside the container.
4. **Kubernetes `restricted` PSS runtime test**: Compiles and executes `SmokeTest.java` with `--read-only`, `--tmpfs /tmp:rw,noexec,nosuid,size=64m`, `--cap-drop=ALL`, and `--security-opt=no-new-privileges:true`. Font and headless AWT rendering tests run only for `extra` and `full` Java images.
5. **Summary**: Reports pass or fail status for CI gates.

