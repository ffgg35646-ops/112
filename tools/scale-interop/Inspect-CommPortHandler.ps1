[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$OcxPath,
  [Parameter(Mandatory = $true)][string]$OutputPath
)

$ErrorActionPreference = 'Stop'
$OcxPath = (Resolve-Path $OcxPath).Path
$OutputPath = [System.IO.Path]::GetFullPath($OutputPath)
New-Item -ItemType Directory -Force -Path (Split-Path $OutputPath) | Out-Null

$tlbimp = Get-Command tlbimp.exe -ErrorAction SilentlyContinue
if (-not $tlbimp) {
  $sdkRoots = @(
    "${env:ProgramFiles(x86)}\Microsoft SDKs\Windows",
    "$env:ProgramFiles\Microsoft SDKs\Windows",
    "${env:ProgramFiles(x86)}\Microsoft Visual Studio"
  ) | Where-Object { Test-Path $_ }

  foreach ($root in $sdkRoots) {
    $candidate = Get-ChildItem -Path $root -Filter tlbimp.exe -File -Recurse -ErrorAction SilentlyContinue |
      Select-Object -First 1
    if ($candidate) { $tlbimp = $candidate; break }
  }
}
if (-not $tlbimp) {
  throw 'tlbimp.exe was not found on the Windows runner; cannot safely inspect the embedded COM type library.'
}

$interopPath = Join-Path (Split-Path $OutputPath) 'CommPortHandler.Interop.dll'
& $tlbimp.Source $OcxPath "/out:$interopPath" '/silent'
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $interopPath)) {
  throw "tlbimp failed with exit code $LASTEXITCODE"
}

$assembly = [System.Reflection.Assembly]::LoadFrom($interopPath)
$types = foreach ($type in ($assembly.GetExportedTypes() | Sort-Object FullName)) {
  $methods = foreach ($method in ($type.GetMethods() | Sort-Object Name, MetadataToken)) {
    $disp = $method.GetCustomAttributes([System.Runtime.InteropServices.DispIdAttribute], $false) |
      Select-Object -First 1
    [ordered]@{
      name = $method.Name
      dispid = if ($disp) { $disp.Value } else { $null }
      returnType = $method.ReturnType.FullName
      parameters = @($method.GetParameters() | ForEach-Object {
        [ordered]@{
          name = $_.Name
          type = $_.ParameterType.FullName
          direction = if ($_.IsOut) { 'out' } elseif ($_.ParameterType.IsByRef) { 'ref' } else { 'in' }
          optional = $_.IsOptional
        }
      })
    }
  }

  $props = foreach ($property in ($type.GetProperties() | Sort-Object Name)) {
    $disp = $property.GetCustomAttributes([System.Runtime.InteropServices.DispIdAttribute], $false) |
      Select-Object -First 1
    [ordered]@{
      name = $property.Name
      dispid = if ($disp) { $disp.Value } else { $null }
      type = $property.PropertyType.FullName
      readable = [bool]$property.GetMethod
      writable = [bool]$property.SetMethod
    }
  }

  $events = foreach ($event in ($type.GetEvents() | Sort-Object Name)) {
    [ordered]@{
      name = $event.Name
      handlerType = $event.EventHandlerType.FullName
    }
  }

  $guid = $type.GUID
  [ordered]@{
    fullName = $type.FullName
    guid = if ($guid -and $guid -ne [Guid]::Empty) { $guid.ToString() } else { $null }
    kind = if ($type.IsInterface) { 'interface' } elseif ($type.IsClass) { 'coclass' } elseif ($type.IsEnum) { 'enum' } else { 'other' }
    isImport = $type.IsImport
    methods = @($methods)
    properties = @($props)
    events = @($events)
  }
}

$report = [ordered]@{
  generatedAtUtc = [DateTime]::UtcNow.ToString('o')
  sourceFile = [System.IO.Path]::GetFileName($OcxPath)
  sourceSha256 = (Get-FileHash -Algorithm SHA256 $OcxPath).Hash
  interopAssembly = [System.IO.Path]::GetFileName($interopPath)
  types = @($types)
}
$report | ConvertTo-Json -Depth 30 | Set-Content -Path $OutputPath -Encoding UTF8
Write-Host "COM interface report written to $OutputPath"
Write-Host "Imported type count: $(@($types).Count)"
