# ADR-0013: cat(a)log moves to the gates standard

## Status

Accepted. Implemented by the ticket [cat-1049](https://github.com/paxel/cat-a-log/issues/239). It replaces the parts of [ADR-0011](0011-security-hardening.md) that name the repository's own gates; the rules behind them stay.

## Context

ADR-0011 gave cat(a)log its own gates: an OSV script, cargo deny, a coverage
ratchet script and workflows for CodeQL, Scorecard and SonarQube Cloud. Since
then [paxel/gates](https://github.com/paxel/gates) became the one standard
every paxel repository is held to, as shared workflows a repository calls.
Two copies of the same rules drift apart, and only one of them gets fixed.

## Decision

cat(a)log meets the standard of gates v1.8.0. Where the standard decides, it
is followed without a note here. What follows is where cat(a)log adds to it,
or had a choice.

**The desktop's lanes.** The shared Rust gate runs format, the lint set,
clippy and the tests in `desktop/`, and clippy on Windows and macOS. A job of
its own keeps the render and snapshot tests on software Vulkan, and the two
fixture checks between the Dart and the Rust core. It also measures the Rust
coverage: cat(a)log has a floor for each crate, and the shared gate measures
one figure for the workspace.

**The phone's lanes.** The shared Dart gate runs format, analysis, tests and
coverage for the app and the Dart core. The ban on `!` outside tests, the
check for untranslated strings, the signed APK and the iOS build stay jobs of
their own.

**Lint set.** The desktop now also denies string slicing, overflowing
arithmetic, `dbg!` and `#[allow]`. Counters and offsets saturate, slices go
through `get` or `strip_prefix`. `desktop/clippy.toml` exempts egui's geometry
types, whose arithmetic is on floats and cannot overflow.

**Fuzzing.** The shared fuzz workflow expects `fuzz/` at the repository's
root. cat(a)log's is in `desktop/fuzz`, beside the workspace it tests, so
`fuzz.yml` stays its own.

**CodeQL.** The shared workflow analyses Rust and the workflows. The Android
Kotlin needs a build, so it has its own job.

**Toolchains.** Flutter is pinned in `.fvmrc`, Rust in
`desktop/rust-toolchain.toml`. `site-frames.yml` keeps a fixed Flutter
version, because it also builds older tags.

**SonarQube Cloud.** The analysis signs in with the job's own identity. The
repository holds no token for it.

**Release.** The shared release gate checks open findings, vulnerabilities,
licences and the changelog section, but runs no tests. A tag can sit on any
commit, and a store upload cannot be taken back, so the release also runs the
tests on the tagged commit. Provenance comes from the shared workflow, which
is therefore the signer a check has to name (`SECURITY.md`).

## Consequences

- cargo deny's checks for yanked crates and for crates from unknown registries have no counterpart in the OSV gate and are lost.
- Every open CodeQL, Scorecard and SonarQube Cloud finding blocks a pull request until it is fixed or accepted, with a date, in `code-scanning-ignores.toml`.
- The weekly Security run and a release need the secret `GATES_ALERTS_TOKEN`, which reads the repository's secret-scanning alerts.
- The required checks of `summer` have new names.
