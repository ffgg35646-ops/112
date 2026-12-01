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
    for required in (INSTALLER, DB, INDEX, DECODER):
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
        shutil.copyfile(tmp, OUT / name)

    # The user's modified database replaces the original embedded payload.
    shutil.copyfile(DB, OUT / "Data.mdb")

    (OUT / "Settings.ini").write_text(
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

    setup_bat = r"""@echo off
setlocal EnableExtensions
cd /d "%~dp0"
if /I not "%~1"=="/elevated" (
    net session >nul 2>&1
    if not "%errorlevel%"=="0" (
        echo This first-time setup registers the original 32-bit ActiveX controls.
        echo Windows will ask for Administrator permission.
        powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -ArgumentList '/elevated' -Verb RunAs"
        exit /b
    )
)
set "REGSVR=%SystemRoot%\System32\regsvr32.exe"
if exist "%SystemRoot%\SysWOW64\regsvr32.exe" set "REGSVR=%SystemRoot%\SysWOW64\regsvr32.exe"
if not exist "%REGSVR%" (
    echo ERROR: regsvr32.exe was not found.
    pause
    exit /b 1
)
set "FAILED=0"
for %%F in (
    "MSCOMCTL.OCX"
    "MSCOMCT2.OCX"
    "CRYSTL32.OCX"
    "ACTSKIN4.OCX"
    "MSADODC.OCX"
    "MSCOMM32.OCX"
    "CommPortHandler.ocx"
    "MSDATGRD.OCX"
) do (
    if exist "%~dp0%%~F" (
        echo Registering %%~F ...
        "%REGSVR%" /s "%~dp0%%~F"
        if errorlevel 1 (
            echo FAILED: %%~F
            set "FAILED=1"
        )
    ) else (
        echo MISSING: %%~F
        set "FAILED=1"
    )
)
if exist "%~dp0DIGIFAW.TTF" (
    copy /Y "%~dp0DIGIFAW.TTF" "%SystemRoot%\Fonts\DIGIFAW.TTF" >nul
    reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts" /v "DIGIFAW" /t REG_SZ /d "DIGIFAW.TTF" /f >nul
)
if not "%FAILED%"=="0" (
    echo.
    echo Some controls could not be registered. Keep this folder intact and send a screenshot.
    pause
    exit /b 1
)
>"%~dp0.portable-components-path.txt" echo %~dp0
echo.
echo Original ActiveX components registered successfully.
echo You can now double-click Run_Weight_Scale.bat
pause
exit /b 0
"""
    (OUT / "First_Run_Setup.bat").write_bytes(setup_bat.replace("\n", "\r\n").encode("ascii"))

    run_bat = r"""@echo off
setlocal EnableExtensions
cd /d "%~dp0"
if not exist "%~dp0WS.exe" (
    echo WS.exe is missing from this folder.
    pause
    exit /b 1
)
if not exist "%~dp0Data.mdb" (
    echo Data.mdb is missing from this folder.
    pause
    exit /b 1
)
if not exist "%~dp0.portable-components-path.txt" (
    echo First run First_Run_Setup.bat as Administrator.
    pause
    exit /b 1
)
(
    echo [Provider]
    echo ConString=Provider=Microsoft.Jet.OLEDB.4.0;Data Source=%~dp0Data.mdb;Persist Security Info=False
    echo DBName="%~dp0Data.mdb"
    echo [Weight]
    echo Dis=3
    echo [OtherSitting]
    echo Srn=228530
) > "%~dp0Settings.ini"
start "" "%~dp0WS.exe"
exit /b 0
"""
    launcher_bytes = run_bat.replace("\n", "\r\n").encode("ascii")
    (OUT / "Run_Weight_Scale.bat").write_bytes(launcher_bytes)
    (OUT / "تشغيل_الميزان.bat").write_bytes(launcher_bytes)

    readme = """برنامج الميزان 2.3 — نسخة محمولة بتشغيل تلقائي
================================================

طريقة التشغيل للمستخدم:
1) فك ضغط الملف ZIP كاملًا في سطح المكتب أو المستندات.
2) اضغط مرتين فقط على Run_Weight_Scale.bat (أو تشغيل_الميزان.bat).
3) أول مرة على كل جهاز، سيطلب ويندوز موافقة المسؤول لتجهيز مكونات البرنامج الأصلية. وافق على الرسالة وانتظر فتح البرنامج.
4) بعد ذلك يفتح البرنامج مباشرة من نفس الملف دون طلب صلاحيات المسؤول كل مرة.

لا يحتاج المستخدم إلى:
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
- ضع المجلد في سطح المكتب أو المستندات، وليس داخل Program Files.
- لا تحذف ملفات DLL وOCX وRPT من المجلد.
- إذا فشل إعداد مكونات ويندوز، سيُنشأ Windows7_Component_Install.log بجانب البرنامج؛ أرسل هذا الملف وصورة رسالة الخطأ.
- ملفات البرنامج مستخرجة من setup2.3.exe الأصلي. لم يتم تشغيل WS.exe داخل بيئة بناء GitHub.

بيانات الدخول:
مدير النظام (صيانة النظام): 1
المدير: 2
المستخدم: 3
"""
    (OUT / "Readme_Arabic.txt").write_text(readme, encoding="utf-8-sig")

    required = [
        "WS.exe", "Data.mdb", "CommPortHandler.ocx", "MSCOMM32.OCX",
        "MSVBVM60.DLL", "MSCOMCTL.OCX", "MSCOMCT2.OCX", "CRYSTL32.OCX",
        "DAO350.DLL", "MSDERUN.DLL", "Settings.ini", "first.rpt", "second.rpt",
        "Run_Weight_Scale.bat", "تشغيل_الميزان.bat",
    ]
    missing = [name for name in required if not (OUT / name).is_file()]
    if missing:
        raise SystemExit("Portable package missing required files: " + ", ".join(missing))
    if (OUT / "Data.mdb").read_bytes() != DB.read_bytes():
        raise SystemExit("Packaged Data.mdb differs from the modified source")

    archive = DIST / "Weight-Program-Portable.zip"
    if archive.exists():
        archive.unlink()
    with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for path in sorted(OUT.iterdir(), key=lambda p: p.name.lower()):
            if path.is_file():
                zf.write(path, arcname=f"برنامج_الميزان_محمول/{path.name}")

    with zipfile.ZipFile(archive) as zf:
        names = set(zf.namelist())
        for name in required:
            if f"برنامج_الميزان_محمول/{name}" not in names:
                raise SystemExit(f"ZIP verification failed: {name}")
    print(f"Portable ZIP created: {archive} ({archive.stat().st_size} bytes)")
    print(f"Included files: {len(list(OUT.iterdir()))}")
    print(f"Data.mdb SHA256: {db_sha}")

if __name__ == "__main__":
    main()
