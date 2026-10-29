# Self-contained tests for WindowsDependencies.ps1 (no Pester needed).
# Run:  pwsh -NoProfile -File scripts/native/Test-WindowsDependencies.ps1
# Exits 1 when any check fails. Uses only temporary folders, no Windows APIs.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'WindowsDependencies.ps1')

$script:failed = 0
$script:passed = 0
function Check([string]$Name, [bool]$Condition) {
  if ($Condition) { $script:passed++; Write-Host "  ok   $Name" }
  else { $script:failed++; Write-Host "  FAIL $Name" }
}
function Throws([scriptblock]$Block) {
  try { & $Block | Out-Null; return $false } catch { return $true }
}

$tmp = Join-Path ([IO.Path]::GetTempPath()) ("cloudora-deps-" + [Guid]::NewGuid().ToString('N'))
$bundle = Join-Path $tmp 'bundle'
$system = Join-Path $tmp 'system32'
New-Item -ItemType Directory -Force $bundle, $system | Out-Null
foreach ($f in 'libssl-3-x64.dll', 'libcrypto-3-x64.dll', 'z.dll') { Set-Content (Join-Path $bundle $f) 'x' }
foreach ($f in 'kernel32.dll', 'ws2_32.dll') { Set-Content (Join-Path $system $f) 'x' }

