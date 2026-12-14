# Contributing to `distroless-images`

We welcome bug reports, documentation updates, security improvements, and new minimal runtime images.

---

## Design Principles

Every image in this repository must follow six rules:

1. **`FROM scratch` final stage**: Copy only explicitly listed files into the final runtime stage.
2. **Non-root user**: Set `USER 65532:65532` (`nonroot:nonroot`) on every image.
3. **Zero shells and package managers**: Exclude `/bin/sh`, `/bin/ash`, `/bin/busybox`, `/bin/bash`, `/sbin/apk`, `/usr/bin/apk`, `apt-get`, `dpkg`, `curl`, and `wget`.
4. **Dual OS foundation**: Support both **Debian 13 (`trixie` / `glibc`)** and **Alpine 3.25 (`musl`)** tracks cleanly.
5. **Scanner metadata**: Preserve `/var/lib/dpkg/status.d` for Debian packages. Write a filtered `/lib/apk/db/installed` for shipped Alpine packages only (never `busybox` or `apk-tools`).
6. **Pinned inputs**: Pin upstream base and runtime image digests explicitly in `versions.json`.

Read [AGENTS.md](AGENTS.md) and the [Architecture Guide](docs/ARCHITECTURE.md) for full rules and build details.

---

## Local Development Workflow

### Prerequisites

Install these tools before building locally:

- Docker (with BuildKit enabled)
- GNU `make`
- `bash`
- `jq`

### Build and Test Locally

Run `Makefile` targets to build and verify local images:

```bash
# Build Java 25 images (Debian default or Alpine variant)
make build-java-25
make build-java-25-alpine

# Build all Alpine images or all 10 images
make build-alpine
make build-all

# Run the full test suite
make test
```

Run the smoke test script directly against any locally built image:

```bash
./tests/smoke-test.sh local/distroless/java:25 25
./tests/smoke-test.sh local/distroless/java:25-alpine 25
./tests/smoke-test.sh local/distroless/static:latest
./tests/smoke-test.sh local/distroless/static:alpine
```

---

## Pull Request Guidelines

1. Fork the repository and create a feature branch from `main`.
2. Keep each pull request focused on one change.
3. Never push directly to `main`. Branch protection requires `PR Gate (All Checks)` from `.github/workflows/pr.yml`.
4. Add or update smoke tests under `tests/` when changing Dockerfiles or adding runtimes.
5. Update `README.md`, `SECURITY.md`, and `docs/ARCHITECTURE.md` in ASD-STE100 without long dashes.
6. Verify that all checks pass before opening a pull request:
   - `USER` equals `65532:65532`, zero SUID/SGID files, and zero world-writable files outside `/tmp`.
   - Zero forbidden Debian or Alpine binaries exist.
   - Runtime checks (`tzdata`, `ca-certificates`, `/tmp` writability, `/` immutability) pass under Kubernetes `restricted` PSS flags.
   - `hadolint`, `shellcheck`, `actionlint`, `zizmor`, and dual CVE scans (Trivy and Grype) report no blocking errors.
7. Write clear commit messages and pull request descriptions that explain why the change is necessary.

---

## Adding a New Runtime Image

Follow these steps to propose a new runtime (such as `go`, `node`, `python`, or `rust`):

1. Open an issue to align on the base layer (`base/static` or `base/cc`), version policy, and smoke tests.
2. Create `images/<runtime>/debian/Dockerfile` and `images/<runtime>/alpine/Dockerfile`.
3. Register upstream image references and digests under `.runtimes.<runtime>` in `versions.json` (see [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)).
4. Add an offline smoke test that checks runtime version, UID `65532`, `/` immutability, `/tmp` writability, `tzdata`, and `ca-certificates`.

---

## License

By contributing to this repository, you license your contributions under the [Apache License 2.0](LICENSE).
