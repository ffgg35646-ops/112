[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$OcxPath,
  [Parameter(Mandatory = $true)][string]$OutputPath
)

$ErrorActionPreference = 'Stop'
$OcxPath = (Resolve-Path $OcxPath).Path
$OutputPath = [System.IO.Path]::GetFullPath($OutputPath)
New-Item -ItemType Directory -Force -Path (Split-Path $OutputPath) | Out-Null

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;

public static class NativeTypeLibLoader {
    [DllImport("oleaut32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    public static extern void LoadTypeLibEx(
        string fileName,
        int regKind,
        out ITypeLib typeLib
    );
}
'@

$typeLib = $null
# REGKIND_NONE = 2. This reads the embedded typelib without registering the OCX.
[NativeTypeLibLoader]::LoadTypeLibEx($OcxPath, 2, [ref]$typeLib)

$libName = $null
$libDoc = $null
$helpContext = 0
$helpFile = $null
$typeLib.GetDocumentation(-1, [ref]$libName, [ref]$libDoc, [ref]$helpContext, [ref]$helpFile)

$types = @()
for ($typeIndex = 0; $typeIndex -lt $typeLib.GetTypeInfoCount(); $typeIndex++) {
  $typeKind = [System.Runtime.InteropServices.ComTypes.TYPEKIND]::TKIND_MAX
  $typeLib.GetTypeInfoType($typeIndex, [ref]$typeKind)

  $typeInfo = $null
  $typeLib.GetTypeInfo($typeIndex, [ref]$typeInfo)

  $typeName = $null
  $typeDoc = $null
  $typeHelp = 0
  $typeHelpFile = $null
  $typeInfo.GetDocumentation(-1, [ref]$typeName, [ref]$typeDoc, [ref]$typeHelp, [ref]$typeHelpFile)

  $attrPtr = [IntPtr]::Zero
  $typeInfo.GetTypeAttr([ref]$attrPtr)
  try {
    $attr = [Runtime.InteropServices.Marshal]::PtrToStructure(
      $attrPtr,
      [type][System.Runtime.InteropServices.ComTypes.TYPEATTR]
    )

    $members = @()
    for ($functionIndex = 0; $functionIndex -lt $attr.cFuncs; $functionIndex++) {
      $funcPtr = [IntPtr]::Zero
      $typeInfo.GetFuncDesc($functionIndex, [ref]$funcPtr)
      try {
        $func = [Runtime.InteropServices.Marshal]::PtrToStructure(
          $funcPtr,
          [type][System.Runtime.InteropServices.ComTypes.FUNCDESC]
        )
        $memberNames = [string[]]@()
        $memberNameCount = 0
        $maxNames = [Math]::Max(1, [Math]::Min(32, $func.cParams + 1))
        $typeInfo.GetNames($func.memid, [ref]$memberNames, $maxNames, [ref]$memberNameCount)

        $members += [ordered]@{
          dispid = $func.memid
          name = if ($memberNameCount -gt 0) { $memberNames[0] } else { '' }
          parameterNames = @($memberNames | Select-Object -Skip 1)
          invokeKind = $func.invkind.ToString()
          functionKind = $func.funckind.ToString()
          parameterCount = $func.cParams
        }
      } finally {
        if ($funcPtr -ne [IntPtr]::Zero) { $typeInfo.ReleaseFuncDesc($funcPtr) }
      }
    }

    for ($variableIndex = 0; $variableIndex -lt $attr.cVars; $variableIndex++) {
      $varPtr = [IntPtr]::Zero
      $typeInfo.GetVarDesc($variableIndex, [ref]$varPtr)
      try {
        $variable = [Runtime.InteropServices.Marshal]::PtrToStructure(
          $varPtr,
          [type][System.Runtime.InteropServices.ComTypes.VARDESC]
        )
        $memberNames = [string[]]@()
        $memberNameCount = 0
        $typeInfo.GetNames($variable.memid, [ref]$memberNames, 1, [ref]$memberNameCount)
        $members += [ordered]@{
          dispid = $variable.memid
          name = if ($memberNameCount -gt 0) { $memberNames[0] } else { '' }
          invokeKind = 'VARIABLE'
          variableKind = $variable.varkind.ToString()
        }
      } finally {
        if ($varPtr -ne [IntPtr]::Zero) { $typeInfo.ReleaseVarDesc($varPtr) }
      }
    }

    $types += [ordered]@{
      name = $typeName
      documentation = $typeDoc
      guid = $attr.guid.ToString()
      kind = $typeKind.ToString()
      flags = $attr.wTypeFlags.ToString()
      functionCount = $attr.cFuncs
      variableCount = $attr.cVars
      implementedTypeCount = $attr.cImplTypes
      members = @($members | Sort-Object dispid, name)
    }
  } finally {
    if ($attrPtr -ne [IntPtr]::Zero) { $typeInfo.ReleaseTypeAttr($attrPtr) }
  }
  [Runtime.InteropServices.Marshal]::ReleaseComObject($typeInfo) | Out-Null
}

$report = [ordered]@{
  generatedAtUtc = [DateTime]::UtcNow.ToString('o')
  sourceFile = [System.IO.Path]::GetFileName($OcxPath)
  sourceSha256 = (Get-FileHash -Algorithm SHA256 $OcxPath).Hash
  typeLibraryName = $libName
  typeLibraryDocumentation = $libDoc
  typeLibraryHelpFile = $helpFile
  types = @($types)
}
$report | ConvertTo-Json -Depth 30 | Set-Content -Path $OutputPath -Encoding UTF8
Write-Host "COM interface report written to $OutputPath"
Write-Host "Type library: $libName; imported types: $($types.Count)"
[Runtime.InteropServices.Marshal]::ReleaseComObject($typeLib) | Out-Null
