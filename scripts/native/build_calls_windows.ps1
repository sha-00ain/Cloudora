# Builds cloudora_calls.dll (x64): the call engine for Windows.
#
#   OpenSSL, Opus, libvpx, OpenH264, FFmpeg subset, libjpeg-turbo (vcpkg, static)
#   tg_owt (Telegram's WebRTC, BSD-3-Clause)  -> static libraries
#   tgcalls (LGPL-3.0) + native/calls wrapper -> cloudora_calls.dll
#
# Output: <OutDir>\cloudora_calls.dll (+ BUILD_INFO.txt, SHA256SUMS).
# Same pinned sources as the Android build (native/pins.env). The result is a
# SEPARATE DLL so the LGPL-3.0 tgcalls code can be replaced by the user.
# Runs on a GitHub-hosted windows-2022 runner (Visual Studio 2022, vcpkg, CMake,
# Ninja and Git are preinstalled). Not yet run on a runner: expect the first
# attempt to need small fixes (see docs/CALLS.md).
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
function Fetch-Git([string]$Url, [string]$Ref, [string]$Dir) {
  if (-not (Test-Path (Join-Path $Dir '.git'))) {
    New-Item -ItemType Directory -Force $Dir | Out-Null
    Invoke-Checked { git init -q $Dir } 'git init'
    Invoke-Checked { git -C $Dir remote add origin $Url } 'git remote add'
  }
  Invoke-Checked { git -C $Dir fetch --depth 1 origin $Ref } 'git fetch'
  Invoke-Checked { git -C $Dir checkout -q --detach FETCH_HEAD } 'git checkout'
}

. (Join-Path $PSScriptRoot 'WindowsDependencies.ps1')

$Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if (-not $OutDir) { $OutDir = Join-Path $Root 'native\out\calls-windows' }
$Work = Join-Path $Root 'native\src\calls-windows'
New-Item -ItemType Directory -Force $Work | Out-Null

$pins = @{}
Get-Content (Join-Path $Root 'native\pins.env') |
  Where-Object { $_ -match '^\s*[A-Z_0-9]+=' } |
  ForEach-Object {
    $kv = $_ -split '=', 2
    $pins[$kv[0].Trim()] = $kv[1].Trim()
  }
foreach ($k in 'TG_OWT_COMMIT', 'TGCALLS_COMMIT') {
  if (-not $pins.ContainsKey($k)) { Fail "native/pins.env is missing $k." }
}

# ---- dependencies (static, dynamic CRT) ----------------------------------------
$vcpkg = $env:VCPKG_INSTALLATION_ROOT
if (-not $vcpkg) { $vcpkg = 'C:\vcpkg' }
if (-not (Test-Path "$vcpkg\vcpkg.exe")) { Fail "vcpkg not found at $vcpkg." }
$triplet = 'x64-windows-static-md'
Invoke-Checked {
  & "$vcpkg\vcpkg.exe" install "openssl:$triplet" "opus:$triplet" "libvpx:$triplet" `
    "openh264:$triplet" "libjpeg-turbo:$triplet" "zlib:$triplet" `
    "ffmpeg[avcodec,avformat,swresample,swscale]:$triplet"
} 'vcpkg install'
$prefix = Join-Path $vcpkg "installed\$triplet"
$prefixCmake = $prefix -replace '\\', '/'
$toolchain = ($vcpkg -replace '\\', '/') + '/scripts/buildsystems/vcpkg.cmake'

