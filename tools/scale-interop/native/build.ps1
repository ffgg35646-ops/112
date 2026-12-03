$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $root

# Rehydrate the checked-in compressed C++ source.
$encoded = (Get-Content -Raw (Join-Path $root 'CommPortHandler.cpp.gz.b64')).Trim()
$gzipBytes = [Convert]::FromBase64String($encoded)
$memory = [System.IO.MemoryStream]::new([byte[]]$gzipBytes)
$gzip = [System.IO.Compression.GzipStream]::new($memory, [System.IO.Compression.CompressionMode]::Decompress)
$output = [System.IO.File]::Create((Join-Path $root 'CommPortHandler.cpp'))
try {
  $gzip.CopyTo($output)
} finally {
  $output.Dispose()
  $gzip.Dispose()
  $memory.Dispose()
}

# Preserve the exact identity expected by the original VB6 program.
$cppPath = Join-Path $root 'CommPortHandler.cpp'
$cpp = [System.IO.File]::ReadAllText($cppPath)
$cpp = $cpp.Replace('LIBID_CommPortHandlerAutoDetect', 'LIBID_CommPortHandler')
$cpp = $cpp.Replace('ATL::ATL_DRAWINFO& drawInfo', 'ATL_DRAWINFO& drawInfo')
$cpp = $cpp.Replace('RECT rc = *drawInfo.prcBounds;', 'RECT rc = { drawInfo.prcBounds->left, drawInfo.prcBounds->top, drawInfo.prcBounds->right, drawInfo.prcBounds->bottom };')
$cpp = $cpp.Replace('if (m_hWnd && !IsWindow(m_hWnd))', 'if (m_hWnd && !::IsWindow(m_hWnd))')
$cpp = [regex]::Replace($cpp, 'm_openPort\s*\(\s*VARIANT_FALSE\s*\)\s*,?', '')
$cpp = [regex]::Replace($cpp, 'std::wstring display\s*=\s*m_latestWeight\.empty\(\)\s*\?\s*m_digiNumber\s*:\s*m_latestWeight\s*;', 'std::wstring display = m_latestWeight.empty() ? BstrToWString(m_digiNumber) : m_latestWeight;')
$cpp = $cpp.Replace('if (!m_weightUnit.IsEmpty())', 'if (m_weightUnit.Length() > 0)')
$cpp = [regex]::Replace($cpp, 'const DWORD kProbeWindowMs\s*=\s*\d+;', 'const DWORD kProbeWindowMs = 3000;')
$cpp = $cpp.Replace('dcb.fDtrControl = DTR_CONTROL_ENABLE;', 'dcb.fDtrControl = DTR_CONTROL_DISABLE;')
$cpp = $cpp.Replace('dcb.fRtsControl = RTS_CONTROL_ENABLE;', 'dcb.fRtsControl = RTS_CONTROL_DISABLE;')
[System.IO.File]::WriteAllText($cppPath, $cpp, [System.Text.UTF8Encoding]::new($false))

$programFilesX86 = [Environment]::GetFolderPath('ProgramFilesX86')
$vswhere = Join-Path $programFilesX86 'Microsoft Visual Studio\Installer\vswhere.exe'
if (-not (Test-Path $vswhere)) { throw 'vswhere.exe not found; Visual Studio Build Tools are required.' }
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vs) { throw 'Visual Studio C++ x86/x64 toolchain not found.' }
$vcvars = Join-Path $vs 'VC\Auxiliary\Build\vcvarsall.bat'
if (-not (Test-Path $vcvars)) { throw 'vcvarsall.bat not found.' }
$atlHeader = Join-Path $vs 'VC\Tools\MSVC'
if (-not (Get-ChildItem $atlHeader -Filter atlctl.h -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1)) {
  throw 'ATL headers are not installed in this Visual Studio image.'
}

