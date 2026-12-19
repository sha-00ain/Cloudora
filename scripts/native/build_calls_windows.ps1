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
$build = Join-Path $Work 'calls-build'
if (Test-Path $build) { Remove-Item -Recurse -Force $build }
Invoke-Checked {
  cmake -S (Join-Path $Root 'native\calls') -B $build -G Ninja -DCMAKE_BUILD_TYPE=Release `
    -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreadedDLL `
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
  "vcpkg triplet $triplet",
  'Compiler MSVC (Visual Studio on the runner)'
) | Set-Content (Join-Path $OutDir 'BUILD_INFO.txt')
Write-Host 'Done.'
