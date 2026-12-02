# Third-party notices

Release archives produced by this repository redistribute the following
open-source projects:

- [Idris 2](https://github.com/idris-lang/Idris2) — BSD-3-Clause
- [Chez Scheme](https://github.com/cisco/ChezScheme) — Apache-2.0
- [Pack](https://github.com/stefan-hoeck/idris2-pack) — BSD-3-Clause
- [idris2-lsp](https://github.com/idris-community/idris2-lsp) and
  [LSP-lib](https://github.com/idris-community/LSP-lib) — BSD-3-Clause
- [Git for MSYS2](https://packages.msys2.org/packages/git) and the MSYS2 base
  environment — their respective upstream licenses
- MinGW-w64/GCC runtime libraries required by the Windows binaries — their
  respective upstream licenses, including the GCC Runtime Library Exception
- [Idris 2 Language Server Extension for VS Code](https://github.com/bamboo/idris2-lsp-vscode) — MIT
- [zlib](https://zlib.net/) — Zlib, and [LZ4](https://github.com/lz4/lz4) — BSD-2-Clause;
  both are linked into the Chez Scheme executable of the Linux archives

The build copies the license files shipped by Idris 2 and Chez Scheme (and, for
Linux, zlib and LZ4) into the archive under `third-party-licenses`. This project does not claim ownership of
those projects.

The pinned VSIX is hosted in this organization's `vscode-extensions` Release.
Its exact version, SHA-256, and upstream project are recorded in
`SOURCE-MANIFEST.json`.

