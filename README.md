# portable-idris2

在当前目录生成完整、可移动的 Idris 2 开发环境。

项目同时发布 Core 和 Full 两种环境。Core 包含 Idris 2、标准库和带线程
支持的 Chez Scheme；Full 额外包含 Pack、`idris2-lsp`、Git、MSYS2、GCC/GMP
及 RefC 工具链。两者都不会永久修改系统 `PATH`，复制或改名整个目录后仍可使用。

| 平台 | Core | Full |
| --- | --- | --- |
| Windows x86-64 | ✅ | ✅ |
| Linux x86-64 / aarch64（glibc ≥ 2.28） | ✅ | 尚未提供 |

Linux 用法见下文 [Linux](#linux)。

发布包承诺的组件在下载完成后均可离线使用。启动器不会调用 Pack、检查更新或自动下载内容。

## 这个压缩包从哪里来

Core 和 Full 都不是从维护者电脑里手工复制出来的黑盒。它们由本仓库的
PowerShell 构建脚本在干净的 Windows GitHub Actions 运行器中生成：从固定的
tag 或 commit 取得 Chez Scheme、Idris 2、Pack 和 LSP 源码，应用仓库内公开补丁，
完成自举编译，再组装、测试和压缩。Full 中的 MSYS2/GCC 工具链也会列出实际
打包的软件包版本。

现行 Core/Full 发布包所用的全部提交、补丁哈希、构建提交、公开构建记录和复现
命令都列在 [`REPRODUCING.md`](REPRODUCING.md)。自动构建的可执行定义是
[`Publish toolchain` 工作流](.github/workflows/release-toolchain.yml)，没有未公开的
本地打包步骤。

## 使用

在希望创建环境的目录中打开 PowerShell，执行：

```powershell
irm "https://raw.githubusercontent.com/one-click-run/portable-idris2/main/init.ps1" | iex
```

安装完成后，双击生成的 `OCR-portable-idris2-<版本>.cmd`。
当 Release 同时存在 Core 和 Full 时，安装器会显示选择窗口或编号菜单。
Full 版还会生成相邻的 `OCR-portable-idris2-<版本>-VSCode.cmd`。双击后会用
便携工具链打开包内 Hello World 工程，并让 Idris 2 扩展通过自包含原生代理启动
包内 LSP，不需要修改系统环境变量。代理会修正 Windows Chez 输出的 LSP 换行格式，
其可复现源码位于 `native/Launch-Idris2-LSP.c`。Full 包同时内置固定版本的
`bamboo.idris2-lsp` VSIX；入口会校验后离线安装到包内独立扩展目录，不会访问 Marketplace，
也不会读写用户的全局扩展目录。专用设置只写入包内隔离的 VS Code 用户数据目录
（`data\vscode-user-data\User\settings.json`），直接打开示例工程目录，不会修改 VS Code
用户设置或示例目录的 `.vscode/settings.json`。自定义 VS Code 位置可通过
`ONE_CLICK_RUN_VSCODE` 指向 `code.cmd` 或 `Code.exe`。

在 Windows 中使用已有编辑器时，可以自行将 Full 包的 `bin` 目录加入 `PATH`，
让编辑器运行 `idris2-lsp`。这个 CMD 入口转发到包内的 `Launch-Idris2-LSP.exe`，
由代理选择自带 Chez 和编译器目录并处理 LSP 帧格式，不依赖宿主机安装的 Scheme。
构建时会用仓库中的 `bin/idris2-lsp.cmd` 替换上游生成的入口。

VS Code 入口会在窗口中显示隔离配置的位置。首次启动时，它会在
`data\vscode-user-data\User\settings.json` 创建默认设置；以后的启动不会覆盖用户在该
配置中所做的主题、字体、快捷键等修改。若要恢复到首次启动状态，请先关闭由此入口
打开的 VS Code 窗口，再删除整个 `data\vscode-user-data` 目录并重新运行入口。

完全离线的目标机器可以先从 Release 复制 ZIP 和相邻的 `.sha256` 文件，再运行：

```powershell
.\init.ps1 -Archive .\portable-idris2-0.8.0-windows-x86_64.zip
```

也可以无交互指定 Release 资产和安装名称：

```powershell
$env:ONE_CLICK_RUN_PORTABLE_IDRIS2_SELECTED_ASSET = "portable-idris2-0.8.0-windows-x86_64.zip"
$env:ONE_CLICK_RUN_PORTABLE_IDRIS2_INSTALL_NAME = "work"
irm "https://raw.githubusercontent.com/one-click-run/portable-idris2/main/init.ps1" | iex
```

安装 Full 版：

```powershell
$env:ONE_CLICK_RUN_PORTABLE_IDRIS2_SELECTED_ASSET = "portable-idris2-full-0.8.0-windows-x86_64.zip"
irm "https://raw.githubusercontent.com/one-click-run/portable-idris2/main/init.ps1" | iex
```

## Linux

在希望创建环境的目录中执行：

```sh
curl -fsSL "https://raw.githubusercontent.com/one-click-run/portable-idris2/main/init.sh" | sh
```

安装器自动选择与本机架构（x86-64 或 aarch64）对应的 Core 包，校验 SHA-256，
解压后先编译运行一次 Hello World 自检，再放到 `OCR-portable-idris2-<版本>`。
只需要 `curl`、`tar` 和 `sha256sum`，不需要 root 权限，也不会写入该目录以外的位置。

使用方式三选一：

```sh
# 1. 进入一个已配置好的子 shell，exit 退出
./OCR-portable-idris2-0.8.0/enter-portable-idris2.sh

# 2. 在当前 shell 中启用
eval "$(./OCR-portable-idris2-0.8.0/enter-portable-idris2.sh --print-env)"

# 3. 把启动器链接进 PATH，任何 shell 和编辑器都能直接调用 idris2
ln -s "$PWD/OCR-portable-idris2-0.8.0/bin/idris2" ~/.local/bin/idris2
```

`bin/idris2` 总是根据自身位置（会解析符号链接）选择包内的编译器、标准库和
Chez Scheme，不受外部 `IDRIS2_PREFIX`、`CHEZ` 影响。编译出的程序通过包内
Scheme 运行，在环境外也可以直接执行；整个目录移动后，在环境内重新编译即可。

离线安装时，把 `.tar.gz` 和相邻的 `.sha256` 一起复制到目标机器：

```sh
sh init.sh --archive ./portable-idris2-0.8.0-linux-x86_64.tar.gz
```

Linux 包由 `scripts/build-toolchain-linux.sh` 在 AlmaLinux 8 容器中从固定 tag
构建，并应用一个公开补丁 `patches/idris2-linux-portable-launcher.patch`：上游生成的
程序启动脚本通过已编译文件的 `#!` 行执行 Chez，而该行写死了构建机上的绝对路径，
内核还会在路径中的第一个空格处截断它。补丁改为由启动脚本显式调用
`"$CHEZ" --program`，并在未设置 `CHEZ` 时回退到编译时所用的 Scheme。补丁同时给
Chez 版本探测命令中的 Scheme 路径加上引号；上游未加引号，路径含空格时探测会静默失败，
`C__collect_safe` 外部调用随之被降级为普通 C 调用。

在本地自行构建（内存不足 4 GB 时加 `--low-memory`）：

```sh
./scripts/build-toolchain-linux.sh            # 需要 git、make、gcc 和 GMP 头文件
./scripts/test-installed-toolchain.sh .build-linux/payload
```

## 特性

- 单脚本安装，普通用户不需要预装构建工具。
- 工具链和 SHA-256 校验文件由本组织的 GitHub Release 托管。
- 安装器在解压前强制校验 SHA-256。
- `IDRIS2_PREFIX`、Chez 路径和用户数据都由启动器动态设置。
- 工具链不包含写死的安装目录；整个文件夹可以复制、改名和删除。
- GitHub Actions 依照 Idris 2 官方 Windows CI，从固定版本源码完成自举。
- 每个发布包内含精确提交来源清单 `SOURCE-MANIFEST.json`、SPDX SBOM 和离线能力说明。

## 环境内容

- Idris 2 编译器及标准库
- 带线程支持的 Chez Scheme
- Chez 后端所需的 MinGW 运行库
- `examples/hello/Main.idr` 示例

Full 版另外包含：

- Pack 及与 Idris 2 `v0.8.0` 对应的固定 package collection
- `idris2-lsp` 及其依赖和源码索引
- 可移动的 MSYS2、Git、Bash、Make、GCC 与 GMP 开发环境
- 可直接使用的 RefC 后端
- 位于便携目录内的 Pack 配置、状态、包缓存和 Git 配置

Pack 上游尚未正式维护原生 Windows 支持。本项目对固定 Pack 提交应用了一个
仓库内可审计的最小补丁，避免 `cmd.exe` 将 `mkdir -p` 误解析为不兼容的
内置命令。Idris 2 补丁则让 Windows 能识别 RefC 数据目录，并正确引用带空格的编译路径。
两份补丁均位于 `patches/`，其 SHA-256 会写入每个发布包的来源清单。

Full 中的 LSP 只从 collection 锁定的 `LSP-lib` 和 `idris2-lsp` 两个提交构建，构建过程不会让 Pack 遍历或缓存整个远端包集合。`pack install` 安装发布包以外的第三方包属于用户明确发起的联网操作，不在离线承诺范围内。完整边界见 [OFFLINE-GUARANTEE.md](OFFLINE-GUARANTEE.md)。

进入环境后可以运行：

```console
idris2 --version
idris2 examples\hello\Main.idr -o hello
build\exec\hello.cmd
```

Full 版还可以运行：

```console
pack help
idris2-lsp
idris2 --cg refc examples\hello\Main.idr -o hello-refc
build\exec\hello-refc.exe
```

## 维护者发布工具链

1. 打开仓库的 **Actions** 页面。
2. 选择 **Publish toolchain**。
3. 输入 Idris 2 与 Chez Scheme 版本，或保留默认值。
4. 运行工作流。

工作流将构建 Chez Scheme、从官方 bootstrap 源码自举 Idris 2、从锁定提交构建 Pack
及 LSP、收集 MSYS2/MinGW 工具链、执行 Chez 与 RefC 迁移测试、生成两种 ZIP
和 SHA-256，生成来源清单与 SBOM，执行本地归档离线安装测试，并上传到固定的 `toolchain` Release。发布后还会重新运行公开的
一行安装器验证 Core 与 Full。

构建原理见 [BUILDING.md](BUILDING.md)，现行版本的精确来源、复现命令和限制见 [REPRODUCING.md](REPRODUCING.md)。本项目承诺“可审计、可重建”，暂不宣称不同机器构建出的 ZIP 能逐字节一致。

## 安全与来源

在线模式下，安装器只从 `one-click-run/portable-idris2` Release 下载工具链；离线模式接受本地 ZIP。两种模式都要求相邻
的 SHA-256 文件存在且匹配。上游来源及许可证见
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

## 许可证

本仓库中的安装、启动和构建脚本采用 MIT 许可证。打包的第三方项目继续
使用各自的上游许可证。

