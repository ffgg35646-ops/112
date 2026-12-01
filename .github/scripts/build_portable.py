from __future__ import annotations

import base64
import gzip
import hashlib
import io
import os
import zipfile
from pathlib import Path, PurePosixPath

from refinery.units.formats.archive.xtsf import xtsf

ROOT = Path.cwd()
OUT = ROOT / "portable"
DIST = ROOT / "dist"
INSTALLER = ROOT / "setup2.3.exe"
DB = ROOT / "Data.mdb"

def main() -> None:
    if not INSTALLER.is_file():
        raise SystemExit("setup2.3.exe missing")
    if not DB.is_file() or DB.stat().st_size != 237568:
        raise SystemExit("Modified Data.mdb missing or has unexpected size")

    OUT.mkdir(exist_ok=True)
    DIST.mkdir(exist_ok=True)

    # Extract the original Setup Factory installer. Never execute it.
    entries = list(xtsf().unpack(INSTALLER.read_bytes()))
    written: set[str] = set()
    for entry in entries:
        raw_path = str(entry.path).replace("\\", "/")
        name = PurePosixPath(raw_path).name
        if not name or name.lower() in {"irsetup.exe", "irsetup.dat"}:
            continue
        payload = bytes(entry.get_data())
        target = OUT / name
        target.write_bytes(payload)
        written.add(name.lower())

    required = {"ws.exe", "commporthandler.ocx"}
    missing = required - written
    if missing:
        raise SystemExit("Installer extraction missing required files: " + ", ".join(sorted(missing)))

    # Use the modified database, not the original embedded copy.
    (OUT / "Data.mdb").write_bytes(DB.read_bytes())

    settings = (
        "[Provider]\r\n"
        f"ConString=Provider=Microsoft.Jet.OLEDB.4.0;Data Source={OUT / 'Data.mdb'};Persist Security Info=False\r\n"
        f'DBName="{OUT / "Data.mdb"}"\r\n'
        "[Weight]\r\n"
        "Dis=3\r\n"
        "[OtherSitting]\r\n"
        "Srn=228530\r\n"
    )
    (OUT / "Settings.ini").write_text(settings, encoding="ascii")

    setup_bat = r"""@echo off
setlocal EnableExtensions
cd /d "%~dp0"
if /I not "%~1"=="elevated" (
  net session >nul 2>&1
  if errorlevel 1 (
    echo Registering the original 32-bit ActiveX components requires Administrator permission.
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -ArgumentList 'elevated' -Verb RunAs"
    exit /b
  )
)
set "REGSVR=%SystemRoot%\System32\regsvr32.exe"
if exist "%SystemRoot%\SysWOW64\regsvr32.exe" set "REGSVR=%SystemRoot%\SysWOW64\regsvr32.exe"
if not exist "%REGSVR%" (
  echo regsvr32 was not found.
  pause
  exit /b 1
)
set "FAILED=0"
for %%F in (MSCOMCTL.OCX MSCOMCT2.OCX CRYSTL32.OCX ACTSKIN4.OCX MSADODC.OCX MSCOMM32.OCX CommPortHandler.ocx MSDATGRD.OCX) do (
  if exist "%~dp0%%F" (
    "%REGSVR%" /s "%~dp0%%F"
    if errorlevel 1 set "FAILED=1"
  )
)
if exist "%~dp0DIGIFAW.TTF" (
  copy /Y "%~dp0DIGIFAW.TTF" "%SystemRoot%\Fonts\DIGIFAW.TTF" >nul
  reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts" /v "DIGIFAW" /t REG_SZ /d "DIGIFAW.TTF" /f >nul
)
if "%FAILED%"=="1" (
  echo One or more OCX registrations failed. Check that all files are present.
  pause
  exit /b 1
)
>"%~dp0.portable-components-path.txt" echo %~dp0
echo Setup completed. You can now run Run_Weight_Scale.bat.
pause
"""
    (OUT / "First_Run_Setup.bat").write_bytes(setup_bat.replace("\n", "\r\n").encode("ascii"))

    run_bat = r"""@echo off
setlocal EnableExtensions
cd /d "%~dp0"
if not exist "%~dp0WS.exe" (
  echo WS.exe was not found. Extract the entire ZIP folder first.
  pause
  exit /b 1
)
if not exist "%~dp0Data.mdb" (
  echo Data.mdb was not found.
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
    (OUT / "Run_Weight_Scale.bat").write_bytes(run_bat.replace("\n", "\r\n").encode("ascii"))

    readme = """برنامج الميزان 2.3 - نسخة محمولة
===================================

التشغيل:
1) فك ضغط المجلد بالكامل في مكان ثابت.
2) شغّل First_Run_Setup.bat مرة واحدة باستخدام Run as administrator.
   هذا يسجل مكونات ActiveX الأصلية التي يحتاجها برنامج Windows القديم.
3) شغّل Run_Weight_Scale.bat لفتح البرنامج.

قاعدة البيانات: Data.mdb (محلية داخل نفس المجلد).
كلمات المرور:
مدير النظام: 1
المدير: 2
المستخدم: 3

تنبيه:
- لا تشغل WS.exe قبل خطوة الإعداد الأولى.
- لا تنقل ملفات OCX/DLL خارج مجلد البرنامج.
- احتفظ بنسخة احتياطية من Data.mdb قبل استبدال أي بيانات لاحقًا.
- لم يتم تنفيذ WS.exe في عملية البناء؛ الحزمة مُجمعة من ملفات المثبّت الأصلية.
"""
    (OUT / "اقرأني_قبل_التشغيل.txt").write_text(readme, encoding="utf-8-sig")

    archive = DIST / "Weight-Program-Portable.zip"
    with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=8) as zf:
        for path in sorted(OUT.iterdir(), key=lambda p: p.name.lower()):
            if path.is_file():
                zf.write(path, arcname=f"برنامج_الميزان_محمول/{path.name}")

    print(f"Portable ZIP: {archive} ({archive.stat().st_size} bytes)")
    print(f"Extracted installer files: {len(entries)}")
    print(f"Included files: {len([p for p in OUT.iterdir() if p.is_file()])}")
    print(f"Data.mdb SHA256: {hashlib.sha256(DB.read_bytes()).hexdigest()}")

if __name__ == "__main__":
    main()
