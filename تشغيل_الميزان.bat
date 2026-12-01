@echo off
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
