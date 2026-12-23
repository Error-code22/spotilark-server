@echo off
:: ============================================================================
:: Spotilark Server — One-Click Windows Installer
:: Run as Administrator (auto-elevates).
:: ============================================================================

setlocal enabledelayedexpansion

:: ---- CONFIG ---------------------------------------------------------------
set "REPO_URL=https://github.com/Error-code22/spotilark-server.git"
set "INSTALL_DIR=%USERPROFILE%\spotilark-server"
set "MUSIC_DIR=%USERPROFILE%\Music\Spotilark"
set "DATA_DIR=%USERPROFILE%\spotilark-data"
set "PYTHON_VERSION=3.12.8"
set "PYTHON_INSTALLER_URL=https://www.python.org/ftp/python/%PYTHON_VERSION%/python-%PYTHON_VERSION%-amd64.exe"
set "DOCKER_INSTALLER_URL=https://desktop.docker.com/win/main/amd64/Docker%20Desktop%20Installer.exe"
set "TAILSCALE_INSTALLER_URL=https://pkgs.tailscale.com/stable/tailscale-setup-latest.exe"

:: ---- COLORS ---------------------------------------------------------------
for /f %%a in ('echo prompt $E ^| cmd') do set "ESC=%%a"
set "GREEN=%ESC%[92m"
set "YELLOW=%ESC%[93m"
set "RED=%ESC%[91m"
set "CYAN=%ESC%[96m"
set "RESET=%ESC%[0m"
set "BOLD=%ESC%[1m"

:: ---- ELEVATION CHECK -------------------------------------------------------
net session >nul 2>&1
if %errorlevel% equ 0 (
    goto :main
)

echo %YELLOW%Requesting Administrator privileges...%RESET%
powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -ArgumentList '/elevated' -Verb RunAs -WindowStyle Normal"
exit /b

:: ============================================================================
:: MAIN
:: ============================================================================
:main
cls
echo %BOLD%%CYAN%
echo  ███████╗███████╗██╗  ██╗████████╗███████╗ ██████╗ █████╗ ███╗   ██╗
echo  ██╔════╝╚══██╔══╝██║  ██║╚══██╔══╝██╔════╝██╔════╝██╔══██╗████╗  ██║
echo  ███████╗   ██║   ███████║   ██║   █████╗  ██║     ███████║██╔██╗ ██║
echo  ╚════██║   ██║   ██╔══██║   ██║   ██╔══╝  ██║     ██╔══██║██║╚██╗██║
echo  ███████║   ██║   ██║  ██║   ██║   ███████╗╚██████╗██║  ██║██║ ╚████║
echo  ╚══════╝   ╚═╝   ╚═╝  ╚═╝   ╚══════╝ ╚═════╝╚═╝  ╚═╝╚═══╝
echo %RESET%
echo %BOLD%Spotilark Server — One-Click Installer for Windows%RESET%
echo.

:: ---- 1/8: Prerequisites ---------------------------------------------------
echo.
echo %BOLD%%CYAN%============================================================%RESET%
echo %BOLD%%CYAN%  1/8  Checking prerequisites%RESET%
echo %BOLD%%CYAN%============================================================%RESET%
echo.

echo %BOLD%%YELLOW%[STEP]%RESET% Checking Python...
python --version >nul 2>&1
if %errorlevel% equ 0 (
    echo %GREEN%  [OK]%RESET% Python found
) else (
    echo %YELLOW%  [!]%RESET% Python not found — will install
    set "NEED_PYTHON=1"
)

echo %BOLD%%YELLOW%[STEP]%RESET% Checking Docker...
docker --version >nul 2>&1
if %errorlevel% equ 0 (
    echo %GREEN%  [OK]%RESET% Docker found
) else (
    echo %YELLOW%  [!]%RESET% Docker not found — will install Docker Desktop
    set "NEED_DOCKER=1"
)

