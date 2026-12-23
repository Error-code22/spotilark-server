@echo off
:: ============================================================================
:: Spotilark Server — One-Click Windows Installer
:: Run as Administrator (auto-elevates). Logs to install.log.
:: ============================================================================

set INSTALL_DIR=%USERPROFILE%\spotilark-server
set MUSIC_DIR=%USERPROFILE%\Music\Spotilark
set DATA_DIR=%USERPROFILE%\spotilark-data

:: Log all output to install.log in current dir
echo === Spotilark Server Installer Log === > "%~dp0install.log"
echo Started: %DATE% %TIME% >> "%~dp0install.log"

:: ---- ELEVATION CHECK -------------------------------------------------------
net session >nul 2>&1
if %errorlevel% equ 0 goto :main

echo Requesting Administrator privileges...
powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -ArgumentList '/elevated' -Verb RunAs -WindowStyle Normal"
exit /b

:: ============================================================================
:: MAIN
:: ============================================================================
:main
cls
echo Spotilark Server — One-Click Installer for Windows
echo.

echo Log also written to: %~dp0install.log
echo.

(
:: ---- 1/8: Prerequisites ---------------------------------------------------
echo ============================================================
echo  1/8  Checking prerequisites
echo ============================================================
echo.

echo [STEP] Checking Python...
python --version >nul 2>&1
if %errorlevel% equ 0 (
    echo [OK] Python found
) else (
    echo [!] Python not found — will install
    set NEED_PYTHON=1
)

echo [STEP] Checking Docker...
docker --version >nul 2>&1
if %errorlevel% equ 0 (
    echo [OK] Docker found
) else (
    echo [!] Docker not found — will install Docker Desktop
    set NEED_DOCKER=1
)

echo [STEP] Checking Git...
git --version >nul 2>&1
if %errorlevel% equ 0 (
    echo [OK] Git found
) else (
    echo [!] Git not found — will use PowerShell to clone
    set NEED_GIT=1
)

echo [STEP] Checking Tailscale...
tailscale version >nul 2>&1
if %errorlevel% equ 0 (
    echo [OK] Tailscale found
) else (
    echo [!] Tailscale not found — will install
    set NEED_TAILSCALE=1
)

:: ---- 2/8: Install Python --------------------------------------------------
if defined NEED_PYTHON (
    echo.
    echo ============================================================
    echo  2/8  Installing Python
    echo ============================================================
    echo.
    echo [STEP] Downloading Python installer...
    powershell -NoProfile -Command "Invoke-WebRequest -Uri 'https://www.python.org/ftp/python/3.12.8/python-3.12.8-amd64.exe' -OutFile '%TEMP%\python-installer.exe'" >nul 2>&1 || (echo [ERR] Download failed & goto onError)
    echo [OK] Downloaded Python installer
    echo [STEP] Running installer (quiet, add to PATH)...
    start /wait "" "%TEMP%\python-installer.exe" /quiet InstallAllUsers=1 PrependPath=1 Include_test=0
    del "%TEMP%\python-installer.exe" 2>nul
    echo [OK] Python installed
    refreshenv >nul 2>&1
    python --version >nul 2>&1 && echo [OK] Python ready || (echo [ERR] Python verification failed & goto onError)
) else (
    echo.
    echo ============================================================
    echo  2/8  Python already installed — skipping
    echo ============================================================
    echo.
)

:: ---- 3/8: Install Docker Desktop ------------------------------------------
if defined NEED_DOCKER (
    echo.
    echo ============================================================
    echo  3/8  Installing Docker Desktop
    echo ============================================================
    echo.
    echo [STEP] Downloading Docker installer...
    powershell -NoProfile -Command "Invoke-WebRequest -Uri 'https://desktop.docker.com/win/main/amd64/Docker%20Desktop%20Installer.exe' -OutFile '%TEMP%\docker-installer.exe'" >nul 2>&1 || (echo [ERR] Download failed & goto onError)
    echo [OK] Downloaded Docker installer
    echo [STEP] Running installer (quiet)...
    start /wait "" "%TEMP%\docker-installer.exe" install --quiet --accept-license
    del "%TEMP%\docker-installer.exe" 2>nul
    echo [!] Docker Desktop installed — log out and back in (or reboot) for docker group to take effect.
    echo [STEP] Starting Docker Desktop...
    powershell -Command "Start-Process 'C:\Program Files\Docker\Docker\Docker Desktop.exe' -WindowStyle Minimized" 2>nul
    echo [STEP] Waiting for Docker daemon...
    set WAITED=0
    :dockerWait
    docker info >nul 2>&1 && goto :dockerReady
    if %WAITED% geq 120 (
        echo [ERR] Docker daemon did not start in time & goto onError
    )
    ping -n 5 127.0.0.1 >nul
    set /a WAITED+=5
    echo   Waiting... %WAITED%/120s
    goto :dockerWait
    :dockerReady
    echo [OK] Docker daemon is running
) else (
    echo.
    echo ============================================================
    echo  3/8  Docker already installed — verifying daemon
    echo ============================================================
    echo.
    docker info >nul 2>&1 && echo [OK] Docker daemon running || (echo [ERR] Docker installed but daemon not running & goto onError)
)

:: ---- 4/8: Install Tailscale -----------------------------------------------
if defined NEED_TAILSCALE (
    echo.
    echo ============================================================
    echo  4/8  Installing Tailscale
    echo ============================================================
    echo.
    echo [STEP] Downloading Tailscale installer...
    powershell -NoProfile -Command "Invoke-WebRequest -Uri 'https://pkgs.tailscale.com/stable/tailscale-setup-latest.exe' -OutFile '%TEMP%\tailscale-installer.exe'" >nul 2>&1 || (echo [ERR] Download failed & goto onError)
    echo [OK] Downloaded Tailscale installer
    echo [STEP] Running installer (quiet)...
    start /wait "" "%TEMP%\tailscale-installer.exe" /quiet
    del "%TEMP%\tailscale-installer.exe" 2>nul
    echo [OK] Tailscale installed
) else (
    echo.
    echo ============================================================
    echo  4/8  Tailscale already installed
    echo ============================================================
    echo.
)

:: ---- 5/8: Clone / Update Repository ---------------------------------------
echo.
echo ============================================================
echo  5/8  Setting up Spotilark Server repository
echo ============================================================
echo.

if exist "%INSTALL_DIR%\.git" (
    echo [STEP] Repository exists — pulling latest...
    cd /d "%INSTALL_DIR%"
    git pull --ff-only >nul 2>&1 && echo [OK] Updated || echo [!] Pull had issues (continuing)
) else (
    echo [STEP] Cloning repository...
    if defined NEED_GIT (
        powershell -NoProfile -Command "git clone 'https://github.com/Error-code22/spotilark-server.git' '%INSTALL_DIR%'" >nul 2>&1 || (echo [ERR] Clone failed & goto onError)
    ) else (
        git clone "https://github.com/Error-code22/spotilark-server.git" "%INSTALL_DIR%" >nul 2>&1 || (echo [ERR] Clone failed & goto onError)
    )
    echo [OK] Cloned to %INSTALL_DIR%
)

:: ---- 6/8: Create .env with token ------------------------------------------
echo.
echo ============================================================
echo  6/8  Configuring API token
echo ============================================================
echo.

set ENV_FILE=%INSTALL_DIR%\.env
if exist "%ENV_FILE%" (
    echo [!] .env already exists — keeping existing token
    for /f "tokens=2 delims==" %%a in ('findstr /R "^SPOTILARK_TOKEN=" "%ENV_FILE%"') do set TOKEN=%%a
) else (
    echo.
    echo For two laptops (Home + School) to share the same library, they MUST use the SAME token.
    echo If this is your SECOND laptop, paste the token from the FIRST laptop.
    echo   > On the first laptop, the token is in:
    echo     %INSTALL_DIR%\.env  (SPOTILARK_TOKEN=...)
    echo If this is your FIRST laptop, press Enter to generate a new secure token.
    echo.
    set /p USER_TOKEN=Paste existing token (or press Enter to generate): 
    echo.

    if not "%USER_TOKEN%"=="" (
        set TOKEN=%USER_TOKEN%
        echo [OK] Using provided token
    ) else (
        echo [STEP] Generating secure API token...
        powershell -NoProfile -Command "$bytes = 1..32 | ForEach-Object { Get-Random -Maximum 256 }; $token = ($bytes | ForEach-Object { '{0:x2}' -f $_ }) -join ''; Write-Output $token" > "%TEMP%\spotilark_token.txt"
        set /p TOKEN= < "%TEMP%\spotilark_token.txt"
        del "%TEMP%\spotilark_token.txt" 2>nul
        echo [OK] Generated new token
    )

    echo [STEP] Creating .env file...
    > "%ENV_FILE%" (
        echo # Spotilark Server — Auto-generated by installer
        echo # Do not commit this file; it contains your secret token
        echo.
        echo SPOTILARK_TOKEN=%TOKEN%
        echo.
        echo # Optional overrides (defaults shown)
        echo SPOTILARK_NAME=%COMPUTERNAME%
        echo SPOTILARK_PORT=8788
        echo SPOTILARK_SCAN_INTERVAL_SECONDS=300
        echo.
        echo # Host paths mounted into container
        echo SPOTILARK_MUSIC_DIR=%MUSIC_DIR%
        echo SPOTILARK_DATA_DIR=%DATA_DIR%
    )
    echo [OK] .env created at %ENV_FILE%
)

:: ---- 7/8: Create music/data directories -----------------------------------
echo.
echo ============================================================
echo  7/8  Preparing data directories
echo ============================================================
echo.

echo [STEP] Creating music directory: %MUSIC_DIR%
if not exist "%MUSIC_DIR%" mkdir "%MUSIC_DIR%" 2>nul
echo [OK] Music directory ready

echo [STEP] Creating data directory: %DATA_DIR%
if not exist "%DATA_DIR%" mkdir "%DATA_DIR%" 2>nul
if not exist "%DATA_DIR%\art" mkdir "%DATA_DIR%\art" 2>nul
echo [OK] Data directory ready

echo [STEP] Creating desktop shortcut...
powershell -NoProfile -Command "$s=(New-Object -ComObject WScript.Shell).CreateShortcut('%USERPROFILE%\Desktop\Spotilark Server.lnk'); $s.TargetPath='%INSTALL_DIR%'; $s.Save()" >nul 2>&1
echo [OK] Desktop shortcut created

:: ---- 8/8: Build & Start Container ------------------------------------------
echo.
echo ============================================================
echo  8/8  Building and starting server container
echo ============================================================
echo.

cd /d "%INSTALL_DIR%"
echo [STEP] Building Docker image (first run takes 1-2 min)...
docker compose build >nul 2>&1 || (echo [ERR] Docker build failed & goto onError)
echo [OK] Image built

echo [STEP] Starting container...
docker compose up -d >nul 2>&1 || (echo [ERR] Container start failed & goto onError)
echo [OK] Container running

echo [STEP] Waiting for health check...
set WAITED=0
:healthWait
docker compose exec -T spotilark-server curl -sf http://localhost:8788/health >nul 2>&1 && goto :healthOk
if %WAITED% geq 60 (
    echo [ERR] Health check timeout & goto onError
)
ping -n 3 127.0.0.1 >nul
set /a WAITED+=5
echo   Waiting... %WAITED%/60s
goto :healthWait
:healthOk
echo [OK] Server is healthy at http://localhost:8788

:: ---- Tailscale Serve -------------------------------------------------------
echo.
echo ============================================================
echo  Exposing via Tailscale
echo ============================================================
echo.

echo [STEP] Starting Tailscale serve on port 8788...
tailscale serve --bg 8788 >nul 2>&1 || echo [!] tailscale serve failed — run 'tailscale up' manually, then 'tailscale serve --bg 8788'
echo [OK] Tailscale serve started

for /f "tokens=2 delims= " %%u in ('tailscale status --json 2^>nul ^| powershell -NoProfile -Command "$i=$input|ConvertFrom-Json; $i.Self.DNSName"') do set TS_DNS=%%u
if defined TS_DNS (
    echo [OK] Your server URL: https://%TS_DNS%
)

:: ---- SUMMARY ---------------------------------------------------------------
echo.
echo ============================================================
echo  INSTALL COMPLETE
echo ============================================================
echo.
echo Spotilark Server is running!
echo.
echo Server directory: %INSTALL_DIR%
echo Music folder:     %MUSIC_DIR%  (put your music here)
echo Data folder:      %DATA_DIR%
echo Config file:      %ENV_FILE%
echo.
echo ============================================================
echo YOUR TOKEN (save this for the second laptop / phone app):
echo %TOKEN%
echo ============================================================
echo.
echo Next steps:
echo  1. Copy your music into %MUSIC_DIR% (Artist/Album/Track layout)
echo  2. On your phone/other PC: install Tailscale, log in with same account
echo  3. In Spotilark app: Settings > Music server > Add server
echo     - Name: %COMPUTERNAME%
echo     - URL:  https://%TS_DNS%  (or your Tailscale IP)
echo     - Token: %TOKEN%  (copy from above)
echo  4. Tap "Test connection" then "Open library"
echo.
echo Tip: Re-run this installer anytime to update.
echo.
echo For the SECOND laptop: Run this installer and paste the token above when prompted.
echo.

) >> "%~dp0install.log" 2>&1

echo.
echo Log saved to: %~dp0install.log
echo.
pause
exit /b 0

:onError
echo.
echo ============================================================
echo INSTALLER ERROR (exit code %ERRORLEVEL%)
echo ============================================================
echo.
echo Check the output above and %~dp0install.log for details.
echo.
pause
exit /b %ERRORLEVEL%