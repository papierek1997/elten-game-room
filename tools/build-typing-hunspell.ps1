param([Parameter(Mandatory=$true)][string]$Source, [Parameter(Mandatory=$true)][string]$Output, [string[]]$CompilerFlags = @())
$ErrorActionPreference = 'Stop'
$compiler = (Get-Command g++ -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$headers = (Resolve-Path -LiteralPath (Join-Path $Source 'src/hunspell')).Path
$tempRoot = (Get-Item -LiteralPath ([IO.Path]::GetTempPath())).FullName
$leaf = 'pg-hunspell-' + [Guid]::NewGuid().ToString('N')
$build = New-Item -ItemType Directory -Path (Join-Path $tempRoot $leaf)
try {
  # Compile from an isolated flat copy so quoted includes see the patched
  # header everywhere. File.Copy copies the contents, not a writable link.
  foreach ($file in Get-ChildItem -LiteralPath $headers -File) {
    if ($file.Extension -in '.cxx', '.h', '.hxx') {
      [IO.File]::Copy($file.FullName, (Join-Path $build.FullName $file.Name))
    }
  }
  $header = Join-Path $build.FullName 'affixmgr.hxx'
  $text = [IO.File]::ReadAllText($header)
  if (!$text.Contains('friend class ManiaWordExporter;')) {
    if (!$text.Contains('class AffixMgr {')) { throw 'Unsupported Hunspell source' }
    $text = $text.Replace('class AffixMgr {', "class AffixMgr {`n  friend class ManiaWordExporter; // Local build-time enumeration access only.")
    [IO.File]::WriteAllText($header, $text, [Text.UTF8Encoding]::new($false))
  }
  [IO.File]::WriteAllText((Join-Path $build.FullName 'hunvisapi.h'), "#pragma once`n#define LIBHUNSPELL_DLL_EXPORTED`n")
  $native = Get-ChildItem -LiteralPath $build.FullName -Filter '*.cxx' -File | ForEach-Object { $_.FullName }
  & $compiler -std=c++17 -O2 -DHUNSPELL_STATIC -static-libgcc -static-libstdc++ @CompilerFlags "-I$($build.FullName)" (Join-Path $PSScriptRoot 'support/typing_hunspell_export.cxx') @native -o $Output
  if ($LASTEXITCODE -ne 0) { throw 'Hunspell exporter build failed' }
} finally {
  $scratch = Get-Item -LiteralPath $build.FullName
  if ($scratch.Name -eq $leaf -and $scratch.Parent.FullName -eq $tempRoot.TrimEnd('\', '/') -and
      !($scratch.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    Get-ChildItem -LiteralPath $scratch.FullName -File -Force | Remove-Item -Force
    Remove-Item -LiteralPath $scratch.FullName -Force
  }
}
