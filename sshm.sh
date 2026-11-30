#!/bin/bash

# SSH Connection Manager - Cross-Platform Version
# Supports macOS, Linux, and Windows (WSL/Git Bash)

VERSION="1.0.0"

CONFIG_FILE="$HOME/.ssh/ssh_connections.conf"
KEYCHAIN_SERVICE="ssh-connection-manager"
ENCRYPTED_PASS_FILE="$HOME/.ssh/ssh_passwords.enc"
SSHM_SCRIPT_PATH="${BASH_SOURCE[0]}"
UPDATE_URL="https://raw.githubusercontent.com/Niyiojeyinka/ssh-connection-manager/main/sshm.sh"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Detect operating system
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

# Check and install sshpass based on OS
check_sshpass() {
    if command -v sshpass &> /dev/null; then
        return 0
    fi
    
    echo -e "${YELLOW}sshpass is not installed.${NC}"
    
    case "$OS_TYPE" in
        macos)
            echo -e "${YELLOW}Installing via Homebrew...${NC}"
            if ! command -v brew &> /dev/null; then
                echo -e "${RED}Homebrew is not installed. Please install it first:${NC}"
                echo "https://brew.sh"
                return 1
            fi
            brew install hudochenkov/sshpass/sshpass
            ;;
        linux|wsl)
            echo -e "${YELLOW}Please install sshpass:${NC}"
            echo "  sudo apt-get install sshpass    # Debian/Ubuntu"
            echo "  sudo yum install sshpass        # CentOS/RHEL"
            echo "  sudo dnf install sshpass        # Fedora"
            return 1
            ;;
        windows)
            echo -e "${RED}Please install sshpass manually or use WSL${NC}"
            return 1
            ;;
    esac
}

# Initialize encryption key (for non-macOS systems)
init_encryption_key() {
    local key_file="$HOME/.ssh/.sshm_key"
    
    if [ ! -f "$key_file" ]; then
        # Generate a random encryption key
        if command -v openssl &> /dev/null; then
            openssl rand -base64 32 > "$key_file"
            chmod 600 "$key_file"
        else
            # Fallback to /dev/urandom
            head -c 32 /dev/urandom | base64 > "$key_file"
            chmod 600 "$key_file"
        fi
    fi
    
    echo "$key_file"
}

# Encrypt password (for non-macOS systems)
encrypt_password() {
    local password="$1"
    local key_file=$(init_encryption_key)
    
    if command -v openssl &> /dev/null; then
        echo -n "$password" | openssl enc -aes-256-cbc -salt -pbkdf2 -pass file:"$key_file" -base64
    else
        # Fallback to base64 (less secure but works everywhere)
        echo -n "$password" | base64
    fi
}

# Decrypt password (for non-macOS systems)
decrypt_password() {
    local encrypted="$1"
    local key_file=$(init_encryption_key)
    
    if command -v openssl &> /dev/null; then
        echo -n "$encrypted" | openssl enc -aes-256-cbc -d -salt -pbkdf2 -pass file:"$key_file" -base64 2>/dev/null
    else
        # Fallback from base64
        echo -n "$encrypted" | base64 -d 2>/dev/null
    fi
}

