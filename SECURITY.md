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

`distroless-images` enforces runtime hardening, strict CI controls, and verifiable supply-chain provenance:

- **Minimal attack surface**: Final stages build `FROM scratch` without shells (`/bin/sh`, `/bin/ash`, `/bin/busybox`, `/bin/bash`), package managers (`apt-get`, `dpkg`, `apk`), or download tools (`curl`, `wget`).
- **Filesystem hardening**: Smoke tests verify zero SUID/SGID files and zero world-writable files outside `/tmp`.
- **Least privilege and PSS**: Images enforce `USER 65532:65532`. Java runtime tests pass under Kubernetes `restricted` Pod Security Standard flags (`--read-only`, `--cap-drop=ALL`, `--security-opt=no-new-privileges:true`).
- **Debian scanner metadata**: Debian images write per-package stanzas to `/var/lib/dpkg/status.d/<pkg>`. Smoke tests check `base-files`, `ca-certificates`, and `tzdata` entries.
- **Alpine scanner metadata**: Alpine images write a filtered `/lib/apk/db/installed` database with `/etc/alpine-release` and `/etc/os-release`. Smoke tests confirm `busybox` and `apk-tools` are absent.
- **Split PR and publish workflows**: `.github/workflows/pr.yml` (`PR Validation & Security Scans`) runs read-only PR checks with read-only cache (`cache-from`) and `PR Gate (All Checks)`. `.github/workflows/build-and-publish.yml` (`Build, Sign, and Release Images`) runs on trusted events only.
- **Dual CVE scans and tool checksums**: CI runs both Trivy and Grype image scans (`CRITICAL` gate) plus Trivy repo scans. Workflows verify SHA-256 checksums for downloaded CI tools.
- **Pull request hygiene**: CI runs `hadolint`, `shellcheck`, `actionlint`, `zizmor`, and policy enforcement. Branch protection on `main` requires `PR Gate (All Checks)`.
- **SHA-pinned CI dependencies**: Every GitHub Action pins a 40-character commit SHA. Dependabot groups weekly updates with a 7-day `cooldown`.
- **Runtime monitoring and audit**: Workflows configure `harden-runner` and OpenSSF Scorecard (`scorecard.yml`), which activate when the repository is public. Daily workflows refresh digests (`01:30 UTC`) and rebuild images (`03:00 UTC`).
- **Cryptographic provenance**: CI generates Buildx provenance, Cosign keyless signatures (`cosign verify`), Cosign SPDX SBOM attestations (`cosign verify-attestation --type spdxjson`), and GitHub SLSA Build Provenance (`gh attestation verify`, active when public).

See [AGENTS.md](AGENTS.md) for the full list of security and workflow invariants.

> **Note on Alpine `secfixes` vs. Debian CVE Tracker:**
> Debian's security tracker tracks both fixed and unfixed CVEs against `/var/lib/dpkg/status.d`. Alpine's `secfixes` feed primarily records CVEs fixed in Alpine package updates. Unpatched upstream CVEs without a `secfixes` entry usually do not appear when scanning `/lib/apk/db/installed`. Treat a zero-CVE Alpine scan as no missing Alpine fixes, not proof of zero unpatched upstream CVEs.

---

## Reporting a Vulnerability

Do not report security vulnerabilities in public GitHub issues.

Report vulnerabilities in Dockerfiles, scripts, CI workflows, or published images through private disclosure:

1. Open [GitHub Security Advisories](https://github.com/sa6uhi/distroless-images/security/advisories/new) and select **Report a vulnerability**.
2. Provide the affected image name, tag, and digest (`sha256:...`).
3. Include reproduction steps or scanner output (for example, a Trivy or Grype report).
4. Describe the potential impact and any suggested remediation.

### Response Timeline

- **Acknowledgment**: Within 48 hours of receipt.
- **Triage and assessment**: Within 5 business days.
- **Fix and disclosure**: We coordinate a fix, publish updated images promptly, and credit reporters on request.

If an upstream Debian, Alpine, or OpenJDK CVE has no patch yet, CI rebuilds affected images once upstream publishes a fix.