$command = 'call "{0}" x86 && midl /nologo /env win32 /h CommPortHandler_h.h /iid CommPortHandler_i.c /tlb CommPortHandler.tlb CommPortHandler.idl && rc /nologo /fo CommPortHandler.res CommPortHandler.rc && cl /nologo /c /EHsc /std:c++17 /O2 /MT /DWIN32 /D_WINDOWS /DWINVER=0x0601 /D_WIN32_WINNT=0x0601 /D_USRDLL /D_ATL_APARTMENT_THREADED CommPortHandler.cpp && cl /nologo /c /TC /DWIN32 /D_WINDOWS /DWINVER=0x0601 /D_WIN32_WINNT=0x0601 CommPortHandler_i.c && link /nologo /DLL /MACHINE:X86 /DEF:CommPortHandler.def /OUT:CommPortHandler.ocx CommPortHandler.obj CommPortHandler_i.obj CommPortHandler.res ole32.lib oleaut32.lib uuid.lib comctl32.lib' -f $vcvars
& $env:ComSpec /d /s /c $command
if ($LASTEXITCODE -ne 0) { throw "Native ActiveX build failed with exit code $LASTEXITCODE" }

$msvcRoot = Join-Path $vs 'VC\Tools\MSVC'
$toolsets = Get-ChildItem $msvcRoot -Directory | Sort-Object Name -Descending
$dumpbinPath = $null
foreach ($toolset in $toolsets) {
  foreach ($relative in @('bin\Hostx64\x86\dumpbin.exe', 'bin\Hostx86\x86\dumpbin.exe', 'bin\Hostx64\x64\dumpbin.exe')) {
    $candidate = Join-Path $toolset.FullName $relative
    if (Test-Path $candidate) { $dumpbinPath = $candidate; break }
  }
  if ($dumpbinPath) { break }
}
if (-not $dumpbinPath) { throw 'dumpbin.exe was not found in the Visual Studio toolchain.' }

$ocxPath = Join-Path $root 'CommPortHandler.ocx'
if (-not (Test-Path $ocxPath)) { throw 'The OCX output file was not produced.' }

$exports = & $dumpbinPath /nologo /exports $ocxPath
$exportText = $exports -join [Environment]::NewLine
$required = @('DllCanUnloadNow', 'DllGetClassObject', 'DllRegisterServer', 'DllUnregisterServer')
foreach ($symbol in $required) {
  if ($exportText -notmatch [regex]::Escape($symbol)) { throw "Expected COM export missing: $symbol" }
}

$dependencies = & $dumpbinPath /nologo /dependents $ocxPath
$dependencyText = $dependencies -join [Environment]::NewLine
if ($dependencyText -match 'VCRUNTIME140|MSVCP140') {
  throw 'The OCX has a Visual C++ runtime dependency; the portable build must use the static CRT.'
}

# Register the x86 control and instantiate it from 32-bit Windows Script Host.
$regsvr = Join-Path $env:windir 'SysWOW64\regsvr32.exe'
$cscript = Join-Path $env:windir 'SysWOW64\cscript.exe'
if (-not (Test-Path $regsvr)) {
  $regsvr = Join-Path $env:windir 'System32\regsvr32.exe'
  $cscript = Join-Path $env:windir 'System32\cscript.exe'
}
& $regsvr /s $ocxPath
if ($LASTEXITCODE -ne 0) { throw "32-bit COM registration failed with exit code $LASTEXITCODE" }

$smokePath = Join-Path $root 'ComSmokeTest.vbs'
@'
Set control = CreateObject("CommPortHandler.MyComm")
control.Settings = "9600,n,8,1"
If control.Settings <> "9600,n,8,1" Then WScript.Quit 11
control.CommPort = 2
If control.CommPort <> 2 Then WScript.Quit 12
control.Interval = 150
If control.Interval <> 150 Then WScript.Quit 13
WScript.Echo "CommPortHandler.MyComm COM activation and property test passed."
Set control = Nothing
'@ | Set-Content -Path $smokePath -Encoding ASCII
$smoke = Start-Process -FilePath $cscript -ArgumentList @('//nologo', $smokePath) -PassThru -NoNewWindow
if (-not $smoke.WaitForExit(20000)) {
  Stop-Process -Id $smoke.Id -Force
  throw '32-bit COM activation/property smoke test timed out.'
}
if ($smoke.ExitCode -ne 0) { throw "COM activation/property smoke test failed with exit code $($smoke.ExitCode)" }

& $regsvr /u /s $ocxPath
if ($LASTEXITCODE -ne 0) { throw "32-bit COM unregistration failed with exit code $LASTEXITCODE" }

Write-Host 'Built and smoke-tested 32-bit CommPortHandler.ocx with automatic serial-port detection.'
