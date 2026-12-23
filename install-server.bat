@echo off
:: ============================================================================
:: Spotilark Server — One-Click Windows Installer
:: Run as Administrator (auto-elevates). Shows progress bars for each step.
:: ============================================================================

setlocal enabledelayedexpansion

:: ---- ERROR HANDLER --------------------------------------------------------
:: Catch any unhandled error and pause so user can read it
set "ERROR_TRAP=1"
if "%1"=="/elevated" set "ERROR_TRAP=0"
goto :skipErrorHandler

:errorHandler
if "%ERROR_TRAP%"=="1" (
    echo.
    echo %RED%============================================================%RESET%
    echo %RED%  INSTALLER ERROR (exit code %ERRORLEVEL%)%RESET%
    echo %RED%============================================================%RESET%
    echo.
    echo Check the output above for details.
    echo.
    pause
    exit /b %ERRORLEVEL%
)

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

:skipErrorHandler
goto :checkAdmin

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

:: ---- HELPERS --------------------------------------------------------------
:printHeader
echo.
echo %BOLD%%CYAN%============================================================%RESET%
echo %BOLD%%CYAN%  %~1%RESET%
echo %BOLD%%CYAN%============================================================%RESET%
echo.

:printStep
echo %BOLD%%YELLOW%[STEP]%RESET% %~1

:printOk
echo %GREEN%  [OK]%RESET% %~1

:printWarn
echo %YELLOW%  [!]%RESET% %~1

:printErr
echo %RED%  [ERR]%RESET% %~1

:progressBar
:: Usage: call :progressBar "Label" current total [width]
set "lbl=%~1"
set /a "cur=%~2"
set /a "tot=%~3"
set "wid=%~4"
if "%wid%"=="" set "wid=40"
set /a "pct=cur*100/tot"
set /a "filled=cur*wid/tot"
set "bar="
for /l %%i in (1,1,%filled%) do set "bar=!bar!█"
set /a "empty=wid-filled"
for /l %%i in (1,1,%empty%) do set "bar=!bar!░"
echo %CYAN%  %lbl% %BOLD%[%bar%] %pct%%% %RESET% !cur!/!tot!
goto :eof

:downloadWithProgress
:: Usage: call :downloadWithProgress "URL" "OutputPath" "Label"
set "url=%~1"
set "out=%~2"
set "lbl=%~3"
powershell -NoProfile -Command ^
  "$wc = New-Object System.Net.WebClient; ^
   $wc.DownloadProgressChanged += { param($s,$e) Write-Progress -Activity '%lbl%' -Status 'Downloading...' -PercentComplete $e.ProgressPercentage }; ^
   try { $wc.DownloadFile('%url%', '%out%'); Write-Host 'OK' } catch { Write-Host 'FAIL: ' $_.Exception.Message; exit 1 }" 2>&1 | findstr /v "DownloadProgressChanged"
if errorlevel 1 (call :printErr "Download failed: %lbl%" & goto onError)
echo %GREEN%  Downloaded: %lbl%%RESET%
goto :eof

:runHidden
:: Run a command hidden, wait for completion
powershell -NoProfile -WindowStyle Hidden -Command "Start-Process -FilePath '%~1' -ArgumentList '%~2' -Wait -WindowStyle Hidden"
goto :eof

:: ---- ELEVATION CHECK ------------------------------------------------------
:checkAdmin
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo %YELLOW%Requesting Administrator privileges...%RESET%
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -ArgumentList '/elevated' -Verb RunAs -WindowStyle Normal"
    exit /b
)
:: Already elevated — return to caller and continue to main
exit /b

:: ============================================================================
:: MAIN
:: ============================================================================
call :checkAdmin

cls
echo %BOLD%%CYAN%
echo  ███████╗████████╗██╗  ██╗████████╗███████╗ ██████╗ █████╗ ███╗   ██╗
echo  ██╔════╝╚══██╔══╝██║  ██║╚══██╔══╝██╔════╝██╔════╝██╔══██╗████╗  ██║
echo  ███████╗   ██║   ███████║   ██║   █████╗  ██║     ███████║██╔██╗ ██║
echo  ╚════██║   ██║   ██╔══██║   ██║   ██╔══╝  ██║     ██╔══██║██║╚██╗██║
echo  ███████║   ██║   ██║  ██║   ██║   ███████╗╚██████╗██║  ██║██║ ╚████║
echo  ╚══════╝   ╚═╝   ╚═╝  ╚═╝   ╚═╝   ╚══════╝ ╚═════╝╚═╝  ╚═╝╚═╝  ╚═══╝
echo %RESET%
echo %BOLD%Spotilark Server — One-Click Installer for Windows%RESET%
echo.

