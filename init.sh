#!/bin/sh
# Install a portable Idris 2 toolchain for Linux into the current directory.
#
#   curl -fsSL https://raw.githubusercontent.com/one-click-run/portable-idris2/main/init.sh | sh
#
# Offline installation from a release archive and its adjacent .sha256 file:
#
#   sh init.sh --archive ./portable-idris2-0.8.0-linux-x86_64.tar.gz
#
# Options may also be given through the same environment variables as init.ps1:
#   ONE_CLICK_RUN_PORTABLE_IDRIS2_SELECTED_ASSET  release asset to install
#   ONE_CLICK_RUN_PORTABLE_IDRIS2_INSTALL_NAME    folder suffix (default: version)
#   ONE_CLICK_RUN_PORTABLE_IDRIS2_REPOSITORY      default one-click-run/portable-idris2
#   ONE_CLICK_RUN_PORTABLE_IDRIS2_RELEASE_TAG     default toolchain
#   ONE_CLICK_RUN_PORTABLE_IDRIS2_ARCHIVE         local archive (offline mode)
#   ONE_CLICK_RUN_PORTABLE_IDRIS2_CHECKSUM        its .sha256 file (default: archive.sha256)
#   ONE_CLICK_RUN_PORTABLE_IDRIS2_FORCE=1         replace an existing installation

set -eu

selected_asset=${ONE_CLICK_RUN_PORTABLE_IDRIS2_SELECTED_ASSET-}
install_name=${ONE_CLICK_RUN_PORTABLE_IDRIS2_INSTALL_NAME-}
repository=${ONE_CLICK_RUN_PORTABLE_IDRIS2_REPOSITORY:-one-click-run/portable-idris2}
release_tag=${ONE_CLICK_RUN_PORTABLE_IDRIS2_RELEASE_TAG:-toolchain}
archive=${ONE_CLICK_RUN_PORTABLE_IDRIS2_ARCHIVE-}
checksum=${ONE_CLICK_RUN_PORTABLE_IDRIS2_CHECKSUM-}
force=${ONE_CLICK_RUN_PORTABLE_IDRIS2_FORCE-}

while [ $# -gt 0 ]; do
    case "$1" in
        --asset) selected_asset=$2; shift 2 ;;
        --name) install_name=$2; shift 2 ;;
        --archive) archive=$2; shift 2 ;;
        --checksum) checksum=$2; shift 2 ;;
        --force) force=1; shift ;;
        *) printf 'init.sh: unknown argument: %s\n' "$1" >&2; exit 1 ;;
    esac
done

step() { printf '==> %s\n' "$*"; }
die() { printf 'init.sh: %s\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = Linux ] || die "this installer supports Linux only; on Windows use init.ps1"
case "$(uname -m)" in
    x86_64|amd64) arch=x86_64 ;;
    aarch64|arm64) arch=aarch64 ;;
    *) die "unsupported architecture: $(uname -m) (supported: x86_64, aarch64)" ;;
esac
asset_pattern="^portable-idris2-.*-linux-$arch\\.tar\\.gz\$"

if command -v sha256sum >/dev/null; then
    sha256() { sha256sum "$1" | cut -d' ' -f1; }
elif command -v shasum >/dev/null; then
    sha256() { shasum -a 256 "$1" | cut -d' ' -f1; }
else
    die "sha256sum or shasum is required to verify the download"
fi
command -v tar >/dev/null || die "tar is required"

json_strings() { # key: print each "key": "value" string value from JSON on stdin
    grep -o "\"$1\": *\"[^\"]*\"" | sed 's/^"[^"]*": *"//; s/"$//'
}

download() { # url destination
    curl --fail --location --retry 8 --retry-delay 2 --retry-all-errors \
        --continue-at - --output "$2" "$1" ||
        die "download failed: $1"
}

install_base=$(pwd)
local_archive=""
local_checksum=""
release_json=""

if [ -n "$archive" ]; then
    [ -f "$archive" ] || die "archive not found: $archive"
    local_archive=$(cd -- "$(dirname -- "$archive")" && pwd)/$(basename -- "$archive")
    asset=$(basename -- "$local_archive")
    printf '%s\n' "$asset" | grep -Eq "$asset_pattern" ||
        die "$asset is not a portable Idris 2 Linux $arch release asset"
    [ -n "$checksum" ] || checksum="$local_archive.sha256"
    [ -f "$checksum" ] || die "checksum file not found: $checksum"
    local_checksum=$checksum
    step "Using the local release archive $asset"
