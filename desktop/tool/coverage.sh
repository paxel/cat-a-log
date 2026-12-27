#!/usr/bin/env sh
# The desktop's coverage: the Rust parts of the repository's tool/coverage.sh,
# whose floors are in coverage-floors.toml (cat-1016).
set -eu
exec "$(dirname "$0")/../../tool/coverage.sh" rust-core rust-gui rust-l10n "$@"
