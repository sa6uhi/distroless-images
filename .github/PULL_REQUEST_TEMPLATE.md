## Summary

Describe the change and explain why it is necessary.

## Checklist

- [ ] Scope: Keep this pull request focused on one change.
- [ ] Local build and test: Run `make test` or `./tests/smoke-test.sh` against affected images.
- [ ] Container hardening: Verify `USER 65532:65532`, zero shells, zero SUID/SGID files, and zero world-writable files outside `/tmp`.
- [ ] Documentation: Write documentation updates in ASD-STE100 (Simplified Technical English).
- [ ] Formatting: Verify zero long dashes (`U+2014` or `U+2013`) exist in modified files.