else
    command -v curl >/dev/null || die "curl is required to download the toolchain"
    step "Reading the $release_tag release from $repository"
    release_json=$(curl --fail --silent --show-error --location \
        -H "Accept: application/vnd.github+json" -H "User-Agent: one-click-run-portable-idris2" \
        "https://api.github.com/repos/$repository/releases/tags/$release_tag") ||
        die "could not read the release"
    # The API returns minified JSON on one line, so extract every field match
    # rather than one per line.
    assets=$(printf '%s\n' "$release_json" | json_strings name | grep -E "$asset_pattern" || true)
    [ -n "$assets" ] || die "the release has no Linux $arch toolchain yet"

    if [ -n "$selected_asset" ]; then
        printf '%s\n' "$assets" | grep -Fxq "$selected_asset" ||
            die "the release does not contain asset: $selected_asset"
        asset=$selected_asset
    elif [ "$(printf '%s\n' "$assets" | wc -l)" -eq 1 ]; then
        asset=$assets
    else
        # stdin is the script itself under `curl | sh`, so ask on the terminal.
        [ -r /dev/tty ] || die "several toolchains are available; set ONE_CLICK_RUN_PORTABLE_IDRIS2_SELECTED_ASSET"
        printf 'Available toolchains:\n'
        printf '%s\n' "$assets" | awk '{ printf "  [%d] %s\n", NR, $0 }'
        printf 'Enter a number: '
        read -r choice </dev/tty
        case "$choice" in ''|*[!0-9]*) die "invalid selection" ;; esac
        asset=$(printf '%s\n' "$assets" | sed -n "${choice}p")
        [ -n "$asset" ] || die "invalid selection"
    fi
fi

version_label=$(printf '%s\n' "$asset" | sed -e 's/^portable-idris2-//' -e "s/-linux-$arch\\.tar\\.gz\$//")
[ -n "$install_name" ] || install_name=$version_label
case "$install_name" in
    ''|*[!A-Za-z0-9._-]*) die "the install name may contain only letters, digits, dots, underscores and hyphens" ;;
esac

folder_name="OCR-portable-idris2-$install_name"
destination="$install_base/$folder_name"
if [ -e "$destination" ]; then
    [ "$force" = 1 ] || die "$folder_name already exists; choose another name or set ONE_CLICK_RUN_PORTABLE_IDRIS2_FORCE=1"
    rm -rf -- "$destination"
fi

asset_url() { # name
    printf '%s\n' "$release_json" | json_strings browser_download_url |
        awk -v name="$1" 'substr($0, length($0) - length(name)) == "/" name { print; exit }'
}

work="$install_base/.$folder_name.installing"
staging="$work/payload"
mkdir -p "$work"
rm -rf -- "$staging"
mkdir "$staging"
complete=0
cleanup() {
    if [ "$complete" = 1 ]; then
        rm -rf -- "$work"
    else
        rm -rf -- "$staging"
        if [ -z "$local_archive" ] && [ -f "$work/$asset" ]; then
            printf 'init.sh: installation failed; the download was kept in %s so the next run can resume.\n' "$work" >&2
        fi
    fi
}
trap cleanup EXIT

if [ -n "$local_archive" ]; then
    step "Verifying the local release files"
    archive_for_install=$local_archive
    checksum_for_install=$local_checksum
else
    archive_url=$(asset_url "$asset")
    checksum_url=$(asset_url "$asset.sha256")
    [ -n "$checksum_url" ] || die "missing checksum file $asset.sha256; refusing to install an unverified toolchain"
    archive_for_install="$work/$asset"
    checksum_for_install="$work/$asset.sha256"
    cached_ok=0
    if [ -f "$archive_for_install" ] && [ -f "$checksum_for_install" ]; then
        step "Checking the previously downloaded archive"
        cached=$(grep -oiE '[0-9a-f]{64}' "$checksum_for_install" | head -n1 | tr 'A-F' 'a-f')
        [ -n "$cached" ] && [ "$(sha256 "$archive_for_install")" = "$cached" ] && cached_ok=1
    fi
    if [ "$cached_ok" = 1 ]; then
        step "Reusing the verified download $asset"
    else
        step "Downloading $asset"
        download "$archive_url" "$archive_for_install"
        rm -f -- "$checksum_for_install"
        download "$checksum_url" "$checksum_for_install"
    fi
fi

expected=$(grep -oiE '[0-9a-f]{64}' "$checksum_for_install" | head -n1 | tr 'A-F' 'a-f')
[ -n "$expected" ] || die "could not parse the SHA-256 checksum file"
actual=$(sha256 "$archive_for_install")
[ "$actual" = "$expected" ] || die "SHA-256 verification failed: expected $expected but got $actual"

step "Extracting the toolchain"
tar -xzf "$archive_for_install" -C "$staging"
[ -x "$staging/enter-portable-idris2.sh" ] || die "the toolchain archive has an invalid layout"
step "Checking the extracted toolchain"
"$staging/enter-portable-idris2.sh" --check || die "the extracted toolchain failed its self-check"
mv -- "$staging" "$destination"

hello="$destination/examples/hello"
if [ -d "$hello" ] && [ ! -e "$hello/.git" ] && command -v git >/dev/null; then
    if git -c init.defaultBranch=main -C "$hello" init -q; then
        git -C "$hello" add -A
        git -C "$hello" -c user.name="Portable Idris 2" -c user.email="portable-idris2@localhost" \
            commit -q -m "Initial hello example" || true
    fi
fi
complete=1

step "Installation complete"
printf 'Enter the environment:\n  %s/enter-portable-idris2.sh\n' "$destination"
printf 'Or use idris2 from any shell by linking the launcher into your PATH, for example:\n  ln -s %s/bin/idris2 ~/.local/bin/idris2\n' "$destination"