:: ---- 1/8: Prerequisites ---------------------------------------------------
call :printHeader "1/8  Checking prerequisites"

call :printStep "Checking Python..."
python --version >nul 2>&1
if %errorlevel% equ 0 (
    for /f "tokens=2" %%v in ('python --version') do set "PY_VER=%%v"
    call :printOk "Python %PY_VER% found"
) else (
    call :printWarn "Python not found — will install"
    set "NEED_PYTHON=1"
)

call :printStep "Checking Docker..."
docker --version >nul 2>&1
if %errorlevel% equ 0 (
    for /f "tokens=3" %%v in ('docker --version') do set "DK_VER=%%v"
    call :printOk "Docker %%v found"
) else (
    call :printWarn "Docker not found — will install Docker Desktop"
    set "NEED_DOCKER=1"
)

call :printStep "Checking Git..."
git --version >nul 2>&1
if %errorlevel% equ 0 (
    call :printOk "Git found"
) else (
    call :printWarn "Git not found — will use PowerShell to clone"
    set "NEED_GIT=1"
)

call :printStep "Checking Tailscale..."
tailscale version >nul 2>&1
if %errorlevel% equ 0 (
    call :printOk "Tailscale found"
) else (
    call :printWarn "Tailscale not found — will install"
    set "NEED_TAILSCALE=1"
)

:: ---- 2/8: Install Python --------------------------------------------------
if defined NEED_PYTHON (
    call :printHeader "2/8  Installing Python %PYTHON_VERSION%"
    set "PY_INSTALLER=%TEMP%\python-installer.exe"
    call :downloadWithProgress "%PYTHON_INSTALLER_URL%" "%PY_INSTALLER%" "Python %PYTHON_VERSION%"
    call :printStep "Running installer (quiet, add to PATH)..."
    start /wait "" "%PY_INSTALLER%" /quiet InstallAllUsers=1 PrependPath=1 Include_test=0
    del "%PY_INSTALLER%" 2>nul
    call :printOk "Python installed — restarting shell to refresh PATH"
    refreshenv >nul 2>&1
    python --version >nul 2>&1 && call :printOk "Python ready" || (call :printErr "Python install verification failed" & exit /b 1)
) else (
    call :printHeader "2/8  Python already installed — skipping"
)

:: ---- 3/8: Install Docker Desktop ------------------------------------------
if defined NEED_DOCKER (
    call :printHeader "3/8  Installing Docker Desktop"
    set "DK_INSTALLER=%TEMP%\docker-installer.exe"
    call :downloadWithProgress "%DOCKER_INSTALLER_URL%" "%DK_INSTALLER%" "Docker Desktop"
    call :printStep "Running installer (quiet)..."
    start /wait "" "%DK_INSTALLER%" install --quiet --accept-license
    del "%DK_INSTALLER%" 2>nul
    call :printWarn "Docker Desktop installed — you MUST log out and back in (or reboot) for docker group to take effect."
    call :printStep "Starting Docker Desktop service..."
    powershell -Command "Start-Process 'C:\Program Files\Docker\Docker\Docker Desktop.exe' -WindowStyle Minimized" 2>nul
    call :printStep "Waiting for Docker daemon (up to 120s)..."
    set "WAITED=0"
    :dockerWait
    docker info >nul 2>&1 && goto :dockerReady
    if %WAITED% geq 120 (call :printErr "Docker daemon did not start in time" & exit /b 1)
    ping -n 5 127.0.0.1 >nul
    set /a "WAITED+=5"
    call :progressBar "Docker daemon" !WAITED! 120
    goto :dockerWait
    :dockerReady
    call :printOk "Docker daemon is running"
) else (
    call :printHeader "3/8  Docker already installed — verifying daemon"
    docker info >nul 2>&1 && call :printOk "Docker daemon running" || (call :printErr "Docker installed but daemon not running — start Docker Desktop manually" & exit /b 1)
)