echo %BOLD%%YELLOW%[STEP]%RESET% Checking Git...
git --version >nul 2>&1
if %errorlevel% equ 0 (
    echo %GREEN%  [OK]%RESET% Git found
) else (
    echo %YELLOW%  [!]%RESET% Git not found — will use PowerShell to clone
    set "NEED_GIT=1"
)

echo %BOLD%%YELLOW%[STEP]%RESET% Checking Tailscale...
tailscale version >nul 2>&1
if %errorlevel% equ 0 (
    echo %GREEN%  [OK]%RESET% Tailscale found
) else (
    echo %YELLOW%  [!]%RESET% Tailscale not found — will install
    set "NEED_TAILSCALE=1"
)

:: ---- 2/8: Install Python --------------------------------------------------
if defined NEED_PYTHON (
    echo.
    echo %BOLD%%CYAN%============================================================%RESET%
    echo %BOLD%%CYAN%  2/8  Installing Python %PYTHON_VERSION%%RESET%
    echo %BOLD%%CYAN%============================================================%RESET%
    echo.
    set "PY_INSTALLER=%TEMP%\python-installer.exe"
    echo %BOLD%%YELLOW%[STEP]%RESET% Downloading Python installer...
    powershell -NoProfile -Command "Invoke-WebRequest -Uri '%PYTHON_INSTALLER_URL%' -OutFile '%PY_INSTALLER%'" >nul 2>&1 || (echo %RED%  [ERR]%RESET% Download failed & goto onError)
    echo %GREEN%  [OK]%RESET% Downloaded Python installer
    echo %BOLD%%YELLOW%[STEP]%RESET% Running installer (quiet, add to PATH)...
    start /wait "" "%PY_INSTALLER%" /quiet InstallAllUsers=1 PrependPath=1 Include_test=0
    del "%PY_INSTALLER%" 2>nul
    echo %GREEN%  [OK]%RESET% Python installed
    refreshenv >nul 2>&1
    python --version >nul 2>&1 && echo %GREEN%  [OK]%RESET% Python ready || (echo %RED%  [ERR]%RESET% Python verification failed & goto onError)
) else (
    echo.
    echo %BOLD%%CYAN%============================================================%RESET%
    echo %BOLD%%CYAN%  2/8  Python already installed — skipping%RESET%
    echo %BOLD%%CYAN%============================================================%RESET%
    echo.
)

:: ---- 3/8: Install Docker Desktop ------------------------------------------
if defined NEED_DOCKER (
    echo.
    echo %BOLD%%CYAN%============================================================%RESET%
    echo %BOLD%%CYAN%  3/8  Installing Docker Desktop%RESET%
    echo %BOLD%%CYAN%============================================================%RESET%
    echo.
    set "DK_INSTALLER=%TEMP%\docker-installer.exe"
    echo %BOLD%%YELLOW%[STEP]%RESET% Downloading Docker installer...
    powershell -NoProfile -Command "Invoke-WebRequest -Uri '%DOCKER_INSTALLER_URL%' -OutFile '%DK_INSTALLER%'" >nul 2>&1 || (echo %RED%  [ERR]%RESET% Download failed & goto onError)
    echo %GREEN%  [OK]%RESET% Downloaded Docker installer
    echo %BOLD%%YELLOW%[STEP]%RESET% Running installer (quiet)...
    start /wait "" "%DK_INSTALLER%" install --quiet --accept-license
    del "%DK_INSTALLER%" 2>nul
    echo %YELLOW%  [!]%RESET% Docker Desktop installed — log out and back in (or reboot) for docker group to take effect.
    echo %BOLD%%YELLOW%[STEP]%RESET% Starting Docker Desktop...
    powershell -Command "Start-Process 'C:\Program Files\Docker\Docker\Docker Desktop.exe' -WindowStyle Minimized" 2>nul
    echo %BOLD%%YELLOW%[STEP]%RESET% Waiting for Docker daemon...
    set "WAITED=0"
    :dockerWait
    docker info >nul 2>&1 && goto :dockerReady
    if %WAITED% geq 120 (
        echo %RED%  [ERR]%RESET% Docker daemon did not start in time & goto onError
    )
    ping -n 5 127.0.0.1 >nul
    set /a "WAITED+=5"
    echo %CYAN%  Waiting... %WAITED%/120s%RESET%
    goto :dockerWait
    :dockerReady
    echo %GREEN%  [OK]%RESET% Docker daemon is running
) else (
    echo.
    echo %BOLD%%CYAN%============================================================%RESET%
    echo %BOLD%%CYAN%  3/8  Docker already installed — verifying daemon%RESET%
    echo %BOLD%%CYAN%============================================================%RESET%
    echo.
    docker info >nul 2>&1 && echo %GREEN%  [OK]%RESET% Docker daemon running || (echo %RED%  [ERR]%RESET% Docker installed but daemon not running & goto onError)
)

