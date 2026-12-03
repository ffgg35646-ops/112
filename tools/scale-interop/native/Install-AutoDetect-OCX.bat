@echo off
setlocal EnableExtensions

if "%~1"=="" goto :usage
set "TARGET=%~1"
if not exist "%TARGET%\CommPortHandler.ocx" (
  echo ERROR: CommPortHandler.ocx was not found in:
  echo "%TARGET%"
  exit /b 2
)
if not exist "%~dp0CommPortHandler.ocx" (
  echo ERROR: The replacement CommPortHandler.ocx must be next to this installer.
  exit /b 3
)

echo Close the weight program before continuing.
echo Target folder: "%TARGET%"
echo.

if not exist "%TARGET%\CommPortHandler.original.bak" (
  copy /y "%TARGET%\CommPortHandler.ocx" "%TARGET%\CommPortHandler.original.bak" >nul
  if errorlevel 1 (
    echo ERROR: Could not create the original OCX backup.
    exit /b 4
  )
  echo Backup saved as CommPortHandler.original.bak
)

copy /y "%~dp0CommPortHandler.ocx" "%TARGET%\CommPortHandler.ocx" >nul
if errorlevel 1 (
  echo ERROR: Could not copy the replacement OCX.
  exit /b 5
)

if exist "%SystemRoot%\SysWOW64\regsvr32.exe" (
  set "REGSVR=%SystemRoot%\SysWOW64\regsvr32.exe"
) else (
  set "REGSVR=%SystemRoot%\System32\regsvr32.exe"
)

"%REGSVR%" /s "%TARGET%\CommPortHandler.ocx"
if errorlevel 1 (
  echo ERROR: COM registration failed. Restoring the original OCX.
  copy /y "%TARGET%\CommPortHandler.original.bak" "%TARGET%\CommPortHandler.ocx" >nul
  "%REGSVR%" /s "%TARGET%\CommPortHandler.ocx"
  exit /b 6
)

echo.
echo Automatic COM/RS-232 detector installed for the new program.
echo Original component backup: "%TARGET%\CommPortHandler.original.bak"
echo The application has not been launched or merged automatically.
exit /b 0

:usage
echo Usage:
echo   Install-AutoDetect-OCX.bat "C:\Path\To\Weight Program"
echo.
echo Run this installer as Administrator, with the weight program closed.
exit /b 1