:: ---- 4/8: Install Tailscale -----------------------------------------------
if defined NEED_TAILSCALE (
    call :printHeader "4/8  Installing Tailscale"
    set "TS_INSTALLER=%TEMP%\tailscale-installer.exe"
    call :downloadWithProgress "%TAILSCALE_INSTALLER_URL%" "%TS_INSTALLER%" "Tailscale"
    call :printStep "Running installer (quiet)..."
    start /wait "" "%TS_INSTALLER%" /quiet
    del "%TS_INSTALLER%" 2>nul
    call :printOk "Tailscale installed"
) else (
    call :printHeader "4/8  Tailscale already installed"
)

:: ---- 5/8: Clone / Update Repository ---------------------------------------
call :printHeader "5/8  Setting up Spotilark Server repository"

if exist "%INSTALL_DIR%\.git" (
    call :printStep "Repository exists — pulling latest..."
    cd /d "%INSTALL_DIR%"
    git pull --ff-only 2>&1 | findstr /v "^$" && call :printOk "Updated" || call :printWarn "Pull had issues (continuing)"
) else (
    call :printStep "Cloning repository..."
    if defined NEED_GIT (
        powershell -Command "git clone '%REPO_URL%' '%INSTALL_DIR%'" 2>&1 | findstr /v "^$"
    ) else (
        git clone "%REPO_URL%" "%INSTALL_DIR%" 2>&1 | findstr /v "^$"
    )
    if errorlevel 1 (call :printErr "Clone failed" & exit /b 1)
    call :printOk "Cloned to %INSTALL_DIR%"
)

:: ---- 6/8: Create .env with token (prompt or generate) --------------------
call :printHeader "6/8  Configuring API token"

set "ENV_FILE=%INSTALL_DIR%\.env"
if exist "%ENV_FILE%" (
    call :printWarn ".env already exists — keeping existing token"
    :: Extract token from existing .env
    for /f "tokens=2 delims==" %%a in ('findstr /R "^SPOTILARK_TOKEN=" "%ENV_FILE%"') do set "TOKEN=%%a"
) else (
    echo.
    echo %CYAN%For two laptops (Home ^+ School) to share the same library, they MUST use the SAME token.%RESET%
    echo %CYAN%If this is your SECOND laptop, paste the token from the FIRST laptop.%RESET%
    echo %CYAN%  ^> On the first laptop, the token was printed at the end of install, and is in:%RESET%
    echo %CYAN%    %BOLD%%INSTALL_DIR%%\.env%RESET% %CYAN%(SPOTILARK_TOKEN=...)%RESET%
    echo %CYAN%If this is your FIRST laptop, press Enter to generate a new secure token.%RESET%
    echo.
    set /p "USER_TOKEN=Paste existing token (or press Enter to generate): "
    echo.

    if not "%USER_TOKEN%"=="" (
        :: Validate: 64 hex chars
        echo "%USER_TOKEN%" | findstr /R "^[0-9a-fA-F][0-9a-fA-F]*$" >nul && (
            set "TOKEN_LEN=0"
            for /f %%i in ('powershell -NoProfile -Command "& { ('%USER_TOKEN%').Length }"') do set "TOKEN_LEN=%%i"
            if %TOKEN_LEN% equ 64 (
                set "TOKEN=%USER_TOKEN%"
                call :printOk "Using provided token"
            ) else (
                call :printWarn "Token must be 64 hex chars — generating a new one instead"
                powershell -Command "$bytes = 1..32 | ForEach-Object { Get-Random -Maximum 256 }; $token = ($bytes | ForEach-Object { '{0:x2}' -f $_ }) -join ''; Write-Output $token" > "%TEMP%\spotilark_token.txt"
                set /p "TOKEN=" < "%TEMP%\spotilark_token.txt"
                del "%TEMP%\spotilark_token.txt"
                call :printOk "Generated new token"
            )
        ) || (
            call :printWarn "Token must be hex only — generating a new one instead"
            powershell -Command "$bytes = 1..32 | ForEach-Object { Get-Random -Maximum 256 }; $token = ($bytes | ForEach-Object { '{0:x2}' -f $_ }) -join ''; Write-Output $token" > "%TEMP%\spotilark_token.txt"
            set /p "TOKEN=" < "%TEMP%\spotilark_token.txt"
            del "%TEMP%\spotilark_token.txt"
            call :printOk "Generated new token"
        )
    ) else (
        call :printStep "Generating secure API token (64 hex chars)..."
        powershell -Command "$bytes = 1..32 | ForEach-Object { Get-Random -Maximum 256 }; $token = ($bytes | ForEach-Object { '{0:x2}' -f $_ }) -join ''; Write-Output $token" > "%TEMP%\spotilark_token.txt"
        set /p "TOKEN=" < "%TEMP%\spotilark_token.txt"
        del "%TEMP%\spotilark_token.txt"
        call :printOk "Generated new token"
    )

    call :printStep "Creating .env file..."
    (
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
        echo # Host paths mounted into container (create them if they don't exist)
        echo SPOTILARK_MUSIC_DIR=%MUSIC_DIR%
        echo SPOTILARK_DATA_DIR=%DATA_DIR%
    ) > "%ENV_FILE%"
    call :printOk ".env created at %ENV_FILE%"
)

