param(
  [string]$GeneratorExecutable = 'flutter_rust_bridge_codegen',
  [string]$FlutterExecutable = 'flutter'
)

$ErrorActionPreference = 'Stop'
$repositoryRoot = Split-Path -Parent $PSScriptRoot
$generator = Get-Command $GeneratorExecutable -ErrorAction Stop
$flutter = Get-Command $FlutterExecutable -ErrorAction Stop
$version = & $generator.Source --version
if ($LASTEXITCODE -ne 0 -or $version -notmatch '\b2\.13\.0\b') {
  throw 'flutter_rust_bridge_codegen 2.13.0 is required.'
}

$previousPath = $env:PATH
Push-Location $repositoryRoot
try {
  $env:PATH = "$(Split-Path -Parent $flutter.Source);$previousPath"
  & $generator.Source generate --config-file flutter_rust_bridge.yaml
  if ($LASTEXITCODE -ne 0) {
    throw 'Flutter Rust bridge generation failed.'
  }
  cargo fmt --package jingshuge-engine
  if ($LASTEXITCODE -ne 0) {
    throw 'Rust bridge formatting failed.'
  }
}
finally {
  $env:PATH = $previousPath
  Pop-Location
}
