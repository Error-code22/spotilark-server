#!/usr/bin/env bash
# =============================================================================
# Spotilark Server — One-Click Linux Installer (Ubuntu/Debian)
# Run: curl -fsSL https://raw.githubusercontent.com/Error-code22/spotilark-server/main/install-server.sh | sudo bash
# Or download and: sudo ./install-server.sh
# =============================================================================

set -euo pipefail

# ---- CONFIG ----------------------------------------------------------------
REPO_URL="https://github.com/Error-code22/spotilark-server.git"
INSTALL_DIR="/opt/spotilark-server"
MUSIC_DIR="/srv/music"
DATA_DIR="/srv/spotilark"
SERVICE_NAME="spotilark-server"
PYTHON_VERSION="3.12"

# ---- COLORS ----------------------------------------------------------------
GREEN='\033[1;32m'
YELLOW='\033[1;33m'
RED='\033[1;31m'
CYAN='\033[1;36m'
BOLD='\033[1m'
RESET='\033[0m'

# ---- HELPERS ---------------------------------------------------------------
print_header() {
    echo -e "\n${BOLD}${CYAN}============================================================${RESET}"
    echo -e "${BOLD}${CYAN}  $1${RESET}"
    echo -e "${BOLD}${CYAN}============================================================${RESET}\n"
}

print_step() { echo -e "${BOLD}${YELLOW}[STEP]${RESET} $1"; }
print_ok()   { echo -e "${GREEN}  [OK]${RESET} $1"; }
print_warn() { echo -e "${YELLOW}  [!]${RESET} $1"; }
print_err()  { echo -e "${RED}  [ERR]${RESET} $1"; }

progress_bar() {
    local label="$1" cur="$2" total="$3" width="${4:-40}"
    local pct=$((cur * 100 / total))
    local filled=$((cur * width / total))
    local empty=$((width - filled))
    local bar=""
    printf -v bar '%*s' "$filled" | tr ' ' '█'
    printf -v bar '%s%*s' "$bar" "$empty" | tr ' ' '░'
    printf "\r${CYAN}  %-18s ${BOLD}[%s] %3d%%${RESET} %d/%d" "$label" "$bar" "$pct" "$cur" "$total"
    if [[ $cur -eq $total ]]; then echo; fi
}

download_with_progress() {
    local url="$1" out="$2" label="$3"
    print_step "Downloading $label..."
    if command -v wget &>/dev/null; then
        wget -q --show-progress -O "$out" "$url" 2>&1 | tail -1
    else
        curl -fL --progress-bar -o "$out" "$url"
    fi
}

# ---- ROOT CHECK ------------------------------------------------------------
if [[ $EUID -ne 0 ]]; then
    echo -e "${YELLOW}Re-running with sudo...${RESET}"
    exec sudo -E "$0" "$@"
fi

# ---- DETECT OS -------------------------------------------------------------
if [[ -f /etc/os-release ]]; then
    . /etc/os-release
    OS_ID="$ID"
    OS_VERSION="$VERSION_ID"
else
    print_err "Cannot detect OS. /etc/os-release missing."
    exit 1
fi

# ============================================================================
# MAIN
# ============================================================================
clear
cat <<'EOF'
███████╗████████╗██╗  ██╗████████╗███████╗ ██████╗ █████╗ ███╗   ██╗
██╔════╝╚══██╔══╝██║  ██║╚══██╔══╝██╔════╝██╔════╝██╔══██╗████╗  ██║
███████╗   ██║   ███████║   ██║   █████╗  ██║     ███████║██╔██╗ ██║
╚════██║   ██║   ██╔══██║   ██║   ██╔══╝  ██║     ██╔══██║██║╚██╗██║
███████║   ██║   ██║  ██║   ██║   ███████╗╚██████╗██║  ██║██║ ╚████║
╚══════╝   ╚═╝   ╚═╝  ╚═╝   ╚═╝   ╚══════╝ ╚═════╝╚═╝  ╚═╝╚═╝  ╚═══╝

Spotilark Server — One-Click Installer for Linux (Ubuntu/Debian)
EOF

# ---- 1/8: Prerequisites ----------------------------------------------------
print_header "1/8  Checking prerequisites"

NEED_DOCKER=0
NEED_DOCKER_COMPOSE=0
NEED_GIT=0
NEED_TAILSCALE=0

for cmd in docker git tailscale; do
    if command -v "$cmd" &>/dev/null; then
        print_ok "$cmd found"
    else
        print_warn "$cmd not found"
        case $cmd in
            docker) NEED_DOCKER=1 ;;
            git) NEED_GIT=1 ;;
            tailscale) NEED_TAILSCALE=1 ;;
        esac
    fi
done