:: ---- 7/8: Create music/data directories -----------------------------------
call :printHeader "7/8  Preparing data directories"

call :printStep "Creating music directory: %MUSIC_DIR%"
if not exist "%MUSIC_DIR%" mkdir "%MUSIC_DIR%" 2>nul
call :printOk "Music directory ready"

call :printStep "Creating data directory: %DATA_DIR%"
if not exist "%DATA_DIR%" mkdir "%DATA_DIR%" 2>nul
if not exist "%DATA_DIR%\art" mkdir "%DATA_DIR%\art" 2>nul
call :printOk "Data directory ready"

call :printStep "Creating desktop shortcut to server folder..."
powershell -Command "$s=(New-Object -ComObject WScript.Shell).CreateShortcut('%USERPROFILE%\Desktop\Spotilark Server.lnk'); $s.TargetPath='%INSTALL_DIR%'; $s.Save()" 2>nul
call :printOk "Desktop shortcut created"

:: ---- 8/8: Build & Start Container -----------------------------------------
call :printHeader "8/8  Building and starting server container"

cd /d "%INSTALL_DIR%"
call :printStep "Building Docker image (first run takes 1-2 min)..."
docker compose build 2>&1 | findstr /v "^$"
if errorlevel 1 (call :printErr "Docker build failed" & goto onError)
call :printOk "Image built"

call :printStep "Starting container (detached)..."
docker compose up -d 2>&1 | findstr /v "^$"
if errorlevel 1 (call :printErr "Container start failed" & goto onError)
call :printOk "Container running"

call :printStep "Waiting for health check..."
set "WAITED=0"
:healthWait
docker compose exec -T spotilark-server curl -sf http://localhost:8788/health >nul 2>&1 && goto :healthOk
if %WAITED% geq 60 (call :printErr "Health check timeout" & goto onError)
ping -n 3 127.0.0.1 >nul
set /a "WAITED+=3"
call :progressBar "Health check" !WAITED! 60
goto :healthWait
:healthOk
call :printOk "Server is healthy at http://localhost:8788"

:: ---- TAILSCALE SERVE -------------------------------------------------------
call :printHeader "Exposing via Tailscale"

call :printStep "Starting Tailscale serve on port 8788..."
tailscale serve --bg 8788 2>&1 | findstr /v "^$"
if errorlevel 1 (
    call :printWarn "tailscale serve failed — is Tailscale logged in? Run 'tailscale up' manually."
) else (
    call :printOk "Tailscale serve started"
    for /f "tokens=2 delims= " %%u in ('tailscale status --json 2^>nul ^| powershell -Command "$i=$input|ConvertFrom-Json; $i.Self.DNSName"') do set "TS_DNS=%%u"
    if defined TS_DNS (
        call :printOk "Your server URL: https://%TS_DNS%"
    )
)

:: ---- SUMMARY ---------------------------------------------------------------
call :printHeader "INSTALL COMPLETE"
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
echo %YELLOW%Tip:%RESET% Run this installer again anytime to update (pulls latest, rebuilds).
echo.
echo %CYAN%For the SECOND laptop:%RESET% Run this same installer, and when prompted,
echo %CYAN%paste the token above%RESET% so both laptops use the same ID space.
echo.

pause
exit /b 0