# Store password - cross-platform
store_password() {
    local name="$1"
    local password="$2"
    
    case "$OS_TYPE" in
        macos)
            # Use macOS Keychain
            security delete-generic-password -s "$KEYCHAIN_SERVICE" -a "$name" 2>/dev/null
            security add-generic-password -s "$KEYCHAIN_SERVICE" -a "$name" -w "$password" -U
            ;;
        linux)
            # Try GNOME Keyring first, fallback to encrypted file
            if command -v secret-tool &> /dev/null; then
                echo -n "$password" | secret-tool store --label="SSH: $name" service "$KEYCHAIN_SERVICE" account "$name"
            else
                # Use encrypted file
                local encrypted=$(encrypt_password "$password")
                # Remove old entry
                if [ -f "$ENCRYPTED_PASS_FILE" ]; then
                    grep -v "^$name|" "$ENCRYPTED_PASS_FILE" > "${ENCRYPTED_PASS_FILE}.tmp" 2>/dev/null
                    mv "${ENCRYPTED_PASS_FILE}.tmp" "$ENCRYPTED_PASS_FILE"
                fi
                # Add new entry
                echo "$name|$encrypted" >> "$ENCRYPTED_PASS_FILE"
                chmod 600 "$ENCRYPTED_PASS_FILE"
            fi
            ;;
        wsl|windows)
            # Use encrypted file for WSL/Windows
            local encrypted=$(encrypt_password "$password")
            if [ -f "$ENCRYPTED_PASS_FILE" ]; then
                grep -v "^$name|" "$ENCRYPTED_PASS_FILE" > "${ENCRYPTED_PASS_FILE}.tmp" 2>/dev/null
                mv "${ENCRYPTED_PASS_FILE}.tmp" "$ENCRYPTED_PASS_FILE"
            fi
            echo "$name|$encrypted" >> "$ENCRYPTED_PASS_FILE"
            chmod 600 "$ENCRYPTED_PASS_FILE"
            ;;
    esac
}

# Retrieve password - cross-platform
get_password() {
    local name="$1"
    
    case "$OS_TYPE" in
        macos)
            security find-generic-password -s "$KEYCHAIN_SERVICE" -a "$name" -w 2>/dev/null
            ;;
        linux)
            # Try GNOME Keyring first, fallback to encrypted file
            if command -v secret-tool &> /dev/null; then
                secret-tool lookup service "$KEYCHAIN_SERVICE" account "$name" 2>/dev/null
            else
                if [ -f "$ENCRYPTED_PASS_FILE" ]; then
                    local encrypted=$(grep "^$name|" "$ENCRYPTED_PASS_FILE" | cut -d'|' -f2)
                    if [ -n "$encrypted" ]; then
                        decrypt_password "$encrypted"
                    fi
                fi
            fi
            ;;
        wsl|windows)
            if [ -f "$ENCRYPTED_PASS_FILE" ]; then
                local encrypted=$(grep "^$name|" "$ENCRYPTED_PASS_FILE" | cut -d'|' -f2)
                if [ -n "$encrypted" ]; then
                    decrypt_password "$encrypted"
                fi
            fi
            ;;
    esac
}

# Delete password - cross-platform
delete_password() {
    local name="$1"
    
    case "$OS_TYPE" in
        macos)
            security delete-generic-password -s "$KEYCHAIN_SERVICE" -a "$name" 2>/dev/null
            ;;
        linux)
            if command -v secret-tool &> /dev/null; then
                secret-tool clear service "$KEYCHAIN_SERVICE" account "$name" 2>/dev/null
            else
                if [ -f "$ENCRYPTED_PASS_FILE" ]; then
                    grep -v "^$name|" "$ENCRYPTED_PASS_FILE" > "${ENCRYPTED_PASS_FILE}.tmp" 2>/dev/null
                    mv "${ENCRYPTED_PASS_FILE}.tmp" "$ENCRYPTED_PASS_FILE"
                fi
            fi
            ;;
        wsl|windows)
            if [ -f "$ENCRYPTED_PASS_FILE" ]; then
                grep -v "^$name|" "$ENCRYPTED_PASS_FILE" > "${ENCRYPTED_PASS_FILE}.tmp" 2>/dev/null
                mv "${ENCRYPTED_PASS_FILE}.tmp" "$ENCRYPTED_PASS_FILE"
            fi
            ;;
    esac
}