# ---- build tools --------------------------------------------------------------------
# The runner also has MinGW first in PATH; CMake would pick gcc and produce
# objects that do not link with the MSVC-built vcpkg libraries. Load the Visual
# Studio environment and name the compilers explicitly.
function Import-VsEnvironment {
  $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
  if (-not (Test-Path $vswhere)) { Fail 'vswhere.exe not found (Visual Studio missing).' }
  $vs = (& $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath) | Select-Object -First 1
  if (-not $vs) { Fail 'Visual Studio with the C++ tools was not found.' }
  $bat = Join-Path $vs 'VC\Auxiliary\Build\vcvars64.bat'
  if (-not (Test-Path $bat)) { Fail "vcvars64.bat not found at $bat." }
  cmd /c "`"$bat`" >nul && set" | ForEach-Object {
    if ($_ -match '^([^=]+)=(.*)$') { Set-Item -Path "Env:$($Matches[1])" -Value $Matches[2] }
  }
}
Import-VsEnvironment
if (-not (Get-Command cl.exe -ErrorAction SilentlyContinue)) { Fail 'cl.exe is not available after loading the Visual Studio environment.' }

# pkg-config (vcpkg ships pkgconf as a host tool); tg_owt looks for FFmpeg with it.
$pkgconf = Get-ChildItem (Join-Path $vcpkg 'installed\x64-windows\tools') -Recurse -Include 'pkgconf.exe', 'pkg-config.exe' -ErrorAction SilentlyContinue |
  Select-Object -First 1
if (-not $pkgconf) { Fail 'pkgconf.exe was not found in the vcpkg installation.' }
$pkgconfPath = $pkgconf.FullName -replace '\\', '/'
$env:PKG_CONFIG_PATH = (Join-Path $prefix 'lib\pkgconfig')

# clang-cl compiles rnnoise (C99 variable length arrays, not accepted by MSVC's C compiler).
$clangCl = (Get-Command clang-cl.exe -ErrorAction SilentlyContinue | Select-Object -First 1).Source
if (-not $clangCl) {
  $clangCl = @("$env:ProgramFiles\LLVM\bin\clang-cl.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
}
if (-not $clangCl) { Fail 'clang-cl.exe was not found (needed to build rnnoise).' }
$clangCl = $clangCl -replace '\\', '/'

# ---- tg_owt ---------------------------------------------------------------------
$owt = Join-Path $Work 'tg_owt'
$owtBuild = Join-Path $Work 'tg_owt-build'
if (-not (Test-Path (Join-Path $owtBuild '.done'))) {
  Write-Host "== tg_owt $($pins.TG_OWT_COMMIT)"
  Fetch-Git 'https://github.com/desktop-app/tg_owt.git' $pins.TG_OWT_COMMIT $owt
  Invoke-Checked { git -C $owt submodule update --init --depth 1 --recursive } 'tg_owt submodules'
  if (Test-Path $owtBuild) { Remove-Item -Recurse -Force $owtBuild }
  Invoke-Checked {
    cmake -S $owt -B $owtBuild -G Ninja -DCMAKE_BUILD_TYPE=Release `
      -DCMAKE_C_COMPILER=cl -DCMAKE_CXX_COMPILER=cl "-DPKG_CONFIG_EXECUTABLE=$pkgconfPath" `
      "-DCMAKE_TOOLCHAIN_FILE=$toolchain" "-DVCPKG_TARGET_TRIPLET=$triplet" `
      -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreadedDLL `
      -DTG_OWT_USE_X11=OFF -DTG_OWT_USE_PIPEWIRE=OFF -DTG_OWT_BUILD_AUDIO_BACKENDS=OFF `
      "-DTG_OWT_OPENSSL_INCLUDE_PATH=$prefixCmake/include" `
      "-DTG_OWT_OPUS_INCLUDE_PATH=$prefixCmake/include/opus" `
      "-DTG_OWT_FFMPEG_INCLUDE_PATH=$prefixCmake/include" `
      "-DTG_OWT_LIBVPX_INCLUDE_PATH=$prefixCmake/include" `
      "-DTG_OWT_OPENH264_INCLUDE_PATH=$prefixCmake/include" `
      "-DTG_OWT_LIBJPEG_INCLUDE_PATH=$prefixCmake/include"
  } 'tg_owt configure'
  Invoke-Checked { cmake --build $owtBuild --parallel } 'tg_owt build'
  New-Item -ItemType File -Force (Join-Path $owtBuild '.done') | Out-Null
}

# ---- tgcalls + wrapper -> cloudora_calls.dll --------------------------------------
Write-Host "== tgcalls $($pins.TGCALLS_COMMIT) + Cloudora wrapper"
$tgcalls = Join-Path $Work 'tgcalls'
Fetch-Git 'https://github.com/TelegramMessenger/tgcalls.git' $pins.TGCALLS_COMMIT $tgcalls
if (-not (Select-String -Path (Join-Path $tgcalls 'LICENSE') -Pattern 'GNU LESSER GENERAL PUBLIC LICENSE' -Quiet)) {
  Fail 'tgcalls LICENSE is not the LGPL any more: review before shipping.'
}
Write-Host "== rnnoise $($pins.RNNOISE_TAG)"
$rnnoise = Join-Path $Work 'rnnoise'
Fetch-Git 'https://github.com/xiph/rnnoise.git' "refs/tags/$($pins.RNNOISE_TAG)" $rnnoise
if (-not (Test-Path (Join-Path $rnnoise 'include\rnnoise.h'))) { Fail 'rnnoise.h is missing from the rnnoise checkout.' }
$rnnoiseBuild = Join-Path $Work 'rnnoise-build'
if (Test-Path $rnnoiseBuild) { Remove-Item -Recurse -Force $rnnoiseBuild }
Invoke-Checked {
  cmake -S (Join-Path $Root 'native\rnnoise') -B $rnnoiseBuild -G Ninja -DCMAKE_BUILD_TYPE=Release `
    "-DCMAKE_C_COMPILER=$clangCl" -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreadedDLL `
    "-DRNNOISE_DIR=$($rnnoise -replace '\\','/')"
} 'rnnoise configure'
Invoke-Checked { cmake --build $rnnoiseBuild --parallel } 'rnnoise build'
$rnnoiseLib = Get-ChildItem $rnnoiseBuild -Recurse -Include 'rnnoise.lib', 'librnnoise.a' | Select-Object -First 1
if (-not $rnnoiseLib) { Fail 'rnnoise static library was not produced.' }

$build = Join-Path $Work 'calls-build'
if (Test-Path $build) { Remove-Item -Recurse -Force $build }
Invoke-Checked {
  cmake -S (Join-Path $Root 'native\calls') -B $build -G Ninja -DCMAKE_BUILD_TYPE=Release `
    -DCMAKE_C_COMPILER=cl -DCMAKE_CXX_COMPILER=cl -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreadedDLL `
    "-DRNNOISE_DIR=$($rnnoise -replace '\\','/')" "-DRNNOISE_LIB=$($rnnoiseLib.FullName -replace '\\','/')" `
    "-DTGCALLS_DIR=$($tgcalls -replace '\\','/')" "-DOWT_SRC=$($owt -replace '\\','/')" `
    "-DOWT_BUILD=$($owtBuild -replace '\\','/')" "-DDEPS_PREFIX=$prefixCmake"
} 'wrapper configure'
Invoke-Checked { cmake --build $build --parallel } 'wrapper build'

$dll = Join-Path $build 'cloudora_calls.dll'
if (-not (Test-Path $dll)) { Fail "Build finished but $dll does not exist." }

# ---- verify -------------------------------------------------------------------------
$dumpbin = Find-Dumpbin
if (-not $dumpbin) { Fail 'dumpbin.exe not found (Visual Studio C++ tools missing).' }
$exports = (& $dumpbin /exports $dll) -join "`n"
foreach ($sym in 'cc_max_layer', 'cc_versions', 'cc_start', 'cc_signal_in', 'cc_set_mute', 'cc_free', 'cc_stop',
                 'cc_video_enable', 'cc_video_push', 'cg_start', 'cg_emit_join', 'cg_stop') {
  if ($exports -notmatch "\b$sym\b") { Fail "cloudora_calls.dll does not export $sym." }
}
if (Test-Path $OutDir) { Remove-Item -Recurse -Force $OutDir }
New-Item -ItemType Directory -Force $OutDir | Out-Null
Copy-Item $dll $OutDir
$libs = @((Join-Path $OutDir 'cloudora_calls.dll'))
$problems = @(Test-LibraryDependencies -Dumpbin $dumpbin -Libraries $libs `
    -BundleDir $OutDir -SystemDir (Join-Path $env:SystemRoot 'System32'))
if ($problems.Count -gt 0) { Fail ($problems -join '; ') }

Get-ChildItem $OutDir -Filter *.dll |
  Get-FileHash -Algorithm SHA256 |
  ForEach-Object { "{0}  {1}" -f $_.Hash.ToLower(), (Split-Path $_.Path -Leaf) } |
  Set-Content (Join-Path $OutDir 'SHA256SUMS')
@(
  "tg_owt   $($pins.TG_OWT_COMMIT) (BSD-3-Clause)",
  "tgcalls  $($pins.TGCALLS_COMMIT) (LGPL-3.0, separate DLL)",
  "rnnoise $($pins.RNNOISE_TAG) (BSD-3-Clause)",
  "vcpkg triplet $triplet",
  'Compiler MSVC (Visual Studio on the runner)'
) | Set-Content (Join-Path $OutDir 'BUILD_INFO.txt')
Write-Host 'Done.'
