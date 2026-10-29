# Helpers for validating the DLL dependencies of the Windows native libraries.
# Dot-source this file:  . "$PSScriptRoot\WindowsDependencies.ps1"
#
# Why this exists
# ---------------
# `dumpbin /dependents tdjson.dll` lists names such as
# `api-ms-win-crt-runtime-l1-1-0.dll`. Those are Windows *API sets*: virtual
# DLL names that the loader resolves internally to real system DLLs. There is
# no such file in System32, so a plain "does the file exist?" check wrongly
# reports them as missing. They must NOT be bundled or downloaded.
#
# Each dependency is classified as one of:
#   ApiSet     api-ms-*/ext-ms-* virtual DLL, resolved by the OS loader.
#   Ucrt       ucrtbase.dll, the Universal C Runtime. An OS component on
#              Windows 10 and later (the minimum supported by Cloudora).
#   VcRuntime  vcruntime140*.dll, msvcp140*.dll, ... The Visual C++ runtime.
#              Redistributable: it must be shipped app-local (copied from
#              Visual Studio's Microsoft.VC14x.CRT folder).
#   Bundled    a file with that name sits next to the library.
#   System     a real DLL in System32 (kernel32.dll, ws2_32.dll, ...).
#   Missing    anything else, i.e. a third-party DLL that is not shipped.
#              This is always an error.
#
# Regexes are written inline in the functions (not as script variables) so the
# helpers behave the same however the file is dot-sourced.

Set-StrictMode -Version Latest

function Test-FileInDirectory {
  # Case-insensitive on every platform (Windows file names are).
  param([string]$Directory, [string]$Name)
  if (-not $Directory -or -not (Test-Path -LiteralPath $Directory -PathType Container)) { return $false }
  $hit = @(Get-ChildItem -LiteralPath $Directory -File | Where-Object { $_.Name -ieq $Name })
  return ($hit.Count -gt 0)
}

function Get-DependencyKind {
  param(
    [Parameter(Mandatory)][string]$Name,
    [Parameter(Mandatory)][string]$BundleDir,
    [string]$SystemDir = ''
  )
  if ($Name -match '^(api|ext)-ms-[a-z0-9._-]+\.dll$') { return 'ApiSet' }
  if (Test-FileInDirectory $BundleDir $Name) { return 'Bundled' }
  if ($Name -match '^ucrtbase\.dll$') { return 'Ucrt' }
  if ($Name -match '^(vcruntime140(_1|_2)?|msvcp140(_1|_2|_atomic_wait|_codecvt_ids)?|concrt140|vcomp140|vccorlib140)\.dll$') {
    return 'VcRuntime'
  }
  if (Test-FileInDirectory $SystemDir $Name) { return 'System' }
  return 'Missing'
}

function Get-DumpbinDependents {
  # Parses the text printed by `dumpbin /dependents <dll>`. Reads the normal and
  # the delay-load dependency lists. Throws when nothing can be parsed, so a
  # changed output format can never turn into a silent "no dependencies".
  param([Parameter(Mandatory)][AllowEmptyString()][string[]]$Lines)
  $names = New-Object System.Collections.Generic.List[string]
  $inList = $false
  foreach ($line in $Lines) {
    if ($line -match 'following (delay load )?dependencies') { $inList = $true; continue }
    if ($line -match '^\s*Summary\s*$') { $inList = $false; continue }
    if ($inList -and $line -match '^\s+(\S+\.dll)\s*$') {
      $n = $Matches[1]
      if (-not ($names | Where-Object { $_ -ieq $n })) { $names.Add($n) }
    }
  }
  if ($names.Count -eq 0) { throw 'Could not parse any dependencies from dumpbin output.' }
  return $names.ToArray()
}

function Get-DependencyReport {
  param(
    [Parameter(Mandatory)][string[]]$Names,
    [Parameter(Mandatory)][string]$BundleDir,
    [string]$SystemDir = ''
  )
  foreach ($n in $Names) {
    [pscustomobject]@{ Name = $n; Kind = (Get-DependencyKind -Name $n -BundleDir $BundleDir -SystemDir $SystemDir) }
  }
}

function Get-DependencyProblems {
  # Returns one message per real problem (empty array when everything is fine).
  #  - Missing is always a problem.
  #  - VcRuntime that is not bundled is a problem only with -RuntimeMustBeBundled
  #    (the packaging step); during the TDLib build it is bundled later.
  param(
    [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Report,
    [switch]$RuntimeMustBeBundled
  )
  $problems = New-Object System.Collections.Generic.List[string]
  foreach ($r in $Report) {
    if ($r.Kind -eq 'Missing') {
      $problems.Add("Dependency $($r.Name) is not bundled and is not a Windows API-set, OS or System32 DLL.")
    } elseif ($r.Kind -eq 'VcRuntime' -and $RuntimeMustBeBundled) {
      $problems.Add("Visual C++ runtime $($r.Name) is not bundled next to the application.")
    }
  }
  return $problems.ToArray()
}

function Find-Dumpbin {
  $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
  if (-not (Test-Path $vswhere)) { return $null }
  return (& $vswhere -latest -products * -find 'VC\Tools\MSVC\**\bin\Hostx64\x64\dumpbin.exe' |
      Select-Object -First 1)
}

function Test-LibraryDependencies {
  # Runs dumpbin on each DLL, prints a table, and returns the problem messages.
  param(
    [Parameter(Mandatory)][string]$Dumpbin,
    [Parameter(Mandatory)][string[]]$Libraries,
    [Parameter(Mandatory)][string]$BundleDir,
    [string]$SystemDir = '',
    [switch]$RuntimeMustBeBundled
  )
  $all = New-Object System.Collections.Generic.List[string]
  foreach ($lib in $Libraries) {
    $names = Get-DumpbinDependents -Lines @(& $Dumpbin /dependents $lib)
    $report = @(Get-DependencyReport -Names $names -BundleDir $BundleDir -SystemDir $SystemDir)
    Write-Host ("{0} depends on:" -f (Split-Path $lib -Leaf))
    foreach ($r in $report) { Write-Host ("  {0,-42} {1}" -f $r.Name, $r.Kind) }
    foreach ($p in @(Get-DependencyProblems -Report $report -RuntimeMustBeBundled:$RuntimeMustBeBundled)) {
      $all.Add("$(Split-Path $lib -Leaf): $p")
    }
  }
  return $all.ToArray()
}