# Initialize config file if it doesn't exist
init_config() {
    if [ ! -f "$CONFIG_FILE" ]; then
        mkdir -p "$(dirname "$CONFIG_FILE")"
        cat > "$CONFIG_FILE" << 'EOF'
# SSH Connection Manager Configuration
# Format: NAME|USER|HOST|PORT|AUTH_TYPE|KEY_FILE|DESCRIPTION
# AUTH_TYPE: key or password
# Example: production|root|192.168.1.100|22|password||Production Server
# Example: staging|ubuntu|192.168.1.101|22|key|~/.ssh/id_rsa|Staging Server

EOF
        chmod 600 "$CONFIG_FILE" || return 1
        echo -e "${GREEN}Created config file at: $CONFIG_FILE${NC}"
    fi
}

# List all connections
list_connections() {
    echo -e "\n${BLUE}=== Available SSH Connections ===${NC}"
    echo -e "${BLUE}Platform: $OS_TYPE${NC}\n"
    
    if [ ! -s "$CONFIG_FILE" ] || ! grep -q "^[^#]" "$CONFIG_FILE"; then
        echo -e "${YELLOW}No connections configured yet.${NC}"
        echo -e "Use: $0 add\n"
        return
    fi
    
    local i=1
    while IFS='|' read -r name user host port auth_type key desc; do
        # Skip comments and empty lines
        [[ "$name" =~ ^#.*$ || -z "$name" ]] && continue
        
        printf "${GREEN}%2d)${NC} ${YELLOW}%-15s${NC} " "$i" "$name"
        printf "${BLUE}%s@%s${NC}:${port:-22}" "$user" "$host"
        
        # Show auth type
        if [ "$auth_type" = "password" ]; then
            printf " ${RED}[pwd]${NC}"
        else
            printf " ${GREEN}[key]${NC}"
        fi
        
        [ -n "$desc" ] && printf " - %s" "$desc"
        printf "\n"
        ((i++))
    done < "$CONFIG_FILE"
    echo
}

# Add new connection
add_connection() {
    echo -e "\n${BLUE}=== Add New SSH Connection ===${NC}\n"
    
    local name user host port auth_choice key password password2 desc confirm
    read -r -p "Connection name: " name
    read -p "Username: " user
    read -p "Hostname/IP: " host
    read -p "Port [22]: " port
    port=${port:-22}
    
    if [ -z "$name" ] || [ -z "$user" ] || [ -z "$host" ]; then
        echo -e "${RED}Error: Name, username, and host are required!${NC}"
        return 1
    fi
    if [[ "$name$user$host" == *"|"* ]] || [[ "$name" == \#* ]]; then
        echo -e "${RED}Error: Invalid connection fields.${NC}"
        return 1
    fi
    if awk -F '|' -v name="$name" '$1 == name { found=1 } END { exit !found }' "$CONFIG_FILE"; then
        echo -e "${RED}Error: Connection '$name' already exists!${NC}"
        return 1
    fi

    echo -e "\nAuthentication method:"
    echo "1) SSH Key"
    echo "2) Password"
    read -p "Select (1 or 2): " auth_choice
    
    local auth_type=""
    local key=""

    if [ "$auth_choice" != "1" ] && [ "$auth_choice" != "2" ]; then
        echo -e "${RED}Select 1 (SSH Key) or 2 (Password).${NC}"
        return 1
    fi
    
    if [ "$auth_choice" = "1" ]; then
        auth_type="key"
        read -r -p "SSH private key file path: " key
        if [ -z "$key" ] || [[ "$key" == *"|"* ]]; then
            echo -e "${RED}A valid key file path is required.${NC}"
            return 1
        fi
        
        # Expand tilde in key path
        key="${key/#\~/$HOME}"
        if [ ! -f "$key" ]; then
            echo -e "${YELLOW}Warning: Key file not found at $key${NC}"
            read -p "Continue anyway? (y/n): " confirm
            [[ ! "$confirm" =~ ^[Yy]$ ]] && return 1
        fi
    else
        auth_type="password"
        check_sshpass || return 1
        
        # Read password securely
        read -s -p "Password: " password
        echo
        read -s -p "Confirm password: " password2
        echo
        
        if [ "$password" != "$password2" ]; then
            echo -e "${RED}Passwords don't match!${NC}"
            return 1
        fi
        
        # Store password
        store_password "$name" "$password" || return 1
        
        case "$OS_TYPE" in
            macos)
                echo -e "${GREEN}Password stored securely in Keychain${NC}"
                ;;
            linux)
                if command -v secret-tool &> /dev/null; then
                    echo -e "${GREEN}Password stored in GNOME Keyring${NC}"
                else
                    echo -e "${GREEN}Password encrypted and stored${NC}"
                fi
                ;;
            *)
                echo -e "${GREEN}Password encrypted and stored${NC}"
                ;;
        esac
    fi
    
    read -p "Description: " desc
    
    echo "$name|$user|$host|$port|$auth_type|$key|$desc" >> "$CONFIG_FILE"
    echo -e "${GREEN}Connection '$name' added successfully!${NC}"
}

# Edit config file
edit_config() {
    local editor="${EDITOR:-nano}"
    
    # Try to find a suitable editor
    if [ -z "$EDITOR" ]; then
        for ed in nano vim vi; do
            if command -v $ed &> /dev/null; then
                editor=$ed
                break
            fi
        done
    fi
    
    $editor "$CONFIG_FILE"
}

# Update password for a connection
update_password() {
    list_connections
    read -p "Enter connection name to update password: " name
    
    if ! grep -q "^$name|" "$CONFIG_FILE"; then
        echo -e "${RED}Connection '$name' not found.${NC}"
        return 1
    fi
    
    # Check if it's a password-based connection
    local auth_type=$(grep "^$name|" "$CONFIG_FILE" | cut -d'|' -f5)
    if [ "$auth_type" != "password" ]; then
        echo -e "${RED}Connection '$name' uses key authentication, not password.${NC}"
        return 1
    fi
    
    check_sshpass || return 1
    
    read -s -p "New password: " password
    echo
    read -s -p "Confirm password: " password2
    echo
    
    if [ "$password" != "$password2" ]; then
        echo -e "${RED}Passwords don't match!${NC}"
        return 1
    fi
    
    store_password "$name" "$password"
    echo -e "${GREEN}Password updated successfully!${NC}"
}

# Delete connection
delete_connection() {
    list_connections
    read -p "Enter connection name to delete: " name
    
    if grep -q "^$name|" "$CONFIG_FILE"; then
        # Delete password if it exists
        delete_password "$name"
        
        # Delete from config (platform-specific sed)
        if [ "$OS_TYPE" = "macos" ]; then
            sed -i '' "/^$name|/d" "$CONFIG_FILE"
        else
            sed -i "/^$name|/d" "$CONFIG_FILE"
        fi
        
        echo -e "${GREEN}Connection '$name' deleted.${NC}"
    else
        echo -e "${RED}Connection '$name' not found.${NC}"
    fi
}

# Select a cleanup scope and require confirmation before deleting data.
clear_all_connections() {
    local scope="${1:---connections}" confirm status phrase
    case "$scope" in
        --connections)
            phrase="yes"
            echo "This deletes all saved connections and manager credentials."
            echo "SSH keys, config, known_hosts, and authorized_keys will be preserved."
            ;;
        --all-ssh)
            phrase="delete all ssh files"
            echo "This deletes all manager credentials and the entire directory: $HOME/.ssh"
            echo "Including ALL private/public keys, SSH config, known_hosts, and authorized_keys."
            echo "Key files outside this directory are not removed."
            ;;
        --help|-h)
            echo "Usage: sshm clear [--connections | --all-ssh]"
            echo "  --connections  Clear saved connections and credentials (default); keep SSH files"
            echo "  --all-ssh      Also delete the entire ~/.ssh directory"
            return 0
            ;;
        *)
            echo "Unknown cleanup option: $scope"
            echo "Usage: sshm clear [--connections | --all-ssh]"
            return 1
            ;;
    esac
    if [ -z "$HOME" ] || [ "$HOME" = "/" ]; then
        echo -e "${RED}Cannot clear SSH files: invalid HOME directory.${NC}"
        return 1
    fi
    echo "The manager will remain installed."
    read -r -p "Type '$phrase' to confirm: " confirm
    if [ "$confirm" != "$phrase" ]; then
        echo "Clear cancelled."
        return 0
    fi

    case "$OS_TYPE" in
        macos)
            # Match the whole service, including credentials orphaned by config edits.
            while true; do
                security delete-generic-password -s "$KEYCHAIN_SERVICE" >/dev/null 2>&1
                status=$?
                [ "$status" -eq 44 ] && break # Keychain item not found
                if [ "$status" -ne 0 ]; then
                    echo -e "${RED}Could not clear Keychain credentials; connections retained.${NC}"
                    return 1
                fi
            done
            ;;
        linux)
            if command -v secret-tool &> /dev/null; then
                if ! secret-tool clear service "$KEYCHAIN_SERVICE"; then
                    echo -e "${RED}Could not clear GNOME Keyring credentials; connections retained.${NC}"
                    return 1
                fi
            fi
            ;;
    esac

    if [ "$scope" = "--all-ssh" ]; then
        if ! rm -rf -- "$HOME/.ssh"; then
            echo -e "${RED}Could not remove all SSH files.${NC}"
            return 1
        fi
        echo -e "${GREEN}All files in ~/.ssh and stored manager credentials cleared.${NC}"
    else
        if ! rm -f -- "$CONFIG_FILE" "${CONFIG_FILE}.bak" "$ENCRYPTED_PASS_FILE" \
            "${ENCRYPTED_PASS_FILE}.tmp" "$HOME/.ssh/.sshm_key"; then
            echo -e "${RED}Could not remove all manager data.${NC}"
            return 1
        fi
        init_config || return 1
        echo -e "${GREEN}All connections and stored manager credentials cleared.${NC}"
    fi
}

