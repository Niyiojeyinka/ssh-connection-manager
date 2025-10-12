#!/bin/bash

# SSH Connection Manager Installer
# One-line install: curl -fsSL https://raw.githubusercontent.com/Niyiojeyinka/ssh-connection-manager/main/install.sh | bash

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

REPO_URL="https://raw.githubusercontent.com/Niyiojeyinka/ssh-connection-manager/refs/heads/main"
INSTALL_DIR="$HOME/.local/bin"
SCRIPT_NAME="sshm"

echo -e "${BLUE}╔════════════════════════════════════════╗${NC}"
echo -e "${BLUE}║  SSH Connection Manager Installer     ║${NC}"
echo -e "${BLUE}╚════════════════════════════════════════╝${NC}\n"

# Detect OS
detect_os() {
    case "$(uname -s)" in
        Darwin*)
            echo "macos"
            ;;
        Linux*)
            if grep -qi microsoft /proc/version 2>/dev/null; then
                echo "wsl"
            else
                echo "linux"
            fi
            ;;
        MINGW*|MSYS*|CYGWIN*)
            echo "windows"
            ;;
        *)
            echo "unknown"
            ;;
    esac
}

OS_TYPE=$(detect_os)
echo -e "${GREEN}✓${NC} Detected OS: ${YELLOW}$OS_TYPE${NC}\n"

# Create install directory
echo -e "${BLUE}[1/5]${NC} Creating installation directory..."
mkdir -p "$INSTALL_DIR"
echo -e "${GREEN}✓${NC} Directory ready: $INSTALL_DIR\n"

# Download script
echo -e "${BLUE}[2/5]${NC} Downloading SSH Connection Manager..."

if command -v curl &> /dev/null; then
    curl -fsSL "${REPO_URL}/sshm.sh" -o "${INSTALL_DIR}/${SCRIPT_NAME}"
elif command -v wget &> /dev/null; then
    wget -q "${REPO_URL}/sshm.sh" -O "${INSTALL_DIR}/${SCRIPT_NAME}"
else
    echo -e "${RED}✗${NC} Error: curl or wget required"
    exit 1
fi

chmod +x "${INSTALL_DIR}/${SCRIPT_NAME}"
echo -e "${GREEN}✓${NC} Downloaded and made executable\n"

# Check PATH
echo -e "${BLUE}[3/5]${NC} Checking PATH configuration..."
PATH_CONFIGURED=false

if [[ ":$PATH:" == *":$INSTALL_DIR:"* ]]; then
    echo -e "${GREEN}✓${NC} $INSTALL_DIR is already in PATH\n"
    PATH_CONFIGURED=true
else
    echo -e "${YELLOW}!${NC} $INSTALL_DIR is not in your PATH"
    
    # Detect shell config files that exist
    SHELL_CONFIGS=()
    
    # Check for common shell config files
    [ -f "$HOME/.zshrc" ] && SHELL_CONFIGS+=("$HOME/.zshrc")
    [ -f "$HOME/.bashrc" ] && SHELL_CONFIGS+=("$HOME/.bashrc")
    [ -f "$HOME/.bash_profile" ] && SHELL_CONFIGS+=("$HOME/.bash_profile")
    [ -f "$HOME/.profile" ] && SHELL_CONFIGS+=("$HOME/.profile")
    
    # Determine user's actual shell from /etc/passwd or $SHELL
    USER_SHELL=$(basename "$SHELL" 2>/dev/null || echo "bash")
    
    # Select the most appropriate config file
    SHELL_CONFIG=""
    if [ "$USER_SHELL" = "zsh" ] && [ -f "$HOME/.zshrc" ]; then
        SHELL_CONFIG="$HOME/.zshrc"
    elif [ "$USER_SHELL" = "bash" ]; then
        if [ -f "$HOME/.bashrc" ]; then
            SHELL_CONFIG="$HOME/.bashrc"
        elif [ -f "$HOME/.bash_profile" ]; then
            SHELL_CONFIG="$HOME/.bash_profile"
        fi
    elif [ ${#SHELL_CONFIGS[@]} -gt 0 ]; then
        SHELL_CONFIG="${SHELL_CONFIGS[0]}"
    fi
    
    echo -e "${YELLOW}Detected shell:${NC} $USER_SHELL"
    
    if [ -n "$SHELL_CONFIG" ]; then
        echo -e "${YELLOW}Config file:${NC} $SHELL_CONFIG"
        
        # Check if PATH already configured in the file
        if grep -q "\.local/bin" "$SHELL_CONFIG" 2>/dev/null; then
            echo -e "${YELLOW}!${NC} PATH entry already exists in $SHELL_CONFIG"
            echo -e "${YELLOW}!${NC} You may need to run: ${GREEN}source $SHELL_CONFIG${NC}\n"
        else
            # Try to read from terminal if available
            if [ -t 0 ]; then
                read -p "Add $INSTALL_DIR to PATH in $SHELL_CONFIG? (y/n): " add_path
            else
                # Non-interactive mode - auto-add with user notification
                echo -e "${BLUE}Auto-adding${NC} $INSTALL_DIR to PATH in $SHELL_CONFIG"
                add_path="y"
            fi
            
            if [[ "$add_path" =~ ^[Yy]$ ]]; then
                echo "" >> "$SHELL_CONFIG"
                echo "# Added by SSH Connection Manager installer" >> "$SHELL_CONFIG"
                echo "export PATH=\"\$HOME/.local/bin:\$PATH\"" >> "$SHELL_CONFIG"
                echo -e "${GREEN}✓${NC} Added to $SHELL_CONFIG"
                echo -e "${YELLOW}!${NC} Run this to apply: ${GREEN}source $SHELL_CONFIG${NC}\n"
                PATH_CONFIGURED="pending"
            fi
        fi
    else
        echo -e "${YELLOW}!${NC} Could not detect shell config file"
        echo -e "${YELLOW}!${NC} Manually add this to your shell config (~/.zshrc or ~/.bashrc):"
        echo -e "   ${GREEN}export PATH=\"\$HOME/.local/bin:\$PATH\"${NC}\n"
    fi
fi

# Check dependencies
echo -e "${BLUE}[4/5]${NC} Checking dependencies..."

check_dependency() {
    local cmd=$1
    local name=$2
    local install_hint=$3
    
    if command -v "$cmd" &> /dev/null; then
        echo -e "${GREEN}✓${NC} $name installed"
        return 0
    else
        echo -e "${YELLOW}!${NC} $name not found"
        echo -e "   ${install_hint}"
        return 1
    fi
}

MISSING_DEPS=0

# Check sshpass
case "$OS_TYPE" in
    macos)
        if ! check_dependency "sshpass" "sshpass" "brew install hudochenkov/sshpass/sshpass"; then
            ((MISSING_DEPS++))
        fi
        ;;
    linux|wsl)
        if ! check_dependency "sshpass" "sshpass" "sudo apt-get install sshpass (or yum/dnf)"; then
            ((MISSING_DEPS++))
        fi
        ;;
