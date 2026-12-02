#!/bin/sh
# Enter the portable Idris 2 environment on Linux.
#
#   ./enter-portable-idris2.sh              start an interactive shell
#   ./enter-portable-idris2.sh --check      verify the toolchain and compile Hello World
#   ./enter-portable-idris2.sh --print-env  print `export` lines, for:
#       eval "$(/path/to/enter-portable-idris2.sh --print-env)"
#
# Only the environment of the started shell is changed. Nothing is written
# outside this folder, so it can be moved, renamed or deleted at any time.

set -eu

root=$(dirname -- "$(readlink -f -- "$0")")
expected_output="Hello from portable Idris 2!"

die() {
    printf 'portable-idris2: %s\n' "$*" >&2
    exit 1
}

shell_quote() {
    printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}

export PORTABLE_IDRIS2_ROOT="$root"
export IDRIS2_PREFIX="$root/idris2"
export CHEZ="$root/chez/bin/scheme"
export SCHEME="$CHEZ"
export PATH="$root/bin:$root/chez/bin:$PATH"

check() {
    for tool in idris2 scheme; do
        resolved=$(command -v "$tool") || die "missing tool: $tool"
        case "$resolved" in
            "$root"/*) printf '%s: %s\n' "$tool" "$resolved" ;;
            *) die "$tool resolved outside the portable directory: $resolved" ;;
        esac
    done

    idris2 --version
    printf 'Chez Scheme %s\n' "$("$CHEZ" --version 2>&1)"

    work=$(mktemp -d "${TMPDIR:-/tmp}/portable-idris2-check.XXXXXX")
    trap 'rm -rf "$work"' EXIT
    cp "$root/examples/hello/Main.idr" "$work/Main.idr"
    # Compilation must also be silent on stderr: some upstream failures, such
    # as an unquoted Scheme path in a shell command, do not change the exit code.
    (cd "$work" && idris2 Main.idr -o hello 2>"$work/stderr") || {
        cat "$work/stderr" >&2
        die "Hello World compilation failed"
    }
    [ ! -s "$work/stderr" ] || {
        cat "$work/stderr" >&2
        die "Hello World compilation wrote to stderr"
    }
    actual=$("$work/build/exec/hello") || die "the compiled Hello World failed to run"
    [ "$actual" = "$expected_output" ] || die "unexpected Hello World output: $actual"
    printf 'Hello World: OK\n'
}

case "${1-}" in
    --check)
        check
        ;;
    --print-env)
        printf 'export PORTABLE_IDRIS2_ROOT=%s\n' "$(shell_quote "$PORTABLE_IDRIS2_ROOT")"
        printf 'export IDRIS2_PREFIX=%s\n' "$(shell_quote "$IDRIS2_PREFIX")"
        printf 'export CHEZ=%s\n' "$(shell_quote "$CHEZ")"
        printf 'export SCHEME=%s\n' "$(shell_quote "$SCHEME")"
        printf 'export PATH=%s\n' "$(shell_quote "$PATH")"
        ;;
    "")
        printf 'Portable Idris 2 environment\n'
        idris2 --version
        printf 'Default backend: Chez Scheme\n'
        printf 'This folder can be moved; only this shell session is changed. Type "exit" to leave.\n'
        export PORTABLE_IDRIS2_SHELL=1
        exec "${SHELL:-/bin/sh}" -i
        ;;
    *)
        die "unknown option: $1 (expected --check or --print-env)"
        ;;
esac
