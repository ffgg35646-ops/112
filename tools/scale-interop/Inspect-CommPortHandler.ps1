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
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;

public sealed class ScaleComMember {
    public int dispid { get; set; }
    public string name { get; set; }
    public string invokeKind { get; set; }
    public string functionKind { get; set; }
    public string[] parameterNames { get; set; }
    public string[] parameterTypes { get; set; }
    public string returnType { get; set; }
    public int parameterCount { get; set; }
}

public sealed class ScaleComImplementedType {
    public string name { get; set; }
    public string guid { get; set; }
    public string flags { get; set; }
}

public sealed class ScaleComType {
    public string name { get; set; }
    public string documentation { get; set; }
    public string guid { get; set; }
    public string kind { get; set; }
    public string flags { get; set; }
    public int functionCount { get; set; }
    public int variableCount { get; set; }
    public List<ScaleComMember> members { get; set; }
    public List<ScaleComImplementedType> implementedTypes { get; set; }
}

public sealed class ScaleComLibrary {
    public string name { get; set; }
    public string documentation { get; set; }
    public string guid { get; set; }
    public int majorVersion { get; set; }
    public int minorVersion { get; set; }
    public string sysKind { get; set; }
    public List<ScaleComType> types { get; set; }
}

public static class ScaleComTypeLibraryReader {
    [DllImport("oleaut32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    private static extern void LoadTypeLibEx(string fileName, int regKind, out ITypeLib typeLib);

    public static ScaleComLibrary Read(string path) {
        ITypeLib library;
        LoadTypeLibEx(path, 2, out library); // REGKIND_NONE: do not register anything.

        string libName, libDoc, libHelp;
        int libHelpContext;
        library.GetDocumentation(-1, out libName, out libDoc, out libHelpContext, out libHelp);

        IntPtr libraryAttrPointer;
        library.GetLibAttr(out libraryAttrPointer);
        TYPELIBATTR libraryAttr;
        try { libraryAttr = Marshal.PtrToStructure<TYPELIBATTR>(libraryAttrPointer); }
        finally { library.ReleaseTLibAttr(libraryAttrPointer); }

        var report = new ScaleComLibrary {
            name = libName,
            documentation = libDoc,
            guid = libraryAttr.guid.ToString(),
            majorVersion = libraryAttr.wMajorVerNum,
            minorVersion = libraryAttr.wMinorVerNum,
            sysKind = libraryAttr.syskind.ToString(),
            types = new List<ScaleComType>()
        };

        try {
            for (int index = 0; index < library.GetTypeInfoCount(); index++) {
                TYPEKIND kind;
                library.GetTypeInfoType(index, out kind);
                ITypeInfo info;
                library.GetTypeInfo(index, out info);

                try {
                    string name, doc, help;
                    int helpContext;
                    info.GetDocumentation(-1, out name, out doc, out helpContext, out help);

                    IntPtr attrPtr;
                    info.GetTypeAttr(out attrPtr);
                    try {
                        TYPEATTR attr = Marshal.PtrToStructure<TYPEATTR>(attrPtr);
                        var entry = new ScaleComType {
                            name = name,
                            documentation = doc,
                            guid = attr.guid.ToString(),
                            kind = kind.ToString(),
                            flags = attr.wTypeFlags.ToString(),
                            functionCount = attr.cFuncs,
                            variableCount = attr.cVars,
                            members = new List<ScaleComMember>(),
                            implementedTypes = new List<ScaleComImplementedType>()
                        };

                        for (int f = 0; f < attr.cFuncs; f++) {
                            IntPtr funcPtr;
                            info.GetFuncDesc(f, out funcPtr);
                            try {
                                FUNCDESC func = Marshal.PtrToStructure<FUNCDESC>(funcPtr);
                                int maxNames = Math.Max(1, Math.Min(32, func.cParams + 1));
                                string[] names = new string[maxNames];
                                int found;
                                info.GetNames(func.memid, names, maxNames, out found);
                                var parameters = new List<string>();
                                var parameterTypes = new List<string>();
                                int elementSize = Marshal.SizeOf<ELEMDESC>();
                                for (int n = 0; n < func.cParams; n++) {
                                    IntPtr elementPtr = IntPtr.Add(func.lprgelemdescParam, n * elementSize);
                                    ELEMDESC element = Marshal.PtrToStructure<ELEMDESC>(elementPtr);
                                    parameterTypes.Add(element.tdesc.vt.ToString());
                                }
                                for (int n = 1; n < found && n < names.Length; n++) parameters.Add(names[n]);
                                entry.members.Add(new ScaleComMember {
                                    dispid = func.memid,
                                    name = found > 0 ? names[0] : "",
                                    invokeKind = func.invkind.ToString(),
                                    functionKind = func.funckind.ToString(),
                                    parameterNames = parameters.ToArray(),
                                    parameterTypes = parameterTypes.ToArray(),
                                    returnType = func.elemdescFunc.tdesc.vt.ToString(),
                                    parameterCount = func.cParams
                                });
                            } finally {
                                info.ReleaseFuncDesc(funcPtr);
                            }
                        }

                        for (int v = 0; v < attr.cVars; v++) {
                            IntPtr varPtr;
                            info.GetVarDesc(v, out varPtr);
                            try {
                                VARDESC variable = Marshal.PtrToStructure<VARDESC>(varPtr);
                                string[] names = new string[1];
                                int found;
                                info.GetNames(variable.memid, names, 1, out found);
                                entry.members.Add(new ScaleComMember {
                                    dispid = variable.memid,
                                    name = found > 0 ? names[0] : "",
                                    invokeKind = "VARIABLE",
                                    functionKind = variable.varkind.ToString(),
                                    parameterNames = new string[0],
                                    parameterTypes = new string[0],
                                    returnType = variable.elemdescVar.tdesc.vt.ToString(),
                                    parameterCount = 0
                                });
                            } finally {
                                info.ReleaseVarDesc(varPtr);
                            }
                        }

                        for (int impl = 0; impl < attr.cImplTypes; impl++) {
                            int href;
                            info.GetRefTypeOfImplType(impl, out href);
                            ITypeInfo refInfo;
                            info.GetRefTypeInfo(href, out refInfo);
                            try {
                                string refName, refDoc, refHelp;
                                int refHelpContext;
                                refInfo.GetDocumentation(-1, out refName, out refDoc, out refHelpContext, out refHelp);
                                IntPtr refAttrPtr;
                                refInfo.GetTypeAttr(out refAttrPtr);
                                try {
                                    TYPEATTR refAttr = Marshal.PtrToStructure<TYPEATTR>(refAttrPtr);
                                    IMPLTYPEFLAGS implFlags;
                                    info.GetImplTypeFlags(impl, out implFlags);
                                    entry.implementedTypes.Add(new ScaleComImplementedType {
                                        name = refName,
                                        guid = refAttr.guid.ToString(),
                                        flags = implFlags.ToString()
                                    });
                                } finally {
                                    refInfo.ReleaseTypeAttr(refAttrPtr);
                                }
                            } finally {
                                if (Marshal.IsComObject(refInfo)) Marshal.ReleaseComObject(refInfo);
                            }
                        }

                        report.types.Add(entry);
                    } finally {
                        info.ReleaseTypeAttr(attrPtr);
                    }
                } finally {
                    if (Marshal.IsComObject(info)) Marshal.ReleaseComObject(info);
                }
            }
        } finally {
            if (Marshal.IsComObject(library)) Marshal.ReleaseComObject(library);
        }
        return report;
    }
}
'@

$report = [ScaleComTypeLibraryReader]::Read($OcxPath)
$result = [ordered]@{
  generatedAtUtc = [DateTime]::UtcNow.ToString('o')
  sourceFile = [System.IO.Path]::GetFileName($OcxPath)
  sourceSha256 = (Get-FileHash -Algorithm SHA256 $OcxPath).Hash
  typeLibrary = $report
}
$result | ConvertTo-Json -Depth 40 | Set-Content -Path $OutputPath -Encoding UTF8
Write-Host "COM interface report written to $OutputPath"
Write-Host "Type library: $($report.name); imported types: $($report.types.Count)"