esac

# Check openssl (optional but recommended)
if ! check_dependency "openssl" "openssl" "Install via your package manager"; then
    echo -e "${YELLOW}   (Optional for Linux/WSL encryption)${NC}"
fi

# Check secret-tool (optional for Linux)
if [ "$OS_TYPE" = "linux" ]; then
    if ! check_dependency "secret-tool" "libsecret-tools" "sudo apt-get install libsecret-tools"; then
        echo -e "${YELLOW}   (Optional for GNOME Keyring support)${NC}"
    fi
fi

echo ""

# Installation summary
echo -e "${BLUE}[5/5]${NC} Installation summary..."
echo -e "${GREEN}✓${NC} Installation complete!\n"

if [ $MISSING_DEPS -gt 0 ]; then
    echo -e "${YELLOW}Note:${NC} Some dependencies are missing. The script will work with SSH keys,"
    echo -e "      but password authentication requires sshpass.\n"
fi

# Show quick start
echo -e "${BLUE}═══════════════════════════════════════════════${NC}"
echo -e "${GREEN}Quick Start:${NC}\n"

if [ "$PATH_CONFIGURED" = true ]; then
    echo -e "  ${GREEN}✓${NC} Ready to use!"
    echo -e "  1. Start using: ${YELLOW}sshm add${NC}"
    echo -e "  2. List connections: ${YELLOW}sshm list${NC}"
    echo -e "  3. Connect: ${YELLOW}sshm 1${NC}"
elif [ "$PATH_CONFIGURED" = "pending" ]; then
    SHELL_CONFIG_NAME=$(basename "$SHELL_CONFIG")
    echo -e "  ${YELLOW}Action required:${NC} Reload your shell configuration"
    echo -e "  ${GREEN}Run this command:${NC}"
    echo -e "    ${YELLOW}source $SHELL_CONFIG${NC}"
    echo -e ""
    echo -e "  ${GREEN}Or:${NC} Close and reopen your terminal"
    echo -e ""
    echo -e "  ${GREEN}Then use:${NC}"
    echo -e "    ${YELLOW}sshm add${NC}      # Add a connection"
    echo -e "    ${YELLOW}sshm list${NC}     # List connections"
    echo -e "    ${YELLOW}sshm 1${NC}        # Connect to server"
else
    echo -e "  ${YELLOW}Manual setup required:${NC}"
    echo -e "  1. Add to your shell config (~/.zshrc or ~/.bashrc):"
    echo -e "     ${GREEN}export PATH=\"\$HOME/.local/bin:\$PATH\"${NC}"
    echo -e ""
    echo -e "  2. Then reload: ${YELLOW}source ~/.zshrc${NC}"
    echo -e ""
    echo -e "  ${GREEN}Or use full path:${NC}"
    echo -e "    ${YELLOW}~/.local/bin/sshm add${NC}"
fi

echo -e "\n${GREEN}Get help:${NC} ${YELLOW}sshm help${NC}"
echo -e "${BLUE}═══════════════════════════════════════════════${NC}\n"

# Test installation and provide clear next steps
if [ "$PATH_CONFIGURED" = "pending" ]; then
    SHELL_CONFIG_NAME=$(basename "$SHELL_CONFIG")
    echo -e "${YELLOW}⚠ NEXT STEP:${NC} Run this command to activate sshm:"
    echo -e "   ${GREEN}source $SHELL_CONFIG${NC}"
    echo -e ""
elif [ "$PATH_CONFIGURED" != true ]; then
    echo -e "${YELLOW}⚠ MANUAL SETUP:${NC} Add this to ~/.zshrc (or ~/.bashrc):"
    echo -e "   ${GREEN}export PATH=\"\$HOME/.local/bin:\$PATH\"${NC}"
    echo -e "   ${GREEN}source ~/.zshrc${NC}"
    echo -e ""
fi

echo -e "${GREEN}Happy SSH-ing! 🚀${NC}\n"
