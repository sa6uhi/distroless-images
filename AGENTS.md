# Agent and Contributor Guidelines

This document defines mandatory architecture, security, workflow, and documentation rules for AI agents and contributors in `distroless-images`.

---

## Project Overview

`distroless-images` produces transparent, auditable, non-root `FROM scratch` container images. Images target two OS variants: **Debian 13 (`trixie` / `glibc`)** and **Alpine 3.25 (`musl`)**.

---

## Non-Negotiable Image Rules

Follow every rule below for all Dockerfiles and rootfs scripts:

1. **Final stage**: End every `Dockerfile` with `FROM scratch`.
2. **Non-root user**: Set `USER 65532:65532` (`nonroot:nonroot`) in every final stage.
3. **Zero forbidden binaries**: Exclude all shells, package managers, and downloaders (`/bin/sh`, `/bin/ash`, `/bin/busybox`, `/bin/bash`, `/sbin/apk`, `/usr/bin/apk`, `apt-get`, `dpkg`, `curl`, `wget`).
4. **Hardened filesystem**: Include zero SUID/SGID files and zero world-writable files outside `/tmp` (`1777`).
5. **Immutable `/app`**: Set ownership on `/app` to `0:0` with mode `0755`.
6. **Kubernetes `restricted` PSS**: Ensure every image runs under `--read-only --tmpfs /tmp:rw,noexec,nosuid,size=64m --cap-drop=ALL --security-opt=no-new-privileges:true`.
7. **Scanner metadata**: Preserve `/var/lib/dpkg/status.d/*` for Debian images. Write a filtered `/lib/apk/db/installed` for Alpine images without `busybox` or `apk-tools`.
8. **Builder-only build tools**: Keep Maven, Gradle, Go compilers, and Rust compilers strictly in builder stages. Never ship build tools in runtime images.

---

## Repository Structure and Extending Runtimes

Use the runtime-first, OS-variant-second directory layout:

- Place base images at `images/base/<profile>/<variant>/Dockerfile` (for example, `images/base/static/debian/Dockerfile`).
- Place runtime images at `images/<family>/<variant>/Dockerfile` (for example, `images/java/alpine/Dockerfile`).
- Store upstream references in `versions.json` under `.base.<os>` and `.runtimes.<runtime>.<version>.<os>`.
- Format every `versions.json` entry as `{"image": "<ref>", "digest": "sha256:..."}` with a full 64-hex `sha256` digest.
- Keep `scripts/build-jre.sh` and `scripts/extract-apk-libs.sh` strictly POSIX `sh` compatible for BusyBox `ash`. Do not use `bash` arrays or `paste`.
- Check upstream multi-arch manifests before adding a matrix row. Set explicit `platforms` in both `.github/workflows/pr.yml` and `.github/workflows/build-and-publish.yml` (for example, `java:17-alpine` uses `linux/amd64` only).

---

## CI/CD and Supply-Chain Rules

Enforce these security controls across all GitHub Actions workflows:

1. **Split untrusted and trusted workflows**: Keep untrusted PR checks in `.github/workflows/pr.yml` (`contents: read`, read-only `cache-from`, no `cache-to`, no push, no signing, no release). Run `.github/workflows/build-and-publish.yml` only on trusted events (`main`, `v*` tags, `schedule`, `workflow_dispatch`).
2. **No `pull_request_target`**: Never use `pull_request_target` in any workflow.
3. **SHA-pinned actions**: Pin every `uses:` reference to a 40-character commit SHA followed by a `# vX.Y.Z` comment.
4. **Safe checkout and interpolation**: Set `persist-credentials: false` on `actions/checkout`. Pass all expressions into `run:` blocks via `env:`, never `${{` directly inside `run:`.
5. **Checksum verification**: Verify SHA-256 checksums for all downloaded CI tools before executing them.
6. **Dependabot cooldown**: Keep a 7-day `cooldown` in `.github/dependabot.yml` for `github-actions` updates.
7. **Dual CVE scanning and provenance**: Run both Trivy and Grype image scans. Maintain Cosign signing, Cosign SPDX SBOM attestations, GitHub SLSA Build Provenance (active when public), `harden-runner` (active when public), and OpenSSF Scorecard (active when public).

---

## Git, PR, and Multi-Agent Workflow

1. Never push directly to `main`.
2. Create a feature branch for every task and commit small, scoped changes as you work.
3. Open a pull request to `main` and pass `PR Gate (All Checks)` before merging.
4. When parallel agents share one workspace, assign strictly disjoint owned files to each agent.
5. Serialize concurrent Git operations with `flock .git/agent-commit.lock` and stage explicit file paths only. Never run `git add -A` or `git add .`.
6. Do not poll or watch GitHub Actions runs after pushing unless the user explicitly asks.

---

## Documentation and Prose Rules

1. Write all Markdown files (`README.md`, `docs/*.md`, `SECURITY.md`, `CONTRIBUTING.md`, `AGENTS.md`, PR descriptions) in ASD-STE100 (Simplified Technical English).
2. Keep sentences short and direct: max 20 words for instructions, max 25 words for descriptions.
3. Use active voice, present tense, imperative mood for procedures, and plain consistent vocabulary.
4. Write one instruction per procedural step and one topic per paragraph.
5. Never use contractions (always write full words such as `do not`) or marketing filler.
6. Never use long dashes (`U+2014` em-dash or `U+2013` en-dash) in files, commit messages, PR bodies, or replies. Use `:`, `-`, parentheses, or periods instead.

---

## Communication Rules

1. Place an UPPERCASE notice at the start of any message containing a warning, failure, caveat, or user check item.
2. Make critical caveats and required user actions visible immediately when skimming.

---

## Required Local Checks Before Opening a PR

Run these checks locally before opening a pull request:

```bash
# Lint Dockerfiles
find images -name Dockerfile -exec hadolint --config .hadolint.yaml {} +

# Validate shell syntax and ShellCheck
bash -n scripts/extract-deb-libs.sh scripts/update-versions.sh tests/smoke-test.sh
sh -n scripts/extract-apk-libs.sh scripts/build-jre.sh
shellcheck -S warning scripts/*.sh tests/*.sh

# Lint workflows and workflow security
actionlint
zizmor .github/workflows/

# Build and run 5-stage smoke tests
make build-all && make test
```

Verify repository policy checks before committing:

```bash
# Confirm versions.json SHA256 digests and zero long dashes in tracked Markdown/code files
jq . versions.json >/dev/null
python3 -c '
import pathlib
for p in pathlib.Path(".").rglob("*"):
    if ".git" in p.parts or not p.is_file():
        continue
    if p.suffix in (".md", ".sh", ".yml", ".yaml", ".java") or p.name == "Dockerfile":
        data = p.read_bytes()
        assert b"\xe2\x80\x94" not in data and b"\xe2\x80\x93" not in data, str(p)
print("Zero long dashes verified.")
'
```
