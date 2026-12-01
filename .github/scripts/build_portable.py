from __future__ import annotations

import csv
import hashlib
import shutil
import subprocess
import zipfile
from pathlib import Path

ROOT = Path.cwd()
INSTALLER = ROOT / "setup2.3.exe"
DB = ROOT / "Data.mdb"
INDEX = ROOT / "portable-src" / "index.tsv"
DECODER = ROOT / "pkware_unpack2"
WORK = ROOT / ".portable-build"
OUT = ROOT / "portable"
PROGRAM = OUT / "ملفات البرنامج"
LAUNCHER = ROOT / "launcher.exe"
DIST = ROOT / "dist"

NAMES = [
    "first.rpt", "second.rpt", "WS.exe", "MSVBVM60.DLL", "MSDERUN.DLL",
    "MSCOMCTL.OCX", "FM20.DLL", "MSCOMCT2.OCX", "CRYSTL32.OCX", "CRPE32.DLL",
    "IMPLODE.DLL", "PG32.DLL", "CO2C40EN.DLL", "CRXLAT32.DLL", "P2BBND.DLL",
    "P2BDAO.DLL", "P2CTDAO.DLL", "P2IRDAO.DLL", "P2SODBC.DLL", "U2DDISK.DLL",
    "U2DMAPI.DLL", "U2FCR.DLL", "U2FDIF.DLL", "U2FHTML.DLL", "U2FREC.DLL",
    "U2FRTF.DLL", "U2FSEPV.DLL", "U2FTEXT.DLL", "U2FWKS.DLL", "U2FWORDW.DLL",
    "U2FXLS.DLL", "MSVCRT20.DLL", "ACTSKIN4.OCX", "MFC42.DLL", "MSVCP60.dll",
    "OLEPRO32.DLL", "weightcount.rpt", "cargo.rpt", "cargos.rpt", "clint.rpt",
    "users.rpt", "carcount.rpt", "MSBIND.DLL", "MSADODC.OCX", "MSStdFmt.Dll",
    "FM20ENU.DLL", "FM20.oca", "DAO350.DLL", "MSJet35.dll", "MSJtEr35.dll",
    "MSVCRT40.dll", "VB5DB.dll", "MSJInt35.dll", "VBAJet32.dll", "MSRD2x35.dll",
    "MsRepl35.dll", "msxbse35.dll", "mstext35.dll", "msexcl35.dll", "msrdo20.dll",
    "rdocurs.dll", "ExpSrv.dll", "Settings.ini", "MSCOMM32.OCX",
    "CommPortHandler.ocx", "find second.rpt", "DIGIFAW.TTF", "MSDATGRD.OCX",
    "CLINTs.RPT", "Data.mdb",
]

