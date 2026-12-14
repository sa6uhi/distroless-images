# Security Policy

## Supported Images

We actively maintain and publish nightly security rebuilds based on **Debian 13 (`trixie`)** for the following image tracks:

| Image | Base | Supported |
| :--- | :--- | :--- |
| `base/static` | Debian 13 (`trixie`) | Yes |
| `base/cc` | Debian 13 (`trixie`) | Yes |
| `java:25` (LTS) | Debian 13 (`trixie`) | Yes |
| `java:21` (LTS) | Debian 13 (`trixie`) | Yes |
| `java:17` (LTS) | Debian 13 (`trixie`) | Yes |

Older non-LTS tags or unmaintained branches do not receive security updates.

---

## Security Architecture

`distroless-images` is designed around defense-in-depth and supply-chain transparency:

- **Minimal attack surface**: Final stages are built `FROM scratch` with no shell (`/bin/sh`, `/bin/bash`), no package manager (`apt-get`, `dpkg`), and no network download utilities (`curl`, `wget`).
- **Least privilege**: All images default to non-root `USER 65532:65532`.
- **Accurate CVE reporting**: Debian 13 (`trixie`) package metadata is preserved in `/var/lib/dpkg/status.d` so vulnerability scanners (Trivy, Grype, Syft) detect installed shared libraries accurately without false negatives.
- **Automated patching**: Nightly rebuilds incorporate Debian 13 (`trixie`) security updates, and automated PRs keep pinned base digests and JDK versions current.
- **Cryptographic provenance**: Published images are signed with Sigstore Cosign (keyless OIDC) and accompanied by SPDX SBOMs.

---

## Reporting a Vulnerability

**Please do not report security vulnerabilities through public GitHub issues.**

If you discover a security vulnerability in our Dockerfiles, build scripts, CI workflows, or published images:

1. Use **GitHub Security Advisories** ("Report a vulnerability" under the repository's **Security** tab) to submit a private report.
2. Include as much detail as possible:
   - Affected image name, tag, and digest (`sha256:...`)
   - Steps to reproduce or scanner output (e.g., Trivy/Grype report)
   - Potential impact and any suggested remediation

### Response Timeline

- **Acknowledgment**: Within 48 hours of receipt.
- **Triage & Assessment**: Within 5 business days.
- **Fix & Disclosure**: We will coordinate a fix and release updated images promptly, and credit reporters in the advisory if desired.

> **Upstream CVEs**: If a CVE originates in an upstream Debian library or OpenJDK release that does not yet have a patched upstream release, we will track it and rebuild automatically as soon as the upstream fix is published.
