
@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
title DISM RestoreHealth Loop

:: ============================================================
:: CONFIGURATION
:: ============================================================

set "START_INDEX=-1"
set "MAX_INDEX=544669921875"

set "DISM_PREFIX=DISM.exe /Online /Cleanup-Image /RestoreHealth /Source:esd:"
set "DISM_SUFFIX=:\sources\install.esd:6 /LimitAccess"

:: ============================================================
:: ADMINISTRATOR CHECK
:: ============================================================

net session >nul 2>&1

if errorlevel 1 (
    echo [INFO] Requesting administrator permission...
    powershell.exe -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

:: ============================================================
:: LOG DIRECTORY
:: ============================================================

set "LOG_DIR=%~dp0logs"

if not exist "%LOG_DIR%" mkdir "%LOG_DIR%"

for /f %%A in ('powershell.exe -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "TS=%%A"

set "LOG_FILE=%LOG_DIR%\DISM_loop_%TS%.log"

:: ============================================================
:: HEADER
:: ============================================================

echo ============================================================
echo DISM RESTORE HEALTH LOOP
echo START INDEX : %START_INDEX%
echo MAX INDEX   : %MAX_INDEX%
echo PREFIX      : %DISM_PREFIX%
echo SUFFIX      : %DISM_SUFFIX%
echo LOG         : %LOG_FILE%
echo ============================================================

(
    echo ============================================================
    echo DISM RESTORE HEALTH LOOP
    echo START INDEX : %START_INDEX%
    echo MAX INDEX   : %MAX_INDEX%
    echo PREFIX      : %DISM_PREFIX%
    echo SUFFIX      : %DISM_SUFFIX%
    echo START TIME  : %DATE% %TIME%
    echo ============================================================
) > "%LOG_FILE%"

:: ============================================================
:: INITIALIZE
:: ============================================================

set "I=%START_INDEX%"
set "ATTEMPTS=0"
set "FAILURES=0"
set "SUCCESS=0"
set "CHECK=CONTINUE"

:: ============================================================
:: MAIN LOOP
:: ============================================================

:LOOP

:: 64-BIT RANGE COMPARISON

for /f %%A in ('powershell.exe -NoProfile -Command "if ([long]::Parse('!I!') -gt [long]::Parse('%MAX_INDEX%')) { 'STOP' } else { 'CONTINUE' }"') do set "CHECK=%%A"

if "!CHECK!"=="STOP" goto FINISH

set /a ATTEMPTS+=1

set "SOURCE=!DISM_PREFIX!!I!!DISM_SUFFIX!"

echo.
echo ============================================================
echo ATTEMPT: !ATTEMPTS!
echo TRYING INDEX: !I!
echo SOURCE: !SOURCE!
echo TIME: %DATE% %TIME%
echo ============================================================

(
    echo.
    echo ============================================================
    echo [%DATE% %TIME%] TRY INDEX=!I!
    echo SOURCE: !SOURCE!
    echo ============================================================
) >> "%LOG_FILE%"

:: ============================================================
:: INDEX PROGRESS
:: ============================================================

echo.
echo [INDEX PROGRESS]

powershell.exe -NoProfile -Command "$i=[long]::Parse('!I!'); $max=[long]::Parse('%MAX_INDEX%'); $start=[long]::Parse('%START_INDEX%'); $p=if($max -eq $start){100}else{[math]::Min(100,[math]::Max(0,(($i-$start)/($max-$start))*100))}; $n=[int]($p/5); Write-Host ('['+('#' * $n)+('-' * (20-$n))+'] '+('{0:N6}' -f $p)+'%')"

:: ============================================================
:: DISM EXECUTION
::
:: IMPORTANT:
:: No output redirection here.
:: Native DISM progress remains visible.
:: ============================================================

echo.
echo [RUNNING] DISM RESTORE HEALTH
echo [LIVE] DISM native progress follows:
echo.

DISM.exe /Online /Cleanup-Image /RestoreHealth "/Source:esd:!I!:\sources\install.esd:6" /LimitAccess

set "RC=!ERRORLEVEL!"

:: ============================================================
:: RESULT
:: ============================================================

echo.
echo ============================================================
echo RESULT INDEX: !I!
echo EXIT CODE: !RC!
echo ============================================================

(
    echo [%DATE% %TIME%] RESULT INDEX=!I! EXIT=!RC!
) >> "%LOG_FILE%"

if "!RC!"=="00" (
    set "SUCCESS=1"
    echo [SUCCESS] INDEX=!I!
    goto FINISH
)

set /a FAILURES+=1

echo [FAIL] INDEX=!I! EXIT=!RC!

echo [%DATE% %TIME%] FAIL INDEX=!I! EXIT=!RC!>>"%LOG_FILE%"

:: ============================================================
:: CONTINUE - INCREMENT
:: ============================================================

for /f %%A in ('powershell.exe -NoProfile -Command "([long]::Parse('!I!') + 1).ToString()"') do set "I=%%A"

echo.
echo [CONTINUE] NEXT INDEX: !I!

echo [%DATE% %TIME%] CONTINUE NEXT=!I!>>"%LOG_FILE%"

goto LOOP

:: ============================================================
:: FINISH
:: ============================================================

:FINISH

echo.
echo [%DATE% %TIME%] END at i=!I!>>"%LOG_FILE%"

echo.
echo ============================================================
echo LOOP FINISHED
echo ============================================================
echo LAST INDEX : !I!
echo ATTEMPTS   : !ATTEMPTS!
echo FAILURES   : !FAILURES!
echo SUCCESS    : !SUCCESS!
echo LOG        : %LOG_FILE%
echo ============================================================

echo.
echo DISM SYSTEM LOG:
echo %WINDIR%\Logs\DISM\dism.log

echo.
echo Press any key to close this window.
pause >nul

endlocal
exit /b