if docker compose version &>/dev/null; then
    print_ok "docker compose found"
else
    print_warn "docker compose plugin not found"
    NEED_DOCKER_COMPOSE=1
fi

# ---- 2/8: Install Docker ---------------------------------------------------
if [[ $NEED_DOCKER -eq 1 ]]; then
    print_header "2/8  Installing Docker"
    print_step "Adding Docker official repository..."
    apt-get update -qq
    apt-get install -y -qq ca-certificates curl gnupg lsb-release
    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/$OS_ID/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
    chmod a+r /etc/apt/keyrings/docker.gpg
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/$OS_ID $(lsb_release -cs) stable" > /etc/apt/sources.list.d/docker.list
    apt-get update -qq
    print_step "Installing Docker Engine..."
    apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    print_ok "Docker installed"
else
    print_header "2/8  Docker already installed"
fi

# Ensure docker group exists and add the real user (not root)
REAL_USER="${SUDO_USER:-$USER}"
if id -nG "$REAL_USER" | grep -qw docker; then
    print_ok "User $REAL_USER already in docker group"
else
    print_step "Adding $REAL_USER to docker group..."
    usermod -aG docker "$REAL_USER"
    print_warn "Log out and back in (or reboot) for group change to take effect"
fi

# ---- 3/8: Install Tailscale ------------------------------------------------
if [[ $NEED_TAILSCALE -eq 1 ]]; then
    print_header "3/8  Installing Tailscale"
    curl -fsSL https://tailscale.com/install.sh | sh
    print_ok "Tailscale installed"
else
    print_header "3/8  Tailscale already installed"
fi

# ---- 4/8: Install Git ------------------------------------------------------
if [[ $NEED_GIT -eq 1 ]]; then
    print_header "4/8  Installing Git"
    apt-get update -qq && apt-get install -y -qq git
    print_ok "Git installed"
else
    print_header "4/8  Git already installed"
fi

# ---- 5/8: Clone / Update Repository ----------------------------------------
print_header "5/8  Setting up Spotilark Server repository"

if [[ -d "$INSTALL_DIR/.git" ]]; then
    print_step "Repository exists — pulling latest..."
    cd "$INSTALL_DIR"
    git pull --ff-only
    print_ok "Updated"
else
    print_step "Cloning repository..."
    git clone "$REPO_URL" "$INSTALL_DIR"
    print_ok "Cloned to $INSTALL_DIR"
fi

# ---- 6/8: Create .env with token (prompt or generate) ----------------------
print_header "6/8  Configuring API token"

ENV_FILE="$INSTALL_DIR/.env"
if [[ -f "$ENV_FILE" ]]; then
    print_warn ".env already exists — keeping existing token"
    # shellcheck source=/dev/null
    source "$ENV_FILE"
    TOKEN="${SPOTILARK_TOKEN:-}"
else
    echo
    echo -e "${CYAN}For two laptops (Home + School) to share the same library, they MUST use the SAME token.${RESET}"
    echo -e "${CYAN}If this is your SECOND laptop, paste the token from the FIRST laptop.${RESET}"
    echo -e "${CYAN}  → On the first laptop, the token was printed at the end of install, and is in:${RESET}"
    echo -e "${CYAN}    ${BOLD}/opt/spotilark-server/.env${RESET} ${CYAN}(SPOTILARK_TOKEN=...)${RESET}"
    echo -e "${CYAN}If this is your FIRST laptop, press Enter to generate a new secure token.${RESET}"
    echo
    read -rp "Paste existing token (or press Enter to generate): " USER_TOKEN
    echo

    if [[ -n "$USER_TOKEN" ]]; then
        # Validate: 64 hex chars
        if [[ "$USER_TOKEN" =~ ^[0-9a-fA-F]{64}$ ]]; then
            TOKEN="$USER_TOKEN"
            print_ok "Using provided token"
        else
            print_warn "Token doesn't look like 64 hex chars — generating a new one instead"
            TOKEN=$(openssl rand -hex 32)
        fi
    else
        print_step "Generating secure API token (64 hex chars)..."
        TOKEN=$(openssl rand -hex 32)
        print_ok "Generated new token"
    fi

    print_step "Creating .env file..."
    cat > "$ENV_FILE" <<EOF
# Spotilark Server — Auto-generated by installer
# Do not commit this file; it contains your secret token

SPOTILARK_TOKEN=$TOKEN

# Optional overrides (defaults shown)
SPOTILARK_NAME=$(hostname)
SPOTILARK_PORT=8788
SPOTILARK_SCAN_INTERVAL_SECONDS=300

# Host paths mounted into container (create them if they don't exist)
SPOTILARK_MUSIC_DIR=$MUSIC_DIR
SPOTILARK_DATA_DIR=$DATA_DIR
EOF
    print_ok ".env created at $ENV_FILE"
