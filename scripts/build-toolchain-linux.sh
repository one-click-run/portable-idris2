#!/usr/bin/env bash
# Build the portable Idris 2 Core toolchain for Linux (x86_64 or aarch64)
# from pinned upstream release tags.
#
#   scripts/build-toolchain-linux.sh [--idris-version v0.8.0] [--chez-version v10.4.1]
#                                    [--output-dir DIR] [--gmp-prefix DIR]
#                                    [--jobs N] [--low-memory]
#
# Requirements: bash, git, make, a C compiler, GMP headers (or --gmp-prefix),
# tar, gzip and sha256sum. The result is written to DIR (default: dist/):
#   portable-idris2-<version>-linux-<arch>.tar.gz, .sha256,
#   .source-manifest.json and .spdx.json
#
# --low-memory adds aggressive Chez garbage collection settings and retries the
# final native compilation of the compiler on its own. It lets the bootstrap
# finish on machines with about 3 GB of free memory and no swap; it does not
# change the produced files.

set -euo pipefail

idris_version="v0.8.0"
chez_version="v10.4.1"
repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
output_dir="$repo_root/dist"
gmp_prefix=""
jobs=$(nproc 2>/dev/null || echo 2)
low_memory=0

die() { printf 'build-toolchain-linux: %s\n' "$*" >&2; exit 1; }
step() { printf '==> %s\n' "$*"; }

while [ $# -gt 0 ]; do
    case "$1" in
        --idris-version) idris_version=$2; shift 2 ;;
        --chez-version) chez_version=$2; shift 2 ;;
        --output-dir) output_dir=$2; shift 2 ;;
        --gmp-prefix) gmp_prefix=$2; shift 2 ;;
        --jobs) jobs=$2; shift 2 ;;
        --low-memory) low_memory=1; shift ;;
        -h|--help) sed -n '2,17p' "${BASH_SOURCE[0]}"; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
done

