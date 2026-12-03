$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $root

# Rehydrate the checked-in compressed C++ source.
$encoded = (Get-Content (Join-Path $root 'CommPortHandler.cpp.gz.b64') -Raw).Trim()
$gzipBytes = [Convert]::FromBase64String($encoded)
$memory = [System.IO.MemoryStream]::new([byte[]]$gzipBytes)
$gzip = [System.IO.Compression.GzipStream]::new($memory, [System.IO.Compression.CompressionMode]::Decompress)
$output = [System.IO.File]::Create((Join-Path $root 'CommPortHandler.cpp'))
try { $gzip.CopyTo($output) } finally { $output.Dispose(); $gzip.Dispose(); $memory.Dispose() }

# Keep the C++ source aligned to the original CommPortHandler type-library identity.
$cppPath = Join-Path $root 'CommPortHandler.cpp'
$cpp = [System.IO.File]::ReadAllText($cppPath)
$cpp = $cpp.Replace('LIBID_CommPortHandlerAutoDetect', 'LIBID_CommPortHandler')
$cpp = $cpp.Replace('ATL::ATL_DRAWINFO& drawInfo', 'ATL_DRAWINFO& drawInfo')
$cpp = $cpp.Replace('RECT rc = *drawInfo.prcBounds;', 'RECT rc = { drawInfo.prcBounds->left, drawInfo.prcBounds->top, drawInfo.prcBounds->right, drawInfo.prcBounds->bottom };')
$cpp = $cpp.Replace('if (m_hWnd && !IsWindow(m_hWnd))', 'if (m_hWnd && !::IsWindow(m_hWnd))')
$cpp = [regex]::Replace($cpp, 'm_openPort\s*\(\s*VARIANT_FALSE\s*\)\s*,?', '')
$cpp = [regex]::Replace($cpp, 'std::wstring display\s*=\s*m_latestWeight\.empty\(\)\s*\?\s*m_digiNumber\s*:\s*m_latestWeight\s*;', 'std::wstring display = m_latestWeight.empty() ? BstrToWString(m_digiNumber) : m_latestWeight;')
$cpp = $cpp.Replace('m_weightUnit.IsEmpty()', 'm_weightUnit.Length() == 0')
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

$command = 'call "{0}" x86 && midl /nologo /env win32 /h CommPortHandler_h.h /iid CommPortHandler_i.c /tlb CommPortHandler.tlb CommPortHandler.idl && rc /nologo /fo CommPortHandler.res CommPortHandler.rc && cl /nologo /c /EHsc /std:c++17 /O2 /DWIN32 /D_WINDOWS /D_USRDLL /D_ATL_APARTMENT_THREADED CommPortHandler.cpp && cl /nologo /c /TC /DWIN32 /D_WINDOWS CommPortHandler_i.c && link /nologo /DLL /MACHINE:X86 /DEF:CommPortHandler.def /OUT:CommPortHandler.ocx CommPortHandler.obj CommPortHandler_i.obj CommPortHandler.res ole32.lib oleaut32.lib uuid.lib comctl32.lib' -f $vcvars
& $env:ComSpec /d /s /c $command
if ($LASTEXITCODE -ne 0) { throw "Native ActiveX build failed with exit code $LASTEXITCODE" }

$exports = & dumpbin /nologo /exports (Join-Path $root 'CommPortHandler.ocx')
$required = @('DllCanUnloadNow', 'DllGetClassObject', 'DllRegisterServer', 'DllUnregisterServer')
foreach ($symbol in $required) {
  if (-not ($exports -match [regex]::Escape($symbol))) { throw "Expected COM export missing: $symbol" }
}
Write-Host 'Built 32-bit CommPortHandler.ocx with automatic serial-port detection.'