fi

# ---- 7/8: Create music/data directories ------------------------------------
print_header "7/8  Preparing data directories"

print_step "Creating music directory: $MUSIC_DIR"
mkdir -p "$MUSIC_DIR"
chown -R "$REAL_USER:$REAL_USER" "$MUSIC_DIR"
print_ok "Music directory ready"

print_step "Creating data directory: $DATA_DIR"
mkdir -p "$DATA_DIR/art"
chown -R "$REAL_USER:$REAL_USER" "$DATA_DIR"
print_ok "Data directory ready"

# ---- 8/8: Build & Start Container ------------------------------------------
print_header "8/8  Building and starting server container"

cd "$INSTALL_DIR"
print_step "Building Docker image (first run takes 1-2 min)..."
docker compose build
print_ok "Image built"

print_step "Starting container (detached)..."
docker compose up -d
print_ok "Container running"

print_step "Waiting for health check..."
for i in {1..20}; do
    if docker compose exec -T spotilark-server curl -sf http://localhost:8788/health &>/dev/null; then
        print_ok "Server is healthy at http://localhost:8788"
        break
    fi
    progress_bar "Health check" "$i" 20
    sleep 3
done

# ---- SYSTEMD SERVICE (auto-start on boot) ----------------------------------
print_header "Creating systemd service for auto-start"

SERVICE_FILE="/etc/systemd/system/$SERVICE_NAME.service"
cat > "$SERVICE_FILE" <<EOF
[Unit]
Description=Spotilark Music Server
Requires=docker.service
After=docker.service network-online.target
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=$INSTALL_DIR
ExecStart=/usr/bin/docker compose up -d
ExecStop=/usr/bin/docker compose down
TimeoutStartSec=120
User=$REAL_USER
Group=docker

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable "$SERVICE_NAME" &>/dev/null
print_ok "Systemd service created and enabled ($SERVICE_NAME)"

# ---- TAILSCALE SERVE -------------------------------------------------------
print_header "Exposing via Tailscale"

print_step "Starting Tailscale serve on port 8788..."
if sudo -u "$REAL_USER" tailscale serve --bg 8788 2>&1 | grep -q "serving"; then
    print_ok "Tailscale serve started"
else
    print_warn "tailscale serve may have failed — is Tailscale logged in? Run 'sudo tailscale up' manually."
fi

# Get Tailscale DNS name
TS_DNS=$(sudo -u "$REAL_USER" tailscale status --json 2>/dev/null | python3 -c "import sys, json; d=json.load(sys.stdin); print(d.get('Self',{}).get('DNSName',''))" 2>/dev/null || true)

# ---- SUMMARY ---------------------------------------------------------------
print_header "INSTALL COMPLETE"
echo -e "${BOLD}Spotilark Server is running!${RESET}"
echo
echo -e "${CYAN}Server directory:${RESET} $INSTALL_DIR"
echo -e "${CYAN}Music folder:${RESET}     $MUSIC_DIR  (put your music here)"
echo -e "${CYAN}Data folder:${RESET}      $DATA_DIR"
echo -e "${CYAN}Config file:${RESET}      $ENV_FILE"
echo -e "${CYAN}Systemd service:${RESET}  $SERVICE_NAME (auto-starts on boot)"
echo
echo -e "${BOLD}${YELLOW}═══════════════════════════════════════════════════════════════${RESET}"
echo -e "${BOLD}YOUR TOKEN (save this for the second laptop / phone app):${RESET}"
echo -e "${BOLD}${GREEN}$TOKEN${RESET}"
echo -e "${BOLD}${YELLOW}═══════════════════════════════════════════════════════════════${RESET}"
echo
echo -e "${BOLD}Next steps:${RESET}"
echo "  1. Copy your music into $MUSIC_DIR (Artist/Album/Track layout)"
echo "  2. On your phone/other PC: install Tailscale, log in with same account"
echo "  3. In Spotilark app: Settings > Music server > Add server"
echo "     - Name: $(hostname)"
echo "     - URL:  https://${TS_DNS:-<your-tailscale-dns>}"
echo "     - Token: ${GREEN}$TOKEN${RESET}  (copy from above)"
echo "  4. Tap \"Test connection\" then \"Open library\""
echo
echo -e "${YELLOW}Tip:${RESET} Re-run this script anytime to update (pulls latest, rebuilds)."
echo -e "${YELLOW}Note:${RESET} If you just added yourself to the docker group, log out and back in first."
echo
echo -e "${CYAN}For the SECOND laptop:${RESET} Run this same installer, and when prompted,"
echo -e "  ${CYAN}paste the token above${RESET} so both laptops use the same ID space."
echo