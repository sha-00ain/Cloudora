# Builds tdjson.dll (x64) from the pinned TDLib commit, following TDLib's
# official Windows build recipe (vcpkg for gperf/OpenSSL/zlib + CMake + MSVC).
# Output: <OutDir>\tdjson.dll plus the OpenSSL/zlib DLLs it needs,
#         BUILD_INFO.txt and SHA256SUMS.
#
# Runs on a GitHub-hosted windows-2022 runner (Visual Studio 2022 + vcpkg
# are preinstalled there).
param(
  [string]$OutDir = ''
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Fail([string]$Message) {
  Write-Host "::error::$Message"
  throw $Message
}
function Invoke-Checked([scriptblock]$Command, [string]$What) {
  & $Command
  if ($LASTEXITCODE -ne 0) { Fail "$What failed (exit code $LASTEXITCODE)." }
}

$Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if (-not $OutDir) { $OutDir = Join-Path $Root 'native\out\windows-x64' }

# ---- read pins ------------------------------------------------------------
$pins = @{}
Get-Content (Join-Path $Root 'native\pins.env') |
  Where-Object { $_ -match '^\s*[A-Z_0-9]+=' } |
  ForEach-Object {
    $kv = $_ -split '=', 2
    $pins[$kv[0].Trim()] = $kv[1].Trim()
  }
foreach ($k in 'TDLIB_VERSION', 'TDLIB_COMMIT', 'VCPKG_TRIPLET') {
  if (-not $pins.ContainsKey($k)) { Fail "native/pins.env is missing $k." }
}

# ---- fetch the exact pinned TDLib commit ------------------------------------
$src = Join-Path $Root 'native\src\td'
if (-not (Test-Path (Join-Path $src '.git'))) {
  New-Item -ItemType Directory -Force $src | Out-Null
  Invoke-Checked { git init -q $src } 'git init'
  Invoke-Checked { git -C $src remote add origin https://github.com/tdlib/td.git } 'git remote add'
}
Invoke-Checked { git -C $src fetch --depth 1 origin $pins.TDLIB_COMMIT } 'git fetch'
Invoke-Checked { git -C $src checkout -q --detach FETCH_HEAD } 'git checkout'
$actual = (git -C $src rev-parse HEAD).Trim()
if ($actual -ne $pins.TDLIB_COMMIT) { Fail "TDLib checkout is $actual, expected $($pins.TDLIB_COMMIT)." }
$declared = Select-String -Path (Join-Path $src 'CMakeLists.txt') `
  -Pattern "project\(TDLib VERSION $([regex]::Escape($pins.TDLIB_VERSION)) " -Quiet
if (-not $declared) { Fail "TDLib CMakeLists.txt does not declare version $($pins.TDLIB_VERSION)." }

# ---- dependencies via vcpkg (as in TDLib's README) ---------------------------
$vcpkg = $env:VCPKG_INSTALLATION_ROOT
if (-not $vcpkg) { $vcpkg = 'C:\vcpkg' }
if (-not (Test-Path "$vcpkg\vcpkg.exe")) { Fail "vcpkg not found at $vcpkg." }
$triplet = $pins.VCPKG_TRIPLET
Invoke-Checked {
  & "$vcpkg\vcpkg.exe" install "gperf:$triplet" "openssl:$triplet" "zlib:$triplet"
} 'vcpkg install'

# ---- configure + build the tdjson target --------------------------------------
$build = Join-Path $src 'build'
New-Item -ItemType Directory -Force $build | Out-Null
$toolchain = ($vcpkg -replace '\\', '/') + '/scripts/buildsystems/vcpkg.cmake'
Push-Location $build
try {
  Invoke-Checked {
    cmake -A x64 "-DCMAKE_TOOLCHAIN_FILE=$toolchain" "-DVCPKG_TARGET_TRIPLET=$triplet" ..
  } 'cmake configure'
  Invoke-Checked { cmake --build . --target tdjson --config Release --parallel } 'cmake build'
} finally {
  Pop-Location
}

$dll = Join-Path $build 'Release\tdjson.dll'
if (-not (Test-Path $dll)) { Fail "Build finished but $dll does not exist." }

# ---- collect runtime files -------------------------------------------------------
if (Test-Path $OutDir) { Remove-Item -Recurse -Force $OutDir }
New-Item -ItemType Directory -Force $OutDir | Out-Null
Copy-Item $dll $OutDir
Copy-Item "$vcpkg\installed\$triplet\bin\*.dll" $OutDir

# ---- verify -------------------------------------------------------------------------
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$dumpbin = & $vswhere -latest -products * -find 'VC\Tools\MSVC\**\bin\Hostx64\x64\dumpbin.exe' |
  Select-Object -First 1
if (-not $dumpbin) { Fail 'dumpbin.exe not found (Visual Studio C++ tools missing).' }

$exports = (& $dumpbin /exports (Join-Path $OutDir 'tdjson.dll')) -join "`n"
foreach ($sym in 'td_create_client_id', 'td_send', 'td_receive', 'td_execute') {
  if ($exports -notmatch "\b$sym\b") { Fail "tdjson.dll does not export $sym." }
}

$deps = (& $dumpbin /dependents (Join-Path $OutDir 'tdjson.dll')) |
  Where-Object { $_ -match '^\s+\S+\.dll\s*$' } |
  ForEach-Object { $_.Trim() }
Write-Host 'tdjson.dll depends on:'
foreach ($d in $deps) {
  $local = Test-Path (Join-Path $OutDir $d)
  $system = Test-Path (Join-Path $env:SystemRoot "System32\$d")
  Write-Host ("  {0,-28} {1}" -f $d, $(if ($local) { 'bundled' } elseif ($system) { 'system / CRT' } else { 'MISSING' }))
  if (-not $local -and -not $system) { Fail "Dependency $d is neither bundled nor a system DLL." }
}

Get-ChildItem $OutDir -Filter *.dll |
  Get-FileHash -Algorithm SHA256 |
  ForEach-Object { "{0}  {1}" -f $_.Hash.ToLower(), (Split-Path $_.Path -Leaf) } |
  Set-Content (Join-Path $OutDir 'SHA256SUMS')

@(
  "TDLib version : $($pins.TDLIB_VERSION)",
  "TDLib commit  : $($pins.TDLIB_COMMIT)",
  "vcpkg triplet : $triplet",
  'OpenSSL / zlib: from vcpkg (dynamic DLLs bundled)',
  'Compiler      : MSVC (Visual Studio on the runner)'
) | Set-Content (Join-Path $OutDir 'BUILD_INFO.txt')

Write-Host 'Done.'
Get-Content (Join-Path $OutDir 'BUILD_INFO.txt'), (Join-Path $OutDir 'SHA256SUMS')
