# Tasks for the standalone yt_player_kit Flutter package.

set shell := ["bash", "-uc"]

# List every task.
default:
    @just --list

# Resolve Flutter/Dart dependencies.
deps:
    flutter pub get

# Format Dart sources.
format:
    dart format lib test hook

# Verify formatting without rewriting files.
format-check:
    dart format --output=none --set-exit-if-changed lib test hook

# Static analysis.
lint: deps
    flutter analyze

# Widget/unit tests.
test: deps
    flutter test

# Compile and run every Rust core test.
core-test:
    cd core && cargo test --workspace --all-targets

# Fast Rust type-check.
core-check:
    cd core && cargo check --workspace --all-targets

# Rust clippy with warnings denied.
core-lint:
    cd core && cargo clippy --workspace --all-targets -- -D warnings

# Regenerate Dart bindings after changing the Rust facade.
frb-gen:
    #!/usr/bin/env bash
    set -euo pipefail
    rm -rf lib/src/rust
    flutter_rust_bridge_codegen generate
    dart format lib/src/rust >/dev/null

# Everything CI runs.
check: format-check lint test core-test core-check
    @echo "yt_player_kit checks passed"

# Regenerate the README/pub.dev screenshots from the rendered player UI.
screenshots:
    YT_PLAYER_SCREENSHOTS=1 flutter test test/screenshots_test.dart

# Validate the package archive before publishing.
dry-run: deps
    dart pub publish --dry-run

# Publish the current version to pub.dev (requires `dart pub login` or OIDC).
publish: deps
    dart pub publish

# Remove local build artefacts.
clean:
    flutter clean
    cd core && cargo clean
