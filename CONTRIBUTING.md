# Contributing to `distroless-images`

We welcome bug reports, documentation fixes, security improvements, and new runtime images.

Every change must follow the image, CI, and documentation rules in [AGENTS.md](AGENTS.md). The [Architecture Guide](docs/ARCHITECTURE.md) explains how the build works.

---

## Local Development

Install Docker (with BuildKit), GNU `make`, `bash`, and `jq`.

```bash
make build-all && make test                         # All images and smoke tests
make build-java-25-alpine                           # One image
./tests/smoke-test.sh local/distroless/java:25 25   # Test one image
```

Run `make help` to see all targets. [AGENTS.md](AGENTS.md#required-local-checks-before-opening-a-pr) lists the lint and policy checks to run before you open a PR.

---

## Pull Requests

1. Fork the repository and create a feature branch from `main`.
2. Keep each pull request to one change.
3. Do not push directly to `main`. Branch protection requires `PR Gate (All Checks)`.
4. Add or update smoke tests in `tests/` when you change a Dockerfile or add a runtime.
5. Write documentation in ASD-STE100. Do not use long dashes.
6. In commit messages and PR descriptions, explain why the change is necessary.

---

## Adding a Runtime Image

To add a runtime (for example, `go`, `node`, `python`, or `rust`):

1. Open an issue to agree on the base layer (`static` or `cc`), the version policy, and the smoke tests.
2. Create `images/<runtime>/debian/Dockerfile` and `images/<runtime>/alpine/Dockerfile`.
3. Add the upstream images and digests under `.runtimes.<runtime>` in `versions.json`.
4. Add the images to the build matrix in `build-and-publish.yml`. `pr.yml` reads the same matrix.
5. Add an offline smoke test. It must check the runtime version, UID `65532`, a read-only `/`, a writable `/tmp`, `tzdata`, and `ca-certificates`.

---

## License

By contributing, you license your contributions under the [Apache License 2.0](LICENSE).
