# Contributing to `distroless-images`

Thank you for your interest in contributing! We welcome bug reports, documentation improvements, security enhancements, and new minimal runtime images.

---

## Design Principles

Every image in this repository must adhere to the following non-negotiable rules:

1. **`FROM scratch` final stage**: Copy only explicitly enumerated files into the runtime stage.
2. **Non-root by default**: Always set `USER 65532:65532` (`nonroot:nonroot`).
3. **Zero shells & zero package managers**: Never include `/bin/sh`, `/bin/bash`, `apt-get`, `dpkg`, `curl`, `wget`, or similar utilities in the final stage.
4. **Debian (`glibc`) foundation**: Build runtime dependencies from pinned Debian bases for broad binary and JVM/native compatibility.
5. **Scanner metadata**: Preserve `/var/lib/dpkg/status.d` entries for copied Debian packages so Trivy, Grype, and Syft can accurately audit the final image.
6. **Pinned & reproducible inputs**: Pin base image versions/digests and runtime versions explicitly.

---

## Local Development Workflow

### Prerequisites

- Docker (with BuildKit enabled)
- GNU `make`
- `bash`

### Building & Testing Locally

```bash
# Build a specific image (example: Java 21)
make build-java-21

# Run the test suite
make test

# Or run the smoke test script directly against any built image
./tests/smoke-test.sh distroless-java:21 21
./tests/smoke-test.sh distroless-base-static:latest
```

---

## Pull Request Guidelines

1. Fork the repository and create a feature branch from `main`.
2. Keep changes focused and well-scoped.
3. If adding a new runtime or modifying an existing Dockerfile:
   - Add or update corresponding smoke tests under `tests/`.
   - Update `README.md` (and `SECURITY.md` if adding a new supported image track).
4. Ensure all local smoke tests pass before opening a PR:
   - Non-root user is `65532:65532`
   - No shells or package managers exist in the image
   - Runtime-specific checks (`tzdata`, `ca-certificates`, `/tmp` writability, `/` immutability) pass
5. Write clear, descriptive commit messages and PR descriptions explaining *why* the change is needed.

---

## Adding a New Runtime Image

When proposing a new runtime (e.g., `go`, `node`, `python`, `rust`):

- Open an issue first to align on base layer choice (`base/static` vs `base/cc`), versioning/LTS policy, and smoke test coverage.
- Place the Dockerfile under `images/<runtime>/Dockerfile`.
- Include a minimal, offline-capable smoke test verifying runtime version, UID `65532`, `/` immutability, `/tmp` writability, `tzdata`, and `ca-certificates`.

---

## License

By contributing to this repository, you agree that your contributions will be licensed under the [Apache License 2.0](LICENSE).