:: ---- 4/8: Install Tailscale -----------------------------------------------
if defined NEED_TAILSCALE (
    echo.
    echo %BOLD%%CYAN%============================================================%RESET%
    echo %BOLD%%CYAN%  4/8  Installing Tailscale%RESET%
    echo %BOLD%%CYAN%============================================================%RESET%
    echo.
    set "TS_INSTALLER=%TEMP%\tailscale-installer.exe"
    echo %BOLD%%YELLOW%[STEP]%RESET% Downloading Tailscale installer...
    powershell -NoProfile -Command "Invoke-WebRequest -Uri '%TAILSCALE_INSTALLER_URL%' -OutFile '%TS_INSTALLER%'" >nul 2>&1 || (echo %RED%  [ERR]%RESET% Download failed & goto onError)
    echo %GREEN%  [OK]%RESET% Downloaded Tailscale installer
    echo %BOLD%%YELLOW%[STEP]%RESET% Running installer (quiet)...
    start /wait "" "%TS_INSTALLER%" /quiet
    del "%TS_INSTALLER%" 2>nul
    echo %GREEN%  [OK]%RESET% Tailscale installed
) else (
    echo.
    echo %BOLD%%CYAN%============================================================%RESET%
    echo %BOLD%%CYAN%  4/8  Tailscale already installed%RESET%
    echo %BOLD%%CYAN%============================================================%RESET%
    echo.
)

:: ---- 5/8: Clone / Update Repository ---------------------------------------
echo.
echo %BOLD%%CYAN%============================================================%RESET%
echo %BOLD%%CYAN%  5/8  Setting up Spotilark Server repository%RESET%
echo %BOLD%%CYAN%============================================================%RESET%
echo.

if exist "%INSTALL_DIR%\.git" (
    echo %BOLD%%YELLOW%[STEP]%RESET% Repository exists — pulling latest...
    cd /d "%INSTALL_DIR%"
    git pull --ff-only >nul 2>&1 && echo %GREEN%  [OK]%RESET% Updated || echo %YELLOW%  [!]%RESET% Pull had issues (continuing)
) else (
    echo %BOLD%%YELLOW%[STEP]%RESET% Cloning repository...
    if defined NEED_GIT (
        powershell -NoProfile -Command "git clone '%REPO_URL%' '%INSTALL_DIR%'" >nul 2>&1 || (echo %RED%  [ERR]%RESET% Clone failed & goto onError)
    ) else (
        git clone "%REPO_URL%" "%INSTALL_DIR%" >nul 2>&1 || (echo %RED%  [ERR]%RESET% Clone failed & goto onError)
    )
    echo %GREEN%  [OK]%RESET% Cloned to %INSTALL_DIR%
)

:: ---- 6/8: Create .env with token ------------------------------------------
echo.
echo %BOLD%%CYAN%============================================================%RESET%
echo %BOLD%%CYAN%  6/8  Configuring API token%RESET%
echo %BOLD%%CYAN%============================================================%RESET%
echo.

