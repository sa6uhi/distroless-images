# Security Policy

## Supported Images

We maintain and publish nightly security rebuilds for 10 image tracks across **Debian 13 (`trixie`)** and **Alpine 3.25 (`musl`)**:

| Image | Base OS | Platforms | Supported |
| :--- | :--- | :--- | :--- |
| `static:latest` | Debian 13 (`trixie`) | `linux/amd64`, `linux/arm64` | Yes |
| `static:alpine` | Alpine 3.25 (`musl`) | `linux/amd64`, `linux/arm64` | Yes |
| `cc:latest` | Debian 13 (`trixie`) | `linux/amd64`, `linux/arm64` | Yes |
| `cc:alpine` | Alpine 3.25 (`musl`) | `linux/amd64`, `linux/arm64` | Yes |
| `java:25` (LTS) | Debian 13 (`trixie`) | `linux/amd64`, `linux/arm64` | Yes |
| `java:25-alpine` (LTS) | Alpine 3.25 (`musl`) | `linux/amd64`, `linux/arm64` | Yes |
| `java:21` (LTS) | Debian 13 (`trixie`) | `linux/amd64`, `linux/arm64` | Yes |
| `java:21-alpine` (LTS) | Alpine 3.25 (`musl`) | `linux/amd64`, `linux/arm64` | Yes |
| `java:17` (LTS) | Debian 13 (`trixie`) | `linux/amd64`, `linux/arm64` | Yes |
| `java:17-alpine` (LTS) | Alpine 3.25 (`musl`) | `linux/amd64` only | Yes |

Older non-LTS tags and unmaintained branches do not receive security updates.

---

## Security Architecture

`distroless-images` enforces minimal runtime contents and verifiable supply-chain metadata:

- **Minimal attack surface**: Final stages build `FROM scratch` without shells (`/bin/sh`, `/bin/ash`, `/bin/busybox`, `/bin/bash`), package managers (`apt-get`, `dpkg`, `apk`), or download tools (`curl`, `wget`).
- **Least privilege**: All images enforce `USER 65532:65532` (`nonroot:nonroot`).
- **Debian scanner metadata**: Debian images write per-package stanzas to `/var/lib/dpkg/status.d/<pkg>`. Trivy, Grype, and Syft read this directory without `dpkg` present.
- **Alpine scanner metadata**: Alpine images write a filtered `/lib/apk/db/installed` database alongside `/etc/alpine-release` and `/etc/os-release`. The filtered database contains only actually shipped packages and never lists `busybox` or `apk-tools`.
- **Automated patching**: Nightly rebuilds (`03:00 UTC`) pull upstream Debian and Alpine package fixes. Daily pull requests (`01:30 UTC`) refresh pinned digests in `versions.json`.
- **Cryptographic provenance**: CI signs published digests with Sigstore Cosign keyless OIDC and attaches SPDX SBOMs (`sbom-*.spdx.json`).

> **Note on Alpine `secfixes` vs. Debian CVE Tracker:**
> Debian's security tracker tracks both fixed and unfixed CVEs against `/var/lib/dpkg/status.d`. Alpine's `secfixes` feed primarily records CVEs fixed in Alpine package updates. Unpatched upstream CVEs without a `secfixes` entry usually do not appear when scanning `/lib/apk/db/installed`. Treat a zero-CVE Alpine scan as no missing Alpine fixes, not proof of zero unpatched upstream CVEs.

---

## Reporting a Vulnerability

Do not report security vulnerabilities in public GitHub issues.

Report vulnerabilities in Dockerfiles, scripts, CI workflows, or published images through private disclosure:

1. Open **GitHub Security Advisories** under the repository **Security** tab and select **Report a vulnerability**.
2. Provide the affected image name, tag, and digest (`sha256:...`).
3. Include reproduction steps or scanner output (for example, a Trivy or Grype report).
4. Describe the potential impact and any suggested remediation.

### Response Timeline

- **Acknowledgment**: Within 48 hours of receipt.
- **Triage and assessment**: Within 5 business days.
- **Fix and disclosure**: We coordinate a fix, publish updated images promptly, and credit reporters on request.

If an upstream Debian, Alpine, or OpenJDK CVE has no patch yet, CI rebuilds affected images once upstream publishes a fix.