# Uninstall and cleanup
uninstall() {
    echo -e "\n${RED}=== Uninstall SSH Connection Manager ===${NC}\n"
    echo "This will remove:"
    echo "  - Configuration file: $CONFIG_FILE"
    echo "  - All stored passwords"
    echo "  - Encrypted password file (if exists)"
    echo "  - Backup files"
    echo
    read -p "Are you sure you want to continue? (yes/no): " confirm
    
    if [ "$confirm" != "yes" ]; then
        echo -e "${YELLOW}Uninstall cancelled.${NC}"
        return 0
    fi
    
    # Count and delete all passwords
    local count=0
    if [ -f "$CONFIG_FILE" ]; then
        while IFS='|' read -r name user host port auth_type key desc; do
            [[ "$name" =~ ^#.*$ || -z "$name" ]] && continue
            if [ "$auth_type" = "password" ]; then
                delete_password "$name"
                ((count++))
            fi
        done < "$CONFIG_FILE"
    fi
    
    echo -e "${GREEN}Deleted $count passwords${NC}"
    
    # Remove files
    rm -f "$CONFIG_FILE" "${CONFIG_FILE}.bak"
    rm -f "$ENCRYPTED_PASS_FILE" "${ENCRYPTED_PASS_FILE}.tmp"
    rm -f "$HOME/.ssh/.sshm_key"
    
    echo -e "${GREEN}Removed configuration files${NC}"
    
    # Show script removal instructions
    echo -e "\n${YELLOW}To complete uninstall, remove the script:${NC}"
    
    case "$OS_TYPE" in
        macos|linux)
            if [ -L "/usr/local/bin/sshm" ]; then
                echo "  sudo rm /usr/local/bin/sshm"
            fi
            ;;
    esac
    
    echo "  rm ~/sshm.sh  # or wherever you saved it"
    echo -e "\n${GREEN}Cleanup complete!${NC}"
}

# Connect to a server
connect() {
    local selection="$1"
    
    if [ -z "$selection" ]; then
        list_connections
        read -p "Enter connection number or name: " selection
    fi
    
    local target_line=""
    
    # Check if selection is a number
    if [[ "$selection" =~ ^[0-9]+$ ]]; then
        local i=1
        while IFS='|' read -r name user host port auth_type key desc; do
            [[ "$name" =~ ^#.*$ || -z "$name" ]] && continue
            if [ "$i" -eq "$selection" ]; then
                target_line="$name|$user|$host|$port|$auth_type|$key|$desc"
                break
            fi
            ((i++))
        done < "$CONFIG_FILE"
    else
        # Search by name
        target_line=$(grep "^$selection|" "$CONFIG_FILE")
    fi
    
    if [ -z "$target_line" ]; then
        echo -e "${RED}Connection not found!${NC}"
        return 1
    fi
    
    IFS='|' read -r name user host port auth_type key desc <<< "$target_line"
    
    echo -e "${GREEN}Connecting to: ${YELLOW}$name${NC} (${user}@${host}:${port})${NC}"
    
    # Build SSH command based on auth type
    if [ "$auth_type" = "password" ]; then
        check_sshpass || return 1
        
        local password=$(get_password "$name")
        if [ -z "$password" ]; then
            echo -e "${RED}Password not found!${NC}"
            echo -e "${YELLOW}Run '$0 update-password' to set it.${NC}"
            return 1
        fi
        
        # Use sshpass for password authentication
        SSHPASS="$password" sshpass -e ssh -o StrictHostKeyChecking=no -p "$port" "${user}@${host}"
    else
        # Pass arguments directly so spaces and shell characters stay literal.
        local ssh_args=(-p "${port:-22}")
        if [ -n "$key" ]; then
            key="${key/#\~/$HOME}"
            if [ ! -f "$key" ] || [ ! -r "$key" ]; then
                echo -e "${RED}SSH key file not found or unreadable: $key${NC}"
                return 1
            fi
            ssh_args+=(-i "$key")
        fi
        ssh "${ssh_args[@]}" "${user}@${host}"
    fi
}

# Download beside the installed script so replacement is an atomic rename.
# A subshell scopes the cleanup trap to this operation.
update_self() (
    local target="$SSHM_SCRIPT_PATH" link directory temporary="" hops=0 latest_version
    if [[ "$target" != */* ]]; then
        target=$(command -v "$target") || return 1
    fi
    while [ -L "$target" ]; do
        hops=$((hops + 1))
        if [ "$hops" -gt 40 ]; then
            echo "Cannot resolve script symlink."
            return 1
        fi
        link=$(readlink "$target") || return 1
        case "$link" in
            /*) target="$link" ;;
            *) target="$(dirname "$target")/$link" ;;
        esac
    done
    directory=$(cd "$(dirname "$target")" && pwd -P) || return 1
    target="$directory/$(basename "$target")"
    if [ ! -f "$target" ] || [ ! -w "$target" ] || [ ! -w "$directory" ]; then
        echo "Cannot update $target: script and directory must be writable."
        return 1
    fi
    temporary=$(mktemp "$directory/.sshm-update.XXXXXX") || return 1
    trap 'rm -f -- "$temporary"' EXIT
    trap 'exit 1' HUP INT TERM
    echo "Downloading latest SSH Connection Manager from GitHub..."
    if command -v curl &> /dev/null; then
        curl --fail --silent --show-error --location --connect-timeout 15 --max-time 120 \
            "$UPDATE_URL" -o "$temporary" || return 1
    elif command -v wget &> /dev/null; then
        wget -q --timeout=30 --tries=2 "$UPDATE_URL" -O "$temporary" || return 1
    else
        echo "Update requires curl or wget."
        return 1
    fi
    if [ ! -s "$temporary" ] || ! head -n 1 "$temporary" | grep -qx '#!/bin/bash' ||
        ! grep -q '^# SSH Connection Manager' "$temporary" || ! bash -n "$temporary"; then
        echo "Downloaded file is not a valid SSH Connection Manager script; update cancelled."
        return 1
    fi
    # Read version metadata as data; never execute the downloaded script.
    latest_version=$(sed -n 's/^VERSION="\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)"$/\1/p' "$temporary")
    if ! [[ "$latest_version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
        echo "Downloaded script has missing or invalid version metadata; update cancelled."
        return 1
    fi
    echo "Installed: $VERSION; available: $latest_version"
    if [ "$latest_version" = "$VERSION" ]; then
        echo "Already up to date (v$VERSION)."
        return 0
    fi
    if ! awk -v current="$VERSION" -v latest="$latest_version" 'BEGIN {
        split(current, c, "."); split(latest, n, ".")
        for (i=1; i<=3; i++) {
            if (n[i]+0 > c[i]+0) exit 0
            if (n[i]+0 < c[i]+0) exit 1
        }
        exit 1
    }'; then
        echo "Available version is older; keeping v$VERSION."
        return 0
    fi
    chmod 755 "$temporary" || return 1
    mv -f -- "$temporary" "$target" || return 1
    echo "SSH Connection Manager updated: v$VERSION -> v$latest_version. Connections and credentials preserved."
)

# Show help
show_help() {
    echo ""
    echo -e "${BLUE}╔════════════════════════════════════════════════════════╗${NC}"
    echo -e "${BLUE}║        SSH Connection Manager - Cross-Platform        ║${NC}"
    echo -e "${BLUE}║                Platform: ${YELLOW}$OS_TYPE${BLUE}                          ║${NC}"
    echo -e "${BLUE}╚════════════════════════════════════════════════════════╝${NC}"
    echo ""
    echo "Version: $VERSION"
    echo -e "${YELLOW}USAGE${NC}"
    echo -e "  sshm ${GREEN}[command]${NC} ${BLUE}[options]${NC}"
    echo ""
    echo -e "${YELLOW}COMMANDS${NC}"
    echo -e "  ${GREEN}list${NC}, ${GREEN}ls${NC}              List all configured connections"
    echo -e "  ${GREEN}add${NC}                   Add a new connection"
    echo -e "  ${GREEN}connect${NC}, ${GREEN}c${NC} ${BLUE}[n]${NC}        Connect to server by number or name"
    echo -e "  ${GREEN}edit${NC}                  Edit configuration file"
    echo -e "  ${GREEN}version${NC}, ${GREEN}--version${NC}    Show installed version"
    echo -e "  ${GREEN}update${NC}                Update this script from GitHub"
    echo -e "  ${GREEN}update-password${NC}       Update password for a connection"
    echo -e "  ${GREEN}delete${NC}, ${GREEN}del${NC}           Delete a connection"
    echo -e "  ${GREEN}clear${NC} [--connections | --all-ssh]  Clear data with confirmation"
    echo -e "  ${GREEN}clear-all${NC}             Alias for clear"
    echo -e "  ${GREEN}uninstall${NC}             Remove all data and cleanup"
    echo -e "  ${GREEN}help${NC}, ${GREEN}-h${NC}, ${GREEN}--help${NC}      Show this help message"
    echo ""
    echo -e "${YELLOW}EXAMPLES${NC}"
    echo -e "  ${BLUE}sshm list${NC}                      List all connections"
    echo -e "  ${BLUE}sshm add${NC}                       Add new connection interactively"
    echo -e "  ${BLUE}sshm connect 1${NC}                 Connect to first server (auto-login)"
    echo -e "  ${BLUE}sshm c production${NC}              Connect by name"
    echo -e "  ${BLUE}sshm 1${NC}                         Quick connect (shorthand)"
    echo -e "  ${BLUE}sshm update-password${NC}           Update stored password"
    echo -e "  ${BLUE}sshm uninstall${NC}                 Complete removal"
    echo ""
    echo -e "${YELLOW}FILES${NC}"
    echo -e "  Config:    ${BLUE}$CONFIG_FILE${NC}"
    
    case "$OS_TYPE" in
        macos)
            echo -e "  Passwords: ${BLUE}macOS Keychain${NC}"
            ;;
        linux)
            if command -v secret-tool &> /dev/null; then
                echo -e "  Passwords: ${BLUE}GNOME Keyring${NC}"
            else
                echo -e "  Passwords: ${BLUE}$ENCRYPTED_PASS_FILE${NC}"
            fi
            ;;
        *)
            echo -e "  Passwords: ${BLUE}$ENCRYPTED_PASS_FILE${NC}"
            ;;
    esac
    
    echo ""
    echo -e "${YELLOW}SECURITY${NC}"
    case "$OS_TYPE" in
        macos)
            echo -e "  ${GREEN}✓${NC} Passwords stored in macOS Keychain (system-level encryption)"
            ;;
        linux)
            if command -v secret-tool &> /dev/null; then
                echo -e "  ${GREEN}✓${NC} Passwords stored in GNOME Keyring (system-level encryption)"
            else
                echo -e "  ${GREEN}✓${NC} Passwords encrypted with AES-256-CBC + PBKDF2"
            fi
            ;;
        wsl|windows)
            echo -e "  ${GREEN}✓${NC} Passwords encrypted with AES-256-CBC + PBKDF2"
            ;;
    esac
    
    echo ""
    echo -e "${YELLOW}REQUIREMENTS${NC}"
    echo -e "  ${GREEN}✓${NC} sshpass   - For password authentication"
    
    if command -v sshpass &> /dev/null; then
        echo -e "              ${GREEN}(installed)${NC}"
    else
        echo -e "              ${RED}(not installed)${NC}"
        case "$OS_TYPE" in
            macos)
                echo -e "              Install: ${BLUE}brew install hudochenkov/sshpass/sshpass${NC}"
                ;;
            linux|wsl)
                echo -e "              Install: ${BLUE}sudo apt-get install sshpass${NC}"
                ;;
        esac
    fi
    
    echo -e "  ${GREEN}✓${NC} openssl   - For encryption (recommended)"
    if command -v openssl &> /dev/null; then
        echo -e "              ${GREEN}(installed)${NC}"
    else
        echo -e "              ${RED}(not installed)${NC}"
    fi
    
    echo ""
    echo -e "${YELLOW}MORE INFO${NC}"
    echo -e "  Repository: ${BLUE}https://github.com/Niyiojeyinka/ssh-connection-manager${NC}"
    echo -e "  Report issues: ${BLUE}https://github.com/Niyiojeyinka/ssh-connection-manager/issues${NC}"
    echo ""
}

# Main script logic
main() {
    case "${1:-}" in
        version|--version|-V)
            echo "sshm $VERSION"
            return 0
            ;;
    esac
    # Updating the executable must not create or modify SSH configuration.
    if [ "${1:-}" = "update" ]; then
        if [ "$#" -ne 1 ]; then
            echo "Usage: sshm update"
            return 1
        fi
        update_self
        return $?
    fi
    init_config
    
    case "${1:-list}" in
        list|ls)
            list_connections
            ;;
        add)
            add_connection
            ;;
        connect|c)
            connect "$2"
            ;;
        edit)
            edit_config
            ;;
        update-password|update-pwd)
            update_password
            ;;
        delete|del)
            delete_connection
            ;;
        clear|clear-all)
            if [ "$#" -gt 2 ]; then
                echo "Usage: sshm clear [--connections | --all-ssh]"
                return 1
            fi
            clear_all_connections "$2"
            ;;
        uninstall)
            uninstall
            ;;
        help|-h|--help)
            show_help
            ;;
        *)
            # If argument looks like a number or name, try to connect
            if [[ "$1" =~ ^[0-9]+$ ]] || [ -n "$1" ]; then
                connect "$1"
            else
                show_help
            fi
            ;;
    esac
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    main "$@"
fi