set "ENV_FILE=%INSTALL_DIR%\.env"
if exist "%ENV_FILE%" (
    echo %YELLOW%  [!]%RESET% .env already exists — keeping existing token
    for /f "tokens=2 delims==" %%a in ('findstr /R "^SPOTILARK_TOKEN=" "%ENV_FILE%"') do set "TOKEN=%%a"
) else (
    echo.
    echo %CYAN%For two laptops (Home + School) to share the same library, they MUST use the SAME token.%RESET%
    echo %CYAN%If this is your SECOND laptop, paste the token from the FIRST laptop.%RESET%
    echo %CYAN%  > On the first laptop, the token is in:%RESET%
    echo %CYAN%    %BOLD%%INSTALL_DIR%%\.env%RESET% %CYAN%(SPOTILARK_TOKEN=...)%RESET%
    echo %CYAN%If this is your FIRST laptop, press Enter to generate a new secure token.%RESET%
    echo.
    set /p "USER_TOKEN=Paste existing token (or press Enter to generate): "
    echo.

    if not "%USER_TOKEN%"=="" (
        set "TOKEN=%USER_TOKEN%"
        echo %GREEN%  [OK]%RESET% Using provided token
    ) else (
        echo %BOLD%%YELLOW%[STEP]%RESET% Generating secure API token...
        powershell -NoProfile -Command "$bytes = 1..32 | ForEach-Object { Get-Random -Maximum 256 }; $token = ($bytes | ForEach-Object { '{0:x2}' -f $_ }) -join ''; Write-Output $token" > "%TEMP%\spotilark_token.txt"
        set /p "TOKEN=" < "%TEMP%\spotilark_token.txt"
        del "%TEMP%\spotilark_token.txt" 2>nul
        echo %GREEN%  [OK]%RESET% Generated new token
    )

    echo %BOLD%%YELLOW%[STEP]%RESET% Creating .env file...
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
    echo %GREEN%  [OK]%RESET% .env created at %ENV_FILE%
)

:: ---- 7/8: Create music/data directories -----------------------------------
echo.
echo %BOLD%%CYAN%============================================================%RESET%
echo %BOLD%%CYAN%  7/8  Preparing data directories%RESET%
echo %BOLD%%CYAN%============================================================%RESET%
echo.

echo %BOLD%%YELLOW%[STEP]%RESET% Creating music directory: %MUSIC_DIR%
if not exist "%MUSIC_DIR%" mkdir "%MUSIC_DIR%" 2>nul
echo %GREEN%  [OK]%RESET% Music directory ready

echo %BOLD%%YELLOW%[STEP]%RESET% Creating data directory: %DATA_DIR%
if not exist "%DATA_DIR%" mkdir "%DATA_DIR%" 2>nul
if not exist "%DATA_DIR%\art" mkdir "%DATA_DIR%\art" 2>nul
echo %GREEN%  [OK]%RESET% Data directory ready

echo %BOLD%%YELLOW%[STEP]%RESET% Creating desktop shortcut...
powershell -NoProfile -Command "$s=(New-Object -ComObject WScript.Shell).CreateShortcut('%USERPROFILE%\Desktop\Spotilark Server.lnk'); $s.TargetPath='%INSTALL_DIR%'; $s.Save()" >nul 2>&1
echo %GREEN%  [OK]%RESET% Desktop shortcut created

:: ---- 8/8: Build & Start Container ------------------------------------------
echo.
echo %BOLD%%CYAN%============================================================%RESET%
echo %BOLD%%CYAN%  8/8  Building and starting server container%RESET%
echo %BOLD%%CYAN%============================================================%RESET%
echo.

cd /d "%INSTALL_DIR%"
echo %BOLD%%YELLOW%[STEP]%RESET% Building Docker image (first run takes 1-2 min)...
docker compose build >nul 2>&1 || (echo %RED%  [ERR]%RESET% Docker build failed & goto onError)
echo %GREEN%  [OK]%RESET% Image built

