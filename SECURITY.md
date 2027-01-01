# Security Policy

## Supported Images

We support the current tags of all images in the [README](README.md#images): `static`, `cc`, and `java` (17, 21, and 25 LTS, all tiers) on Debian 13 and Alpine 3.25. CI rebuilds these images every day to get OS security fixes.

Older tags (for example, past date tags) and non-LTS Java versions do not receive updates.

## Security Controls

- **Images**: `FROM scratch`, `USER 65532:65532`, no shells, no package managers, no download tools, and no SUID/SGID files. Smoke tests check these rules on every build.
- **CI**: PR checks run read-only. Only trusted events can publish. All actions are pinned to a commit SHA. Downloaded CI tools are checked against SHA-256 checksums.
- **Scans**: Trivy and Grype scan every image and block on `CRITICAL` findings.
- **Provenance**: Cosign keyless signatures, Cosign SPDX SBOM attestations, and GitHub SLSA build provenance. The [README](README.md#verify-images) shows how to verify them.

Alpine scans can miss unpatched upstream CVEs. See [CVE data](docs/ARCHITECTURE.md#cve-data-alpine-secfixes-and-debian-tracker).

## Reporting a Vulnerability

Do not report vulnerabilities in public GitHub issues.

1. Open [GitHub Security Advisories](https://github.com/sa6uhi/distroless-images/security/advisories/new) and select **Report a vulnerability**.
2. Give the image name, tag, and digest (`sha256:...`).
3. Include reproduction steps or scanner output (for example, a Trivy or Grype report).
4. Describe the impact and any fix that you suggest.

### Response Timeline

- **Acknowledgment**: Within 48 hours.
- **Triage**: Within 5 business days.
- **Fix and disclosure**: We coordinate a fix, publish updated images, and credit reporters on request.

If an upstream Debian, Alpine, or OpenJDK CVE has no patch yet, the daily rebuild picks up the fix when upstream publishes it.
