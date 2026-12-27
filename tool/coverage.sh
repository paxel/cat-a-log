#!/usr/bin/env bash
# Coverage (cat-1016, cat-1049): runs the tests with coverage and writes the LCOV file of each
# part of coverage-floors.toml, coverage/<part>.lcov at the repository root, where the ratchet
# of paxel/gates reads them.
#
#   tool/coverage.sh [rust-core] [rust-gui] [rust-l10n] [dart-core] [flutter-app]
#
# No part named runs all five. A failing test stops the script.
#
#   rust-*       cargo llvm-cov, each crate's own unit and integration tests; rust-gui needs the
#                GUI test libraries (ALSA). The render and snapshot tests do not count.
#   dart-core    flutter test --coverage in packages/catalog_core, as paxel/gates dart.yml does
#   flutter-app  flutter test --coverage at the root, as dart.yml does
#
# CI measures the Dart parts with dart.yml and the Rust parts with this script, then checks the
# floors. Locally, GATES=<a paxel/gates checkout> also runs its coverage_ratchet.py without
# --check: a part below its floor fails, a part that rose raises its floor in
# coverage-floors.toml and its badge in .github/badges/, for the user to commit.
#
# Needs cargo-llvm-cov and the llvm-tools-preview rustup component for the Rust parts.
# COVERAGE_JOBS=N limits the test and build parallelism (for a shared machine); unset leaves
# each tool's default.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

parts=("$@")
[ ${#parts[@]} -gt 0 ] || parts=(rust-core rust-gui rust-l10n dart-core flutter-app)

jobs=${COVERAGE_JOBS:-}

rust() {
  local part=$1 crate=$2
  (cd desktop && cargo llvm-cov --locked ${jobs:+-j "$jobs"} -p "$crate" --lib --tests \
    --lcov --output-path "$root/coverage/$part.lcov")
}

mkdir -p coverage
# Profiles of an earlier run (an example, a render test) would count as uncovered copies of the
# same code.
case " ${parts[*]} " in
  *" rust-"*) (cd desktop && cargo llvm-cov clean --workspace) ;;
esac
for part in "${parts[@]}"; do
  case $part in
    rust-core) rust rust-core catlog-core ;;
    rust-gui) rust rust-gui catlog-gui ;;
    rust-l10n) rust rust-l10n catlog-l10n ;;
    dart-core)
      (cd packages/catalog_core && flutter test ${jobs:+--concurrency="$jobs"} --coverage)
      cp packages/catalog_core/coverage/lcov.info coverage/dart-core.lcov
      ;;
    flutter-app)
      flutter test ${jobs:+--concurrency="$jobs"} --coverage
      cp coverage/lcov.info coverage/flutter-app.lcov
      ;;
    *)
      echo "unknown part: $part" >&2
      exit 2
      ;;
  esac
done

if [ -n "${GATES:-}" ]; then
  set --
  for part in "${parts[@]}"; do set -- "$@" --part "$part"; done
  python3 "$GATES/scripts/coverage_ratchet.py" --floors coverage-floors.toml "$@"
fi