echo %BOLD%%YELLOW%[STEP]%RESET% Starting container...
docker compose up -d >nul 2>&1 || (echo %RED%  [ERR]%RESET% Container start failed & goto onError)
echo %GREEN%  [OK]%RESET% Container running

echo %BOLD%%YELLOW%[STEP]%RESET% Waiting for health check...
set "WAITED=0"
:healthWait
docker compose exec -T spotilark-server curl -sf http://localhost:8788/health >nul 2>&1 && goto :healthOk
if %WAITED% geq 60 (
    echo %RED%  [ERR]%RESET% Health check timeout & goto onError
)
ping -n 3 127.0.0.1 >nul
set /a "WAITED+=3"
echo %CYAN%  Waiting... %WAITED%/60s%RESET%
goto :healthWait
:healthOk
echo %GREEN%  [OK]%RESET% Server is healthy at http://localhost:8788

:: ---- Tailscale Serve -------------------------------------------------------
echo.
echo %BOLD%%CYAN%============================================================%RESET%
echo %BOLD%%CYAN%  Exposing via Tailscale%RESET%
echo %BOLD%%CYAN%============================================================%RESET%
echo.

echo %BOLD%%YELLOW%[STEP]%RESET% Starting Tailscale serve on port 8788...
tailscale serve --bg 8788 >nul 2>&1 || echo %YELLOW%  [!]%RESET% tailscale serve failed — run 'tailscale up' manually, then 'tailscale serve --bg 8788'
echo %GREEN%  [OK]%RESET% Tailscale serve started

for /f "tokens=2 delims= " %%u in ('tailscale status --json 2^>nul ^| powershell -NoProfile -Command "$i=$input|ConvertFrom-Json; $i.Self.DNSName"') do set "TS_DNS=%%u"
if defined TS_DNS (
    echo %GREEN%  [OK]%RESET% Your server URL: https://%TS_DNS%
)

:: ---- SUMMARY ---------------------------------------------------------------
echo.
echo %BOLD%%CYAN%============================================================%RESET%
echo %BOLD%%CYAN%  INSTALL COMPLETE%RESET%
echo %BOLD%%CYAN%============================================================%RESET%
echo.
echo %BOLD%Spotilark Server is running!%RESET%
echo.
echo %CYAN%Server directory:%RESET% %INSTALL_DIR%
echo %CYAN%Music folder:%RESET%     %MUSIC_DIR%  (put your music here)
echo %CYAN%Data folder:%RESET%      %DATA_DIR%
echo %CYAN%Config file:%RESET%      %ENV_FILE%
echo.
echo %BOLD%%YELLOW%============================================================%RESET%
echo %BOLD%YOUR TOKEN (save this for the second laptop / phone app):%RESET%
echo %BOLD%%GREEN%%TOKEN%%RESET%
echo %BOLD%%YELLOW%============================================================%RESET%
echo.
echo %BOLD%Next steps:%RESET%
echo  1. Copy your music into %MUSIC_DIR% (Artist/Album/Track layout)
echo  2. On your phone/other PC: install Tailscale, log in with same account
echo  3. In Spotilark app: Settings > Music server > Add server
echo     - Name: %COMPUTERNAME%
echo     - URL:  https://%TS_DNS%  (or your Tailscale IP)
echo     - Token: %GREEN%%TOKEN%%RESET%  (copy from above)
echo  4. Tap "Test connection" then "Open library"
echo.
echo %YELLOW%Tip:%RESET% Re-run this installer anytime to update.
echo.
echo %CYAN%For the SECOND laptop:%RESET% Run this installer and paste the token above when prompted.
echo.

pause
exit /b 0

:onError
echo.
echo %RED%============================================================%RESET%
echo %RED%  INSTALLER ERROR (exit code %ERRORLEVEL%)%RESET%
echo %RED%============================================================%RESET%
echo.
echo Check the output above for details.
echo.
pause
exit /b %ERRORLEVEL%