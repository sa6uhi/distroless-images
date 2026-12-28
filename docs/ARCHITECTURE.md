# Architecture Guide

This guide explains how the repository builds, tests, and publishes images. [AGENTS.md](../AGENTS.md) lists the mandatory rules.

---

## Repository Layout

```text
distroless-images/
├── images/
│   ├── base/static/{debian,alpine}/Dockerfile   # CA certificates, tzdata, /etc files
│   ├── base/cc/{debian,alpine}/Dockerfile       # static + libc, libgcc, libstdc++, zlib
│   └── java/{debian,alpine}/Dockerfile          # cc + jlink Temurin JRE (all tiers)
├── scripts/
│   ├── extract-deb-libs.sh    # Debian rootfs and /var/lib/dpkg/status.d
│   ├── extract-apk-libs.sh    # Alpine rootfs and filtered /lib/apk/db/installed
│   ├── build-jre.sh           # POSIX sh jlink JRE builder
│   └── update-versions.sh     # Upstream digest resolver for versions.json
├── tests/
│   ├── smoke-test.sh          # Security, scanner metadata, and runtime tests
│   └── java/SmokeTest.java    # Offline Java runtime checks
├── versions.json              # Pinned upstream image digests
├── Makefile                   # Local build and test targets
└── .github/
    ├── dependabot.yml         # Weekly grouped action updates (7-day cooldown)
    └── workflows/
        ├── pr.yml                 # Untrusted, read-only PR checks
        ├── build-and-publish.yml  # Trusted build, sign, and release
        ├── auto-update.yml        # Daily digest update PRs
        └── scorecard.yml          # OpenSSF Scorecard
```

New runtimes use `images/<runtime>/{debian,alpine}/Dockerfile` and a `.runtimes.<runtime>` entry in `versions.json`. `scripts/update-versions.sh` finds every `{image, digest}` object in `versions.json`, so new entries need no script changes. [CONTRIBUTING.md](../CONTRIBUTING.md) lists the steps.

---

## Rootfs Assembly

Each Dockerfile builds an explicit `/rootfs` directory in a builder stage. The build fails if `/rootfs` contains a shell or a package manager. The final stage copies `/rootfs` into `FROM scratch`.

Each rootfs contains `/etc/passwd`, `/etc/group`, `/home/nonroot`, and `/tmp` (mode `1777`).

### Debian: `scripts/extract-deb-libs.sh`

- **`--mode static`**: Copies `base-files`, `ca-certificates`, `tzdata`, and `/etc/nsswitch.conf`.
- **`--mode cc`**: Adds `libc6`, `libgcc-s1`, `libstdc++6`, `zlib1g`, the dynamic linker, and `/etc/ld.so.cache`.
- **Layout**: Detects the multiarch triple with `dpkg-architecture`. Creates the UsrMerge links (`/lib -> usr/lib`, and `/lib64` when present).
- **Scanner metadata**: Writes `dpkg-query -s` output to `/var/lib/dpkg/status.d/<pkg>` and copies `/etc/os-release`.

### Alpine: `scripts/extract-apk-libs.sh`

The script runs under POSIX `sh` (BusyBox `ash`).

- **`--mode static`**: Copies `alpine-release`, `ca-certificates-bundle`, and `tzdata`.
- **`--mode cc`**: Adds `musl`, `libgcc`, `libstdc++`, `zlib`, and the `musl` dynamic loader.
- **Scanner metadata**: Writes `/lib/apk/db/installed` with entries only for shipped packages. It excludes `busybox` and `apk-tools`, so scanners do not report removed tools.

Both scripts accept `--profile minimal|extra|full` for the Java tiers. Both also accept repeatable `--extra-pkg <pkg>` flags for custom builds.

### CVE Data: Alpine `secfixes` and Debian Tracker

The Debian Security Tracker records fixed and unfixed CVEs, so scans of Debian images show known unpatched CVEs. Alpine `secfixes` records mainly fixed CVEs. A clean Alpine scan means that no known Alpine fix is missing. It does not prove that zero unpatched upstream CVEs exist.

---

## JRE Builder: `scripts/build-jre.sh`

Both Java Dockerfiles use this POSIX `sh` script.

- **Java 17 and 21**: Pass `--module-path "${JAVA_HOME}/jmods"` to `jlink`.
- **Java 25**: The JDK has no `jmods` directory (JEP 493), so `jlink` uses the runtime modules.
- **Size**: Uses `--compress=2` (Java 17) or `--compress=zip-6` (Java 21 and 25), plus `--strip-debug`, `--no-man-pages`, and `--no-header-files`.
- **Modules**: For `ALL-MODULE-PATH`, the script removes JDK development tools (`jdk.compiler`, `jdk.jlink`, `jdk.jshell`, and others). It keeps `/opt/java/jre/release`.

---

## Platforms and Tags

The build matrix in `build-and-publish.yml` sets `platforms` for each image. All images build for `linux/amd64,linux/arm64`, except the Java 17 Alpine images (`linux/amd64` only). Upstream `eclipse-temurin:17-jdk-alpine` has no `arm64` build.

`docker/metadata-action` creates the tags from the matrix fields `variant`, `version`, `profile`, `is_latest`, and `is_variant_latest`. The [README](../README.md#tags) describes the tag scheme.

---

## CI/CD Workflows

1. **PR checks (`pr.yml`)**: Run with `contents: read` and a read-only registry cache. A `detect-changes` job selects the lint jobs and images that a PR affects. Policy checks and the Trivy repository scan always run. Affected images build for `linux/amd64`, then run smoke tests, Trivy, and Grype. Branch protection on `main` requires `PR Gate (All Checks)`.
2. **Updates (`auto-update.yml`, `dependabot.yml`)**: `update-versions.sh` refreshes digests daily at `01:30 UTC` and opens a PR. With `AUTO_UPDATE_TOKEN` set, PR checks start automatically. Dependabot opens one grouped action update PR each Monday.
3. **Build and release (`build-and-publish.yml`)**: Runs on pushes to `main`, `v*` tags, a daily schedule (`03:00 UTC`), and manual runs. Scheduled runs skip the build cache to get new OS packages. Each image is built, pushed, smoke tested, scanned with Trivy and Grype, signed with Cosign, and attested (SPDX SBOM and SLSA provenance). The release job publishes a GitHub Release with the tags, digests, and SBOMs.
4. **Audit (`scorecard.yml`)**: OpenSSF Scorecard runs weekly and on pushes to `main`. Scorecard, `harden-runner`, and SLSA provenance run only when the repository is public.

---

## Smoke Tests: `tests/smoke-test.sh`

1. **Configuration**: Checks `USER 65532:65532` and the `title`, `licenses`, and `source` OCI labels.
2. **Filesystem**: Checks for zero SUID/SGID files and zero world-writable files outside `/tmp`. Checks the scanner metadata and the native libraries of the Java tier.
3. **Forbidden binaries**: Checks that no shell, package manager, or downloader can run.
4. **Runtime (Java)**: Runs `SmokeTest.java` with Kubernetes `restricted` flags (`--read-only`, `--tmpfs /tmp:rw,noexec,nosuid`, `--cap-drop=ALL`, `--security-opt=no-new-privileges:true`). The `extra` and `full` tiers also test fonts and headless AWT.
5. **Summary**: Reports the result for CI.
