# Building and auditing a release

For the exact inputs, public build log, Chinese step-by-step explanation, audit
commands, and reproduction entry point for the current Core and Full releases,
see [`REPRODUCING.md`](REPRODUCING.md).

Core is built from pinned Idris 2 and Chez Scheme release tags by
`scripts/build-toolchain.ps1`. Full is assembled by
`scripts/build-full-toolchain.ps1` from exact Pack, collection, LSP-lib, and
idris2-lsp commits. Repository patches live under `patches/` and are applied by
the build script rather than hidden in a prebuilt binary.

Each archive contains `SOURCE-MANIFEST.json`, `SBOM.spdx.json`, third-party
notices and licenses, and `OFFLINE-GUARANTEE.md`. The manifest and SBOM are also
published as separate Release assets.

Source tags such as `v0.8.0-r1` identify packaging revisions for the pinned
Idris release. The fixed `toolchain` Release is refreshed with the rebuilt
archives; its build source and each manifest's `repositoryCommit` identify the
recipe used. A packaging revision leaves the upstream compiler version unchanged.

The Full build also compiles `native/Launch-Idris2-LSP.c` with the GCC included
in the bundled MSYS2 tree. Chez on Windows emits LF-only LSP headers, while VS
Code requires the protocol's CRLF framing. The native proxy launches the exact
bundled Scheme program, preserves stdin and JSON bodies byte-for-byte, and only
canonicalizes LSP headers. Its exact source is retained in the ZIP under
`sources/`; source and executable SHA-256 values are recorded in the manifest.
Full also fetches the pinned VSIX declared by `vscode-extensions/manifest.json`
from this organization's input Release, verifies its SHA-256, and stores it in
the payload. No extension download occurs at runtime.

After compiling the native proxy, the Full build replaces the upstream
`bin/idris2-lsp.cmd` with the repository's wrapper of the same name. It routes
PATH-based invocations through the proxy so that the bundled Chez and Idris
prefix are selected even outside the portable shell. The installed-toolchain
test checks this entry with a deliberately invalid Scheme command and compiler
prefix in the inherited environment.

The normal rebuild command is:

```powershell
.\scripts\build-full-toolchain.ps1 `
  -IdrisVersion v0.8.0 -ChezVersion v10.4.1 `
  -PackCollection nightly-251031 `
  -PackCommit cb842e66c7e9834fae9cdf05ba33ca64fbec949f `
  -PackDbCommit 69ddc094a218941bba5516828c2ee1dfdcc640f5
```

The recipe is intended to be auditable and rebuildable. It deliberately does
not claim byte-for-byte reproducibility across machines. Upstream network URLs
can disappear; the exact commits, checksums, patches, and published runtime ZIP
remain sufficient to audit what an existing release contains. Preserved source
inputs can be substituted for the same commits without changing the recipe.

## Linux

The Linux Core archive is built by `scripts/build-toolchain-linux.sh` on the
machine's own architecture (x86_64 or aarch64). It needs git, make, a C
compiler and GMP headers (`libgmp-dev`, or `--gmp-prefix DIR`):

```sh
./scripts/build-toolchain-linux.sh --idris-version v0.8.0 --chez-version v10.4.1
./scripts/test-installed-toolchain.sh .build-linux/payload
```

It applies `patches/idris2-linux-portable-launcher.patch` so that generated
launchers run Chez explicitly instead of relying on the `#!` line of the
compiled program, which holds the build machine's absolute Scheme path and
breaks on relocation or on paths containing spaces. The same patch quotes the
Scheme path in the compiler's `chez --version` probe; upstream leaves it
unquoted, so on such paths the probe silently fails and `C__collect_safe`
foreign calls are downgraded to plain C calls. The compiler launcher in
the archive is the repository's `linux/idris2`, which selects the bundled
prefix and Scheme relative to its own location.

On machines with less than about 4 GB of free memory, pass `--low-memory`. It
makes Chez collect garbage aggressively and, if the compiler's final native
compilation runs out of memory, repeats that step on its own. The archive
contents are unchanged.