[[ $idris_version =~ ^v?[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "--idris-version must be a release tag such as v0.8.0"
[[ $chez_version =~ ^v?[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "--chez-version must be a release tag such as v10.4.1"
[ "$(uname -s)" = Linux ] || die "this script builds Linux toolchains only"
case "$(uname -m)" in
    x86_64|amd64) arch=x86_64 ;;
    aarch64|arm64) arch=aarch64 ;;
    *) die "unsupported architecture: $(uname -m)" ;;
esac
platform="linux-$arch"
for tool in git make cc tar gzip sha256sum; do
    command -v "$tool" >/dev/null || die "required tool is missing: $tool"
done

if [ -n "$gmp_prefix" ]; then
    gmp_prefix=$(cd -- "$gmp_prefix" && pwd)
    export CPPFLAGS="-I$gmp_prefix/include${CPPFLAGS:+ $CPPFLAGS}"
    export LDFLAGS="-L$gmp_prefix/lib${LDFLAGS:+ $LDFLAGS}"
fi
# shellcheck disable=SC2086 # CPPFLAGS is a flag list
printf '#include <gmp.h>\nint main(void){return 0;}\n' | cc ${CPPFLAGS:-} -x c -o /dev/null - 2>/dev/null ||
    die "GMP headers were not found. Install libgmp-dev (Debian/Ubuntu) or gmp-devel, or pass --gmp-prefix."

mkdir -p "$output_dir"
output_dir=$(cd -- "$output_dir" && pwd)
build_root="$repo_root/.build-linux"
idris_source="$build_root/Idris2"
chez_source="$build_root/ChezScheme"
installed_chez="$build_root/installed-chez"
installed_idris="$build_root/installed-idris2"
payload="$build_root/payload"
licenses="$payload/third-party-licenses"
patch_name="idris2-linux-portable-launcher.patch"
patch_path="$repo_root/patches/$patch_name"

case "$build_root" in "$repo_root"/*) ;; *) die "unsafe build directory: $build_root" ;; esac
rm -rf -- "$build_root"
mkdir -p "$build_root" "$payload" "$licenses"

step "Cloning Idris 2 $idris_version"
git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$idris_version" \
    https://github.com/idris-lang/Idris2.git "$idris_source"
step "Applying the audited Idris 2 portable launcher patch"
git -C "$idris_source" apply --whitespace=nowarn "$patch_path"

step "Cloning Chez Scheme $chez_version"
git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$chez_version" \
    https://github.com/cisco/ChezScheme.git "$chez_source"

step "Building Chez Scheme"
(
    cd "$chez_source"
    ./configure --threads --disable-curses --disable-x11 \
        --installprefix="$installed_chez" --installschemename=scheme \
        --installpetitename=petite --installscriptname=scheme-script
    make -j"$jobs"
    make install
)
chez="$installed_chez/bin/scheme"
[ -x "$chez" ] || die "Chez Scheme build did not produce $chez"
[ "$(echo '(threaded?)' | "$chez" --quiet)" = "#t" ] || die "Chez Scheme was built without thread support"

scheme_cmd="$chez"
if [ "$low_memory" = 1 ]; then
    tools="$build_root/tools"
    mkdir -p "$tools"
    cat >"$tools/low-memory-prelude.ss" <<'EOF'
(generate-inspector-information #f)
(generate-procedure-source-information #f)
(collect-trip-bytes (* 8 1024 1024))
(collect-generation-radix 2)
(collect-request-handler (lambda () (collect)))
(release-minimum-generation 1)
EOF
    # Prepend the prelude to every Scheme source script; compiled programs pass through.
    cat >"$tools/scheme" <<EOF
#!/bin/sh
if [ "\$1" = --script ] && [ "\${2%.so}" = "\$2" ]; then
    tmp=\$(mktemp "$tools/script.XXXXXX")
    cat "$tools/low-memory-prelude.ss" "\$2" >"\$tmp"
    shift 2
    "$chez" --script "\$tmp" "\$@"
    status=\$?
    rm -f "\$tmp"
    exit \$status
fi
exec "$chez" "\$@"
EOF
    chmod +x "$tools/scheme"
    scheme_cmd="$tools/scheme"
fi

step "Bootstrapping Idris 2"
# PREFIX is exported so that every recursive make, including the second
# bootstrap stage, bakes and installs into the staging prefix, never ~/.idris2.
export PREFIX="$installed_idris"
export SCHEME="$scheme_cmd"
# Chez rejects `#!scheme`, so the compiler needs an absolute Scheme path.
export CHEZ="$scheme_cmd"
export PATH="$installed_chez/bin:$PATH"
cd "$idris_source"
if ! make bootstrap; then
    exec_dir="$idris_source/build/exec"
    boot="$idris_source/bootstrap-build"
    if [ "$low_memory" = 1 ] && [ -f "$exec_dir/idris2_app/compileChez" ] && [ ! -s "$exec_dir/idris2_app/idris2.so" ]; then
        # The compiler process is still resident while it runs Chez on the
        # generated program, which can exhaust memory. Redo that step alone.
        step "Retrying the native compilation of the compiler by itself"
        "$scheme_cmd" --script "$exec_dir/idris2_app/compileChez"
        cp "$idris_source/support/c/libidris2_support.so" "$exec_dir/idris2_app/"
        cat >"$exec_dir/idris2" <<'EOF'
#!/bin/sh
set -e
DIR=$(dirname "$(readlink -f -- "$0")")
export LD_LIBRARY_PATH="$DIR/idris2_app:$LD_LIBRARY_PATH"
export IDRIS2_INC_SRC="$DIR/idris2_app"
exec "$CHEZ" --program "$DIR/idris2_app/idris2.so" "$@"
EOF
        chmod +x "$exec_dir/idris2"
        LD_LIBRARY_PATH="$boot/lib" IDRIS2_DATA="$boot/support" \
            make libs IDRIS2_BOOT="$boot/bin/idris2" IDRIS2_CG=chez
    else
        die "the Idris 2 bootstrap failed"
    fi
fi
step "Installing Idris 2"
make install
cd "$repo_root"

step "Assembling the portable payload"
cp -a "$installed_idris" "$payload/idris2"
rm -f "$payload/idris2/bin/idris2_app/idris2.ss" "$payload/idris2/bin/idris2_app/compileChez"
# The prefix launcher generated at build time would fall back to the build
# machine's Scheme; forward it to the relocatable launcher instead.
cat >"$payload/idris2/bin/idris2" <<'EOF'
#!/bin/sh
exec "$(dirname -- "$(readlink -f -- "$0")")/../../bin/idris2" "$@"
EOF
chmod 755 "$payload/idris2/bin/idris2"

cp -a "$installed_chez" "$payload/chez"
rm -rf "$payload/chez/share" "$payload/chez/lib"/csv*/examples

mkdir -p "$payload/bin" "$payload/patches"
install -m 755 "$repo_root/linux/idris2" "$payload/bin/idris2"
install -m 755 "$repo_root/linux/enter-portable-idris2.sh" "$payload/enter-portable-idris2.sh"
for doc in LICENSE THIRD_PARTY_NOTICES.md OFFLINE-GUARANTEE.md REPRODUCING.md; do
    install -m 644 "$repo_root/$doc" "$payload/$doc"
done
cp -a "$repo_root/examples" "$payload/examples"
install -m 644 "$patch_path" "$payload/patches/$patch_name"

copy_license() { # source-dir prefix
    local file
    for file in "$1"/LICENSE* "$1"/COPYING* "$1"/NOTICE*; do
        [ -f "$file" ] && install -m 644 "$file" "$licenses/$2-$(basename -- "$file")"
    done
    return 0
}
copy_license "$idris_source" Idris2
copy_license "$chez_source" ChezScheme
# Chez links these libraries into the scheme executable.
copy_license "$chez_source/zlib" zlib
copy_license "$chez_source/lz4" lz4

step "Writing the source manifest and SBOM"
resolved_version=${idris_version#v}
asset_name="portable-idris2-$resolved_version-$platform.tar.gz"
idris_commit=$(git -C "$idris_source" rev-parse HEAD)
chez_commit=$(git -C "$chez_source" rev-parse HEAD)
repository_commit=${GITHUB_SHA:-$(git -C "$repo_root" rev-parse HEAD)}
patch_sha=$(sha256sum "$payload/patches/$patch_name" | cut -d' ' -f1)
created=$(date -u +%Y-%m-%dT%H:%M:%SZ)
# `getconf` prints one line ("glibc 2.28"); `ldd --version | head` can fail
# under pipefail when head closes the pipe early.
glibc=$(getconf GNU_LIBC_VERSION 2>/dev/null | awk '{ print $2 }')
glibc=${glibc:-unknown}

cat >"$payload/SOURCE-MANIFEST.json" <<EOF
{
  "schema": "https://one-click-run.github.io/source-manifest/v1",
  "project": "one-click-run/portable-idris2",
  "platform": "$platform",
  "edition": "core",
  "offlineRuntime": true,
  "buildGlibc": "$glibc",
  "repositoryCommit": "$repository_commit",
  "components": [
    { "name": "Idris2", "version": "$idris_version", "commit": "$idris_commit", "source": "https://github.com/idris-lang/Idris2.git", "license": "BSD-3-Clause" },
    { "name": "ChezScheme", "version": "$chez_version", "commit": "$chez_commit", "source": "https://github.com/cisco/ChezScheme.git", "license": "Apache-2.0" }
  ],
  "patches": [
    { "path": "patches/$patch_name", "sha256": "$patch_sha" }
  ]
}
EOF

cat >"$payload/SBOM.spdx.json" <<EOF
{
  "spdxVersion": "SPDX-2.3",
  "dataLicense": "CC0-1.0",
  "SPDXID": "SPDXRef-DOCUMENT",
  "name": "portable-idris2-core-$resolved_version-$platform",
  "documentNamespace": "https://github.com/one-click-run/portable-idris2/releases/tag/toolchain/spdx/core-$platform-$idris_commit",
  "creationInfo": { "created": "$created", "creators": ["Tool: one-click-run portable-idris2 build-toolchain-linux.sh"] },
  "packages": [
    { "SPDXID": "SPDXRef-Package-Idris2", "name": "Idris2", "versionInfo": "$idris_version", "downloadLocation": "https://github.com/idris-lang/Idris2.git", "filesAnalyzed": false, "licenseConcluded": "BSD-3-Clause", "licenseDeclared": "BSD-3-Clause", "copyrightText": "NOASSERTION", "externalRefs": [{ "referenceCategory": "OTHER", "referenceType": "commit", "referenceLocator": "$idris_commit" }] },
    { "SPDXID": "SPDXRef-Package-ChezScheme", "name": "ChezScheme", "versionInfo": "$chez_version", "downloadLocation": "https://github.com/cisco/ChezScheme.git", "filesAnalyzed": false, "licenseConcluded": "Apache-2.0", "licenseDeclared": "Apache-2.0", "copyrightText": "NOASSERTION", "externalRefs": [{ "referenceCategory": "OTHER", "referenceType": "commit", "referenceLocator": "$chez_commit" }] }
  ]
}
EOF

step "Smoke-testing a relocated copy"
relocated="$build_root/relocated copy/portable idris2"
mkdir -p "$(dirname -- "$relocated")"
cp -a "$payload" "$relocated"
env -u IDRIS2_PREFIX -u CHEZ -u SCHEME -u PREFIX "$relocated/enter-portable-idris2.sh" --check
rm -rf -- "$build_root/relocated copy"

step "Creating $asset_name"
archive="$output_dir/$asset_name"
rm -f -- "$archive" "$archive.sha256"
tar --sort=name --owner=0 --group=0 --numeric-owner -C "$payload" -cf - . | gzip -9n >"$archive"
(cd "$output_dir" && sha256sum "$asset_name" >"$asset_name.sha256")
cp "$payload/SOURCE-MANIFEST.json" "$output_dir/$asset_name.source-manifest.json"
cp "$payload/SBOM.spdx.json" "$output_dir/$asset_name.spdx.json"
printf 'Created %s\nCreated %s.sha256\n' "$archive" "$archive"
