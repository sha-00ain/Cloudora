# Packages and verifies the Windows release bundle.
#
#  1. checks that every file the app needs at run time is present,
#  2. loads tdjson.dll with its dependencies and resolves the TDLib JSON
#     entry points (proves the native library actually loads),
#  3. adds the app-local Visual C++ runtime so the ZIP runs on a clean
#     Windows 10 machine,
#  4. writes dist\cloudora-windows-x64.zip and verifies its contents.
param(
  [string]$ReleaseDir = 'build\windows\x64\runner\Release',
  [string]$Out = 'dist\cloudora-windows-x64.zip'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Fail([string]$Message) {
  Write-Host "::error::$Message"
  throw $Message
}

. (Join-Path $PSScriptRoot '../native/WindowsDependencies.ps1')

$ReleaseDir = (Resolve-Path $ReleaseDir).Path

# ---- 1. required files -------------------------------------------------------------
$required = @(
  'cloudora.exe', 'flutter_windows.dll', 'tdjson.dll',
  'data\icudtl.dat', 'data\app.so', 'data\flutter_assets'
)
foreach ($r in $required) {
  if (-not (Test-Path (Join-Path $ReleaseDir $r))) { Fail "Release bundle is missing $r." }
}
# vcpkg's zlib DLL is called z.dll (older ports: zlib1.dll), so zlib is not
# matched by name here; the dependency re-check in step 3 proves that every DLL
# tdjson.dll imports (zlib included) is present.
foreach ($pattern in 'libssl-*.dll', 'libcrypto-*.dll') {
  if (-not (Get-ChildItem $ReleaseDir -Filter $pattern)) { Fail "Release bundle is missing $pattern (TDLib dependency)." }
}
if (-not (Get-ChildItem $ReleaseDir -Filter '*_plugin.dll')) {
  Fail 'No Flutter plugin DLL found in the bundle (secure storage / path_provider expected).'
}

# ---- 2. the native library must load and expose the JSON API --------------------------
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class CloudoraNative {
  [DllImport("kernel32", SetLastError = true, CharSet = CharSet.Unicode)]
  public static extern bool SetDllDirectoryW(string path);
  [DllImport("kernel32", SetLastError = true, CharSet = CharSet.Unicode)]
  public static extern IntPtr LoadLibraryW(string path);
  [DllImport("kernel32", CharSet = CharSet.Ansi)]
  public static extern IntPtr GetProcAddress(IntPtr module, string name);
}
'@
[void][CloudoraNative]::SetDllDirectoryW($ReleaseDir)
$module = [CloudoraNative]::LoadLibraryW((Join-Path $ReleaseDir 'tdjson.dll'))
if ($module -eq [IntPtr]::Zero) {
  Fail ("tdjson.dll failed to load (Win32 error {0})." -f [Runtime.InteropServices.Marshal]::GetLastWin32Error())
}
foreach ($sym in 'td_create_client_id', 'td_send', 'td_receive', 'td_execute') {
  if ([CloudoraNative]::GetProcAddress($module, $sym) -eq [IntPtr]::Zero) { Fail "tdjson.dll does not export $sym." }
}
Write-Host 'tdjson.dll loads and exports the TDLib JSON API.'

# ---- 3. app-local Visual C++ runtime ----------------------------------------------------
$crt = @()
$vsRoot = Join-Path ${env:ProgramFiles} 'Microsoft Visual Studio'
if (Test-Path $vsRoot) {
  $crtDir = Get-ChildItem $vsRoot -Recurse -Directory -Filter 'Microsoft.VC14*.CRT' -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match '\\x64\\' } | Select-Object -First 1
  if ($crtDir) { $crt = Get-ChildItem $crtDir.FullName -Filter *.dll }
}
if (-not $crt) {
  Write-Host 'Visual Studio redistributable folder not found; falling back to System32 copies.'
  $crt = 'vcruntime140.dll', 'vcruntime140_1.dll', 'msvcp140.dll' |
    ForEach-Object { Get-Item (Join-Path $env:SystemRoot "System32\$_") -ErrorAction SilentlyContinue }
}
if (-not $crt) { Fail 'Could not locate the Visual C++ runtime DLLs to bundle.' }
foreach ($f in $crt) { Copy-Item $f.FullName $ReleaseDir -Force }
Write-Host ('Bundled VC++ runtime: ' + (($crt | ForEach-Object Name) -join ', '))

# Strict re-check of what actually ships. Windows API sets (api-ms-win-crt-*)
# and ucrtbase.dll are OS components and are intentionally not bundled; the
# VC++ runtime must now sit next to the exe; anything else must be bundled or a
# real System32 DLL.
$dumpbin = Find-Dumpbin
if (-not $dumpbin) { Fail 'dumpbin.exe not found (Visual Studio C++ tools missing).' }
$native = @(Get-ChildItem $ReleaseDir -Filter *.dll |
    Where-Object { $_.Name -in @('tdjson.dll') -or $_.Name -like 'libssl-*' -or $_.Name -like 'libcrypto-*' -or $_.Name -like 'z*.dll' } |
    ForEach-Object { $_.FullName })
$problems = @(Test-LibraryDependencies -Dumpbin $dumpbin -Libraries $native `
    -BundleDir $ReleaseDir -SystemDir (Join-Path $env:SystemRoot 'System32') -RuntimeMustBeBundled)
if ($problems.Count -gt 0) { Fail ($problems -join '; ') }
Write-Host 'All native dependencies are accounted for.'

# ---- 4. zip + verify --------------------------------------------------------------------------
New-Item -ItemType Directory -Force (Split-Path $Out) | Out-Null
if (Test-Path $Out) { Remove-Item $Out -Force }
Compress-Archive -Path (Join-Path $ReleaseDir '*') -DestinationPath $Out -CompressionLevel Optimal

Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::OpenRead((Resolve-Path $Out).Path)
try {
  $names = $zip.Entries | ForEach-Object { $_.FullName -replace '\\', '/' }
  foreach ($r in 'cloudora.exe', 'flutter_windows.dll', 'tdjson.dll', 'data/icudtl.dat', 'data/app.so') {
    if ($names -notcontains $r) { Fail "ZIP does not contain $r." }
  }
  Write-Host ("ZIP contains {0} entries." -f $names.Count)
} finally {
  $zip.Dispose()
}
$item = Get-Item $Out
Write-Host ("{0}  {1:N1} MB  sha256={2}" -f $item.Name, ($item.Length / 1MB), (Get-FileHash $Out -Algorithm SHA256).Hash.ToLower())