try {
  Write-Host 'API-set DLLs are not missing (the reported CI failure)'
  foreach ($n in 'api-ms-win-crt-runtime-l1-1-0.dll', 'API-MS-WIN-CRT-HEAP-L1-1-0.DLL',
    'api-ms-win-crt-stdio-l1-1-0.dll', 'api-ms-win-core-synch-l1-2-0.dll', 'ext-ms-win-ntuser-window-l1-1-0.dll') {
    Check "$n is ApiSet" ((Get-DependencyKind $n $bundle $system) -eq 'ApiSet')
  }
  $r = @(Get-DependencyReport -Names @('api-ms-win-crt-runtime-l1-1-0.dll') -BundleDir $bundle -SystemDir $system)
  Check 'API set raises no problem' (@(Get-DependencyProblems $r).Count -eq 0)
  Check 'API set raises no problem even when runtime must be bundled' (@(Get-DependencyProblems $r -RuntimeMustBeBundled).Count -eq 0)

  Write-Host 'Look-alikes are NOT treated as API sets'
  Check 'prefix-injected name is Missing' ((Get-DependencyKind 'evil-api-ms-win-x.dll' $bundle $system) -eq 'Missing')
  Check 'api-ms without dll is Missing' ((Get-DependencyKind 'api-ms-win-crt-runtime-l1-1-0.exe' $bundle $system) -eq 'Missing')
  Check 'api-ms-win- alone (no name) is Missing' ((Get-DependencyKind 'api-ms.dll' $bundle $system) -eq 'Missing')

  Write-Host 'Universal CRT is an OS component'
  Check 'ucrtbase.dll is Ucrt' ((Get-DependencyKind 'ucrtbase.dll' $bundle $system) -eq 'Ucrt')
  Check 'ucrtbased.dll (debug) is Missing' ((Get-DependencyKind 'ucrtbased.dll' $bundle $system) -eq 'Missing')

  Write-Host 'Visual C++ runtime is redistributable'
  foreach ($n in 'VCRUNTIME140.dll', 'vcruntime140_1.dll', 'MSVCP140.dll') {
    Check "$n unbundled is VcRuntime" ((Get-DependencyKind $n $bundle $system) -eq 'VcRuntime')
  }
  $r = @(Get-DependencyReport -Names @('VCRUNTIME140.dll') -BundleDir $bundle -SystemDir $system)
  Check 'unbundled runtime OK during the TDLib build' (@(Get-DependencyProblems $r).Count -eq 0)
  Check 'unbundled runtime FAILS at packaging' (@(Get-DependencyProblems $r -RuntimeMustBeBundled).Count -eq 1)
  Set-Content (Join-Path $system 'vcruntime140.dll') 'x'
  Check 'a System32 copy does not satisfy packaging' ((Get-DependencyKind 'vcruntime140.dll' $bundle $system) -eq 'VcRuntime')
  Set-Content (Join-Path $bundle 'vcruntime140.dll') 'x'
  $r = @(Get-DependencyReport -Names @('VCRUNTIME140.dll') -BundleDir $bundle -SystemDir $system)
  Check 'bundled runtime is Bundled (case-insensitive)' ($r[0].Kind -eq 'Bundled')
  Check 'bundled runtime passes at packaging' (@(Get-DependencyProblems $r -RuntimeMustBeBundled).Count -eq 0)

  Write-Host 'Genuinely missing third-party DLLs still fail'
  Check 'unbundled third-party DLL is Missing' ((Get-DependencyKind 'libfoo-1.dll' $bundle $system) -eq 'Missing')
  Check 'bundled third-party DLL is Bundled' ((Get-DependencyKind 'libssl-3-x64.dll' $bundle $system) -eq 'Bundled')
  Check 'vcpkg zlib z.dll is Bundled' ((Get-DependencyKind 'z.dll' $bundle $system) -eq 'Bundled')
  $r = @(Get-DependencyReport -Names @('libfoo-1.dll') -BundleDir $bundle -SystemDir $system)
  Check 'missing DLL is a problem (build mode)' (@(Get-DependencyProblems $r).Count -eq 1)
  Check 'missing DLL is a problem (packaging mode)' (@(Get-DependencyProblems $r -RuntimeMustBeBundled).Count -eq 1)
  Check 'problem message names the DLL' (@(Get-DependencyProblems $r)[0] -like '*libfoo-1.dll*')

  Write-Host 'System32 DLLs'
  Check 'kernel32.dll in System32 is System' ((Get-DependencyKind 'KERNEL32.dll' $bundle $system) -eq 'System')
  Check 'unknown DLL absent from System32 is Missing' ((Get-DependencyKind 'notreal.dll' $bundle $system) -eq 'Missing')
  Check 'empty SystemDir does not crash' ((Get-DependencyKind 'kernel32.dll' $bundle '') -eq 'Missing')

  Write-Host 'Mixed list: only the real problem is reported'
  $names = @('KERNEL32.dll', 'api-ms-win-crt-runtime-l1-1-0.dll', 'api-ms-win-crt-heap-l1-1-0.dll',
    'VCRUNTIME140.dll', 'libssl-3-x64.dll', 'z.dll', 'libmissing.dll')
  $r = @(Get-DependencyReport -Names $names -BundleDir $bundle -SystemDir $system)
  $p = @(Get-DependencyProblems $r -RuntimeMustBeBundled)
  Check 'exactly one problem' ($p.Count -eq 1)
  Check 'it is the missing DLL' ($p.Count -eq 1 -and $p[0] -like '*libmissing.dll*')

  Write-Host 'dumpbin output parsing'
  $sample = @(
    'Microsoft (R) COFF/PE Dumper Version 14.44.35209.0',
    '',
    'Dump of file tdjson.dll',
    '',
    'File Type: DLL',
    '',
    '  Image has the following dependencies:',
    '',
    '    libssl-3-x64.dll',
    '    libcrypto-3-x64.dll',
    '    z.dll',
    '    KERNEL32.dll',
    '    api-ms-win-crt-runtime-l1-1-0.dll',
    '    api-ms-win-crt-heap-l1-1-0.dll',
    '    VCRUNTIME140.dll',
    '    VCRUNTIME140_1.dll',
    '    MSVCP140.dll',
    '',
    '  Image has the following delay load dependencies:',
    '',
    '    SHLWAPI.dll',
    '',
    '  Summary',
    '',
    '        1000 .data',
    '        2000 .text'
  )
  $parsed = @(Get-DumpbinDependents -Lines $sample)
  Check 'parses 10 names' ($parsed.Count -eq 10)
  Check 'finds the API set from the CI log' ($parsed -contains 'api-ms-win-crt-runtime-l1-1-0.dll')
  Check 'reads delay-load list' ($parsed -contains 'SHLWAPI.dll')
  Check 'ignores lines after Summary' (-not ($parsed -contains '.data'))
  Check 'throws on output with no dependencies' (Throws { Get-DumpbinDependents -Lines @('Dump of file x.dll', '', 'Summary') })
  Check 'throws on empty output' (Throws { Get-DumpbinDependents -Lines @('') })
  $r = @(Get-DependencyReport -Names $parsed -BundleDir $bundle -SystemDir $system)
  $p = @(Get-DependencyProblems $r)
  Check 'sample tdjson: only SHLWAPI (not in fake System32) is a problem in build mode' ($p.Count -eq 1 -and $p[0] -like '*SHLWAPI.dll*')
  Check 'sample tdjson: API sets reported as ApiSet' (@($r | Where-Object { $_.Kind -eq 'ApiSet' }).Count -eq 2)
}
finally {
  Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host ("{0} passed, {1} failed" -f $script:passed, $script:failed)
if ($script:failed -gt 0) { exit 1 }
