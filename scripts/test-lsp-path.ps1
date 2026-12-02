param(
    [Parameter(Mandatory = $true)]
    [string]$Root
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$rootPath = (Resolve-Path -LiteralPath $Root).Path
$nodePath = (Get-Command node.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$variables = @("PATH", "IDRIS2_PREFIX", "CHEZ", "SCHEME")
$previous = @{}
foreach ($name in $variables) {
    $previous[$name] = [Environment]::GetEnvironmentVariable($name, "Process")
}

$temporaryRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$temporaryDirectory = Join-Path $temporaryRoot ("portable-idris2-lsp-path-" + [guid]::NewGuid().ToString("N"))
$fakeScheme = Join-Path $temporaryDirectory "scheme.cmd"
try {
    New-Item -ItemType Directory -Path $temporaryDirectory | Out-Null
    Set-Content -LiteralPath $fakeScheme -Encoding ASCII -Value @(
        "@echo off",
        "echo The LSP launcher used the deliberately wrong scheme from PATH. 1>&2",
        "exit /b 91"
    )
    $env:PATH = @(
        (Join-Path $rootPath "bin"),
        $temporaryDirectory,
        (Join-Path $env:SystemRoot "System32"),
        $env:SystemRoot,
        (Join-Path $env:SystemRoot "System32\Wbem")
    ) -join ';'
    $env:IDRIS2_PREFIX = Join-Path $temporaryDirectory "wrong-idris-prefix"
    $env:CHEZ = "wrong-chez-for-lsp-test"
    $env:SCHEME = "wrong-scheme-for-lsp-test"

    & $nodePath (Join-Path $PSScriptRoot "test-lsp-hover.js") `
        "idris2-lsp" `
        (Join-Path $rootPath "examples\hello") `
        (Join-Path $rootPath "examples\hello\Main.idr")
    if ($LASTEXITCODE -ne 0) { throw "Idris 2 LSP failed with only portable bin and an incorrect Scheme environment." }
} finally {
    foreach ($name in $variables) {
        if ($null -eq $previous[$name]) {
            Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue
        } else {
            [Environment]::SetEnvironmentVariable($name, $previous[$name], "Process")
        }
    }
    $resolvedDirectory = [IO.Path]::GetFullPath($temporaryDirectory)
    $expectedParent = $temporaryRoot.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
    if (-not $resolvedDirectory.StartsWith($expectedParent, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to remove a temporary directory outside the system temporary directory."
    }
    if (Test-Path -LiteralPath $fakeScheme -PathType Leaf) { Remove-Item -LiteralPath $fakeScheme }
    if (Test-Path -LiteralPath $resolvedDirectory -PathType Container) { [IO.Directory]::Delete($resolvedDirectory, $false) }
}

Write-Host "Idris 2 LSP bare command works without the portable environment." -ForegroundColor Green
