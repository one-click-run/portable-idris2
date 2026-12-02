#!/bin/sh
# Acceptance test for an installed (extracted) Linux toolchain folder.
#
#   scripts/test-installed-toolchain.sh /path/to/OCR-portable-idris2-<name>
#
# Covers the ways people use the folder: the self-check from a clean
# environment, the launcher linked into another directory and run from an
# unrelated working directory with a misleading inherited environment, the
# --print-env integration, and the whole folder moved to a path with spaces.

set -eu

[ $# -eq 1 ] || { echo "usage: $0 TOOLCHAIN_ROOT" >&2; exit 2; }
root=$(cd -- "$1" && pwd)
expected="Hello from portable Idris 2!"
work=$(mktemp -d "${TMPDIR:-/tmp}/portable-idris2-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
clean_env() { env -i HOME="$work/home" PATH=/usr/bin:/bin "$@"; }
mkdir -p "$work/home"
fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "PASS: $*"; }

clean_env "$root/enter-portable-idris2.sh" --check >/dev/null || fail "self-check in a clean environment"
pass "self-check in a clean environment"

# A symlinked launcher with bogus inherited settings must still use the bundle.
mkdir -p "$work/bin" "$work/project"
ln -s "$root/bin/idris2" "$work/bin/idris2"
cp "$root/examples/hello/Main.idr" "$work/project/"
(
    cd "$work/project"
    env -i HOME="$work/home" PATH="$work/bin:/usr/bin:/bin" \
        IDRIS2_PREFIX=/nonexistent CHEZ=/nonexistent/scheme \
        idris2 Main.idr -o hello >/dev/null
) || fail "compile through a symlinked launcher with a misleading environment"
out=$(clean_env "$work/project/build/exec/hello" 2>&1 || true)
case "$out" in
    "$expected") ;;
    *) fail "a compiled program run without the environment printed: $out" ;;
esac
pass "symlinked launcher, misleading environment, program runs outside the environment"

out=$(clean_env sh -c 'eval "$("$1/enter-portable-idris2.sh" --print-env)" && cd "$2" && rm -rf build && idris2 Main.idr -o hello >/dev/null && ./build/exec/hello' sh "$root" "$work/project") ||
    fail "--print-env integration"
[ "$out" = "$expected" ] || fail "--print-env integration printed: $out"
pass "--print-env integration"

moved="$work/moved twice/it's portable"
mkdir -p "$(dirname -- "$moved")"
cp -a "$root" "$moved"
clean_env "$moved/enter-portable-idris2.sh" --check >/dev/null || fail "self-check after moving to a path with spaces and a quote"
pass "self-check after moving to a path with spaces and a quote"

echo "All acceptance tests passed for $root"