def main() -> None:
    for required in (INSTALLER, DB, INDEX, DECODER, LAUNCHER):
        if not required.is_file():
            raise SystemExit(f"Required build input missing: {required}")
    if DB.stat().st_size != 237568:
        raise SystemExit("Modified Data.mdb has an unexpected size")
    db_sha = hashlib.sha256(DB.read_bytes()).hexdigest()
    if WORK.exists():
        shutil.rmtree(WORK)
    if OUT.exists():
        shutil.rmtree(OUT)
    WORK.mkdir(parents=True)
    OUT.mkdir(parents=True)
    PROGRAM.mkdir(parents=True)
    DIST.mkdir(exist_ok=True)

    with INDEX.open("r", encoding="utf-8", newline="") as f:
        rows = list(csv.DictReader(f, delimiter="\t"))
    if len(rows) != 70 or len(NAMES) != 70:
        raise SystemExit(f"Expected exactly 70 payloads; index={len(rows)}, names={len(NAMES)}")

    # Extract each original PKWARE-compressed payload using the installer-specific offset table.
    for row, name in zip(rows, NAMES):
        number = int(row["index"])
        if number < 1 or number > 70:
            raise SystemExit(f"Invalid payload index: {number}")
        tmp = WORK / f"{number:02d}.bin"
        subprocess.run(
            [str(DECODER), str(INSTALLER), row["offset"], row["compressed"], str(tmp)],
            check=True,
            stdout=subprocess.DEVNULL,
        )
        actual = tmp.stat().st_size
        expected = int(row["decompressed"])
        if actual != expected:
            raise SystemExit(f"Payload {number} ({name}) size mismatch: {actual} != {expected}")
        shutil.copyfile(tmp, PROGRAM / name)

    # The user's modified database replaces the original embedded payload.
    shutil.copyfile(DB, PROGRAM / "Data.mdb")

    (PROGRAM / "Settings.ini").write_text(
        "[Provider]\r\n"
        "ConString=Provider=Microsoft.Jet.OLEDB.4.0;Data Source=Data.mdb;Persist Security Info=False\r\n"
        'DBName="Data.mdb"\r\n'
        "[Weight]\r\n"
        "Dis=3\r\n"
        "[OtherSitting]\r\n"
        "Srn=228530\r\n",
        encoding="ascii",
        newline="",
    )

    run_bat = r"""@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0"

rem Select the 32-bit Windows directory: SysWOW64 on 64-bit Windows 7, System32 on 32-bit Windows 7.
if exist "%SystemRoot%\SysWOW64\regsvr32.exe" (
    set "X86SYS=%SystemRoot%\SysWOW64"
) else (
    set "X86SYS=%SystemRoot%\System32"
)
set "REGSVR=%X86SYS%\regsvr32.exe"
set "MARKER=%X86SYS%\WeightScalePortableRuntime_339FIX1_20261201.ok"
set "LOG=%~dp0Windows7_Component_Install.log"

if /i "%~1"=="/install" goto INSTALL
if not exist "%MARKER%" goto FIRST_SETUP
goto LAUNCH

:FIRST_SETUP
rem The end user only double-clicks this launcher. It requests Administrator access itself.
> "%X86SYS%\WeightScalePortableAdminCheck.tmp" echo test 2>nul
if errorlevel 1 (
    del "%X86SYS%\WeightScalePortableAdminCheck.tmp" >nul 2>&1
    echo.
    echo The program needs one-time permission to install its original Windows 7 components.
    echo Windows will display its normal Administrator permission prompt.
    set "WEIGHT_LAUNCHER=%~f0"
    set "WEIGHT_HOME=%~dp0"
    set "ELEVATE_SCRIPT=%TEMP%\WeightScaleElevate_%RANDOM%.ps1"
    > "!ELEVATE_SCRIPT!" echo $cmd = '/c call "' + $env:WEIGHT_LAUNCHER + '" /install'
    >>"!ELEVATE_SCRIPT!" echo try { Start-Process -FilePath $env:ComSpec -ArgumentList $cmd -Verb RunAs -ErrorAction Stop; exit 0 } catch { exit 1 }
    powershell -NoProfile -ExecutionPolicy Bypass -File "!ELEVATE_SCRIPT!"
    set "ELEVATE_RC=!ERRORLEVEL!"
    del "!ELEVATE_SCRIPT!" >nul 2>&1
    if not "!ELEVATE_RC!"=="0" (
        echo Could not request Administrator permission. Please try again.
        pause
    )
    exit /b
)
del "%X86SYS%\WeightScalePortableAdminCheck.tmp" >nul 2>&1

:INSTALL
set "COMMON32=%CommonProgramFiles(x86)%"
if not defined COMMON32 set "COMMON32=%CommonProgramFiles%"
set "CRYSTALDIR=%SystemRoot%\Crystal"
set "DAODIR=%COMMON32%\Microsoft Shared\DAO"
set "DESIGNERDIR=%COMMON32%\designer"

>"%LOG%" echo Program: Weighbridge 2.3 portable first-run setup
>>"%LOG%" echo Date: %DATE% %TIME%
>>"%LOG%" echo System directory: %X86SYS%
>>"%LOG%" echo Common Files: %COMMON32%
set "FAILED=0"

mkdir "%CRYSTALDIR%" 2>nul
mkdir "%DAODIR%" 2>nul
mkdir "%DESIGNERDIR%" 2>nul

rem Original setup2.3.exe installed these 32-bit files into Windows\System32.
rem On 64-bit Windows, the matching 32-bit location is SysWOW64.
for %%F in (
    MSVBVM60.DLL MSCOMCTL.OCX FM20.DLL MSCOMCT2.OCX CRYSTL32.OCX
    CRPE32.DLL IMPLODE.DLL PG32.DLL CO2C40EN.DLL P2BBND.DLL P2BDAO.DLL
    P2CTDAO.DLL P2IRDAO.DLL P2SODBC.DLL MSVCRT20.DLL ACTSKIN4.OCX
    MFC42.DLL MSVCP60.dll OLEPRO32.DLL MSBIND.DLL MSADODC.OCX
    MSStdFmt.Dll FM20ENU.DLL FM20.oca MSJet35.dll MSJtEr35.dll
    MSVCRT40.dll VB5DB.dll MSJInt35.dll VBAJet32.dll MSRD2x35.dll
    MsRepl35.dll msxbse35.dll mstext35.dll msexcl35.dll msrdo20.dll
    rdocurs.dll ExpSrv.dll MSCOMM32.OCX MSDATGRD.OCX
) do (
    if exist "%~dp0%%F" (
        if not exist "%X86SYS%\%%F" (
            copy /y "%~dp0%%F" "%X86SYS%\%%F" >>"%LOG%" 2>&1
            if errorlevel 1 (
                >>"%LOG%" echo FAILED COPY: %%F
                set "FAILED=1"
            ) else (
                >>"%LOG%" echo COPIED: %%F
            )
        ) else (
            >>"%LOG%" echo PRESERVED EXISTING: %X86SYS%\%%F
        )
    ) else (
        >>"%LOG%" echo PACKAGE FILE MISSING: %%F
        set "FAILED=1"
    )
)

rem This application-specific OCX is always refreshed from the copy shipped with the program.
if exist "%X86SYS%\CommPortHandler.ocx" (
    copy /y "%X86SYS%\CommPortHandler.ocx" "%X86SYS%\CommPortHandler.ocx.before-WeightScale.bak" >>"%LOG%" 2>&1
)
if exist "%~dp0CommPortHandler.ocx" (
    copy /y "%~dp0CommPortHandler.ocx" "%X86SYS%\CommPortHandler.ocx" >>"%LOG%" 2>&1
    if errorlevel 1 (
        >>"%LOG%" echo FAILED COPY: CommPortHandler.ocx
        set "FAILED=1"
    )
) else (
    >>"%LOG%" echo PACKAGE FILE MISSING: CommPortHandler.ocx
    set "FAILED=1"
)

rem Original Crystal Reports runtime directory.
for %%F in (
    CRXLAT32.DLL U2DDISK.DLL U2DMAPI.DLL U2FCR.DLL U2FDIF.DLL U2FHTML.DLL
    U2FREC.DLL U2FRTF.DLL U2FSEPV.DLL U2FTEXT.DLL U2FWKS.DLL U2FWORDW.DLL U2FXLS.DLL
) do (
    if exist "%~dp0%%F" (
        if not exist "%CRYSTALDIR%\%%F" (
            copy /y "%~dp0%%F" "%CRYSTALDIR%\%%F" >>"%LOG%" 2>&1
            if errorlevel 1 set "FAILED=1"
        )
    ) else (
        >>"%LOG%" echo PACKAGE FILE MISSING: %%F
        set "FAILED=1"
    )
)

rem Original DAO and Designer runtime locations.
if exist "%~dp0DAO350.DLL" (
    if not exist "%DAODIR%\DAO350.DLL" copy /y "%~dp0DAO350.DLL" "%DAODIR%\DAO350.DLL" >>"%LOG%" 2>&1
) else (
    >>"%LOG%" echo PACKAGE FILE MISSING: DAO350.DLL
    set "FAILED=1"
)
if exist "%~dp0MSDERUN.DLL" (
    if not exist "%DESIGNERDIR%\MSDERUN.DLL" copy /y "%~dp0MSDERUN.DLL" "%DESIGNERDIR%\MSDERUN.DLL" >>"%LOG%" 2>&1
) else (
    >>"%LOG%" echo PACKAGE FILE MISSING: MSDERUN.DLL
    set "FAILED=1"
)

rem Register the original 32-bit COM libraries and controls in dependency order.
call :REGISTER "%X86SYS%\FM20.DLL"
call :REGISTER "%X86SYS%\MSBIND.DLL"
call :REGISTER "%X86SYS%\MSStdFmt.Dll"
call :REGISTER "%DAODIR%\DAO350.DLL"
call :REGISTER "%DESIGNERDIR%\MSDERUN.DLL"
call :REGISTER "%X86SYS%\MSCOMCTL.OCX"
call :REGISTER "%X86SYS%\MSCOMCT2.OCX"
call :REGISTER "%X86SYS%\CRYSTL32.OCX"
call :REGISTER "%X86SYS%\ACTSKIN4.OCX"
call :REGISTER "%X86SYS%\MSADODC.OCX"
call :REGISTER "%X86SYS%\MSCOMM32.OCX"
call :REGISTER "%X86SYS%\MSDATGRD.OCX"
call :REGISTER "%X86SYS%\CommPortHandler.ocx"

if exist "%~dp0DIGIFAW.TTF" (
    copy /y "%~dp0DIGIFAW.TTF" "%SystemRoot%\Fonts\DIGIFAW.TTF" >>"%LOG%" 2>&1
    reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts" /v "DIGIFAW (TrueType)" /t REG_SZ /d "DIGIFAW.TTF" /f >>"%LOG%" 2>&1
)

if not "!FAILED!"=="0" (
    >>"%LOG%" echo RESULT: FAILED
    echo.
    echo Windows components could not all be installed.
    echo Please send this file to support:
    echo %LOG%
    pause
    exit /b 1
)

>"%MARKER%" echo Installed on %DATE% %TIME%
>>"%LOG%" echo RESULT: SUCCESS
echo.
echo First-time setup completed successfully.
echo Starting the weighbridge program...

:LAUNCH
if not exist "%~dp0WS.exe" (
    echo ERROR: WS.exe not found in this folder.
    pause
    exit /b 1
)
if not exist "%~dp0Data.mdb" (
    echo ERROR: Data.mdb not found in this folder.
    pause
    exit /b 1
)
set "COMMON32=%CommonProgramFiles(x86)%"
if not defined COMMON32 set "COMMON32=%CommonProgramFiles%"
(
    echo [Provider]
    echo ConString=Provider=Microsoft.Jet.OLEDB.4.0;Data Source=%~dp0Data.mdb;Persist Security Info=False
    echo DBName="%~dp0Data.mdb"
    echo [Weight]
    echo Dis=3
    echo [OtherSitting]
    echo Srn=228530
) > "%~dp0Settings.ini"
set "PATH=%SystemRoot%\Crystal;%COMMON32%\Microsoft Shared\DAO;%COMMON32%\designer;%PATH%"
start "" "%~dp0WS.exe"
exit /b 0

:REGISTER
if not exist "%~1" (
    >>"%LOG%" echo REGISTER FILE MISSING: %~1
    set "FAILED=1"
    goto :eof
)
"%REGSVR%" /s "%~1" >>"%LOG%" 2>&1
set "RC=!ERRORLEVEL!"
if "!RC!"=="0" (
    >>"%LOG%" echo REGISTERED: %~1
) else (
    >>"%LOG%" echo REGISTER FAILED: %~1 exit code !RC!
    set "FAILED=1"
)
goto :eof
"""
    launcher_bytes = run_bat.replace("\n", "\r\n").encode("ascii")
    (PROGRAM / "Run_Weight_Scale.bat").write_bytes(launcher_bytes)
    (PROGRAM / "تشغيل_الميزان.bat").write_bytes(launcher_bytes)

    readme = """برنامج الميزان 2.3 — نسخة محمولة بتشغيل تلقائي
================================================

طريقة التشغيل للمستخدم:
1) فك ضغط الملف ZIP كاملًا في سطح المكتب أو المستندات.
2) افتح مجلد برنامج_الميزان_محمول واضغط مرتين فقط على تشغيل الميزان.exe الموجود بجوار مجلد ملفات البرنامج.
3) أول مرة على كل جهاز، سيطلب ويندوز موافقة المسؤول لتجهيز مكونات البرنامج الأصلية. وافق على الرسالة وانتظر فتح البرنامج.
4) بعد ذلك يفتح البرنامج مباشرة من نفس الملف دون طلب صلاحيات المسؤول كل مرة.

لا يحتاج المستخدم إلى:
- فتح مجلد ملفات البرنامج أو التعامل مع ملفاته الداخلية.
- نسخ ملفات DLL أو OCX يدويًا.
- فتح CMD أو كتابة أوامر.
- تشغيل regsvr32 يدويًا.
- اختيار نوع ويندوز يدويًا.

ماذا يحدث تلقائيًا في أول تشغيل:
- يحدد البرنامج مجلد النظام 32-bit الصحيح: SysWOW64 على Windows 7 ذي 64-bit أو System32 على Windows 7 ذي 32-bit.
- ينسخ مكتبات التشغيل وعناصر ActiveX المطلوبة من الحزمة الأصلية، مع الحفاظ على ملفات النظام الموجودة مسبقًا.
- يثبت ملفات Crystal Reports وDAO وDesigner في مساراتها الأصلية.
- يسجل عناصر COM/OCX بالنسخة 32-bit الصحيحة.
- ينشئ علامة إعداد في مجلد النظام الخاص بهذا الجهاز فقط؛ لذلك إذا نقلت ZIP إلى جهاز آخر، ينفذ التجهيز مرة واحدة على الجهاز الجديد أيضًا.

قاعدة البيانات:
- Data.mdb موجودة داخل مجلد البرنامج المحمول.
- ملف التشغيل يضبط Settings.ini ليستخدم قاعدة البيانات من نفس المجلد.
- احتفظ بنسخة احتياطية من Data.mdb قبل استبدال أي بيانات.

مهم:
- فك ضغط كل ملفات ZIP أولًا، ولا تشغل البرنامج من داخل نافذة ZIP.
- ضع المجلد في سطح المكتب أو المستندات، وليس داخل Program Files. لا تنقل ملف تشغيل الميزان.exe وحده؛ اترك مجلد ملفات البرنامج بجواره.
- لا تحذف ملفات DLL وOCX وRPT من المجلد.
- إذا فشل إعداد مكونات ويندوز، سيُنشأ Windows7_Component_Install.log بجانب البرنامج؛ أرسل هذا الملف وصورة رسالة الخطأ.
- ملفات البرنامج مستخرجة من setup2.3.exe الأصلي. لم يتم تشغيل WS.exe داخل بيئة بناء GitHub.

بيانات الدخول:
مدير النظام (صيانة النظام): 1
المدير: 2
المستخدم: 3
"""
    (PROGRAM / "Readme_Arabic.txt").write_text(readme, encoding="utf-8-sig")

    shutil.copyfile(LAUNCHER, OUT / "تشغيل الميزان.exe")

    required = [
        "WS.exe", "Data.mdb", "CommPortHandler.ocx", "MSCOMM32.OCX",
        "MSVBVM60.DLL", "MSCOMCTL.OCX", "MSCOMCT2.OCX", "CRYSTL32.OCX",
        "DAO350.DLL", "MSDERUN.DLL", "Settings.ini", "first.rpt", "second.rpt",
        "Run_Weight_Scale.bat", "تشغيل_الميزان.bat",
    ]
    missing = [name for name in required if not (PROGRAM / name).is_file()]
    if missing:
        raise SystemExit("Portable package missing required files: " + ", ".join(missing))
    if (PROGRAM / "Data.mdb").read_bytes() != DB.read_bytes():
        raise SystemExit("Packaged Data.mdb differs from the modified source")

    if not (OUT / "تشغيل الميزان.exe").is_file():
        raise SystemExit("Portable launcher executable is missing")

    archive = DIST / "Weight-Program-Portable.zip"
    if archive.exists():
        archive.unlink()
    with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for path in sorted(OUT.rglob("*"), key=lambda p: str(p.relative_to(OUT)).lower()):
            if path.is_file():
                zf.write(path, arcname=f"برنامج_الميزان_محمول/{path.relative_to(OUT).as_posix()}")

    with zipfile.ZipFile(archive) as zf:
        names = set(zf.namelist())
        if "برنامج_الميزان_محمول/تشغيل الميزان.exe" not in names:
            raise SystemExit("ZIP verification failed: launcher executable")
        for name in required:
            if f"برنامج_الميزان_محمول/ملفات البرنامج/{name}" not in names:
                raise SystemExit(f"ZIP verification failed: {name}")
    print(f"Portable ZIP created: {archive} ({archive.stat().st_size} bytes)")
    print(f"Included files: {len(list(OUT.iterdir()))}")
    print(f"Data.mdb SHA256: {db_sha}")

if __name__ == "__main__":
    main()
