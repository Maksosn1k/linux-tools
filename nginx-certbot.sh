
#!/usr/bin/env bash

set -Eeuo pipefail

# ==========================================
#              NGINX MANAGER
#                  v1.0
# ==========================================

APP_NAME="NGINX MANAGER"
APP_VERSION="1.0"

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[0;33m'
CYAN='\033[0;36m'
RESET='\033[0m'

# Проверка root
if [[ "$EUID" -ne 0 ]]; then
    echo -e "${RED}Run this script as root.${RESET}"
    echo "Use: sudo bash install.sh"
    exit 1
fi

# Проверка операционной системы
if [[ ! -f /etc/os-release ]]; then
    echo "Cannot detect operating system."
    exit 1
fi

source /etc/os-release

case "${ID:-}" in
    ubuntu|debian)
        ;;
    *)
        echo "Unsupported OS: ${PRETTY_NAME:-unknown}"
        echo "Supported: Ubuntu and Debian."
        exit 1
        ;;
esac

# Проверка необходимых команд
for cmd in apt-get systemctl; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Missing required command: $cmd"
        exit 1
    fi
done

pause() {
    echo
    read -rp "Press Enter to continue..."
}

header() {
    clear
    echo -e "${CYAN}"
    echo "========================================"
    echo "             $APP_NAME"
    echo "              v$APP_VERSION"
    echo "========================================"
    echo -e "${RESET}"
}

update_system() {
    echo -e "${YELLOW}[SYSTEM] Updating packages...${RESET}"

    apt-get update
    apt-get upgrade -y

    echo -e "${GREEN}[OK] System updated.${RESET}"
}

install_nginx() {
    echo "Installing Nginx..."

    apt-get update
    apt-get install -y nginx

    systemctl enable --now nginx

    if nginx -t; then
        echo -e "${GREEN}[OK] Nginx installed.${RESET}"
    else
        echo -e "${RED}[ERROR] Nginx configuration is invalid.${RESET}"
        return 1
    fi
}

install_certbot() {
    echo "Installing Certbot..."

    apt-get install -y certbot python3-certbot-nginx

    echo -e "${GREEN}[OK] Certbot installed.${RESET}"
}

create_website() {
    echo
    read -rp "Enter domain: " domain

    if [[ ! "$domain" =~ ^([a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?\.)+[a-zA-Z]{2,63}$ ]]; then
        echo -e "${RED}Invalid domain.${RESET}"
        return 1
    fi

    local webroot="/var/www/$domain"
    local config="/etc/nginx/sites-available/$domain"

    if [[ -e "$config" || -e "$webroot" ]]; then
        echo -e "${RED}Website already exists.${RESET}"
        return 1
    fi

    mkdir -p "$webroot"

    cat > "$webroot/index.html" <<EOF
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>$domain</title>
</head>
<body>
    <h1>Welcome to $domain</h1>
    <p>Nginx Manager successfully created this website.</p>
</body>
</html>
EOF

    cat > "$config" <<EOF
server {
    listen 80;
    listen [::]:80;

    server_name $domain;

    root $webroot;
    index index.html;

    location / {
        try_files \$uri \$uri/ =404;
    }
}
EOF

    ln -s "$config" "/etc/nginx/sites-enabled/$domain"

    if nginx -t; then
        systemctl reload nginx
        echo -e "${GREEN}[OK] Website created: $domain${RESET}"
        echo "Directory: $webroot"
    else
        rm -f "/etc/nginx/sites-enabled/$domain"
        rm -f "$config"
        rm -rf "$webroot"

        echo -e "${RED}[ERROR] Configuration failed. Changes rolled back.${RESET}"
        return 1
    fi
}

list_websites() {
    echo
    echo "Installed websites:"
    echo "----------------------------------------"

    if [[ -d /etc/nginx/sites-available ]]; then
        for file in /etc/nginx/sites-available/*; do
            [[ -f "$file" ]] || continue
            echo "- $(basename "$file")"
        done
    fi
}

delete_website() {
    echo
    read -rp "Enter website domain to delete: " domain

    local config="/etc/nginx/sites-available/$domain"
    local webroot="/var/www/$domain"

    if [[ ! -f "$config" ]]; then
        echo -e "${RED}Website configuration not found.${RESET}"
        return 1
    fi

    echo
    echo "Website: $domain"
    echo "Configuration: $config"
    echo "Directory: $webroot"

    read -rp "Delete website? (yes/no): " confirm

    if [[ "$confirm" != "yes" ]]; then
        echo "Cancelled."
        return 0
    fi

    rm -f "/etc/nginx/sites-enabled/$domain"
    rm -f "$config"

    read -rp "Delete website files too? (yes/no): " files

    if [[ "$files" == "yes" ]]; then
        rm -rf -- "$webroot"
    fi

    if nginx -t; then
        systemctl reload nginx
        echo -e "${GREEN}[OK] Website removed.${RESET}"
    else
        echo -e "${RED}[ERROR] Nginx configuration failed.${RESET}"
        return 1
    fi
}

manage_nginx() {
    echo
    echo "1. Start"
    echo "2. Stop"
    echo "3. Restart"
    echo "4. Reload"
    echo "5. Check configuration"
    echo "6. Service status"
    echo "0. Back"

    read -rp "Choose action: " action

    case "$action" in
        1) systemctl start nginx ;;
        2) systemctl stop nginx ;;
        3) systemctl restart nginx ;;
        4)
            nginx -t && systemctl reload nginx
            ;;
        5) nginx -t ;;
        6) systemctl status nginx --no-pager ;;
        0) return ;;
        *) echo "Invalid option." ;;
    esac
}

setup_ssl() {
    echo
    read -rp "Enter domain: " domain

    if [[ ! "$domain" =~ ^([a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?\.)+[a-zA-Z]{2,63}$ ]]; then
        echo "Invalid domain."
        return 1
    fi

    if [[ ! -f "/etc/nginx/sites-available/$domain" ]]; then
        echo "Website does not exist in Nginx Manager."
        return 1
    fi

    echo
    echo "SSL validation method:"
    echo "1. HTTP-01"
    echo "2. DNS-01 (manual TXT record)"

    read -rp "Choose method: " method

    read -rp "Enter email address: " email

    if [[ ! "$email" =~ ^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$ ]]; then
        echo "Invalid email."
        return 1
    fi

    install_certbot

    case "$method" in
        1)
            certbot --nginx \
                --redirect \
                --non-interactive \
                --agree-tos \
                --email "$email" \
                -d "$domain"
            ;;
        2)
            certbot certonly \
                --manual \
                --preferred-challenges dns \
                --agree-tos \
                --email "$email" \
                -d "$domain"
            ;;
        *)
            echo "Invalid method."
            return 1
            ;;
    esac

    echo
    echo "Certbot finished. Check its output above."
}

main_menu() {
    while true; do
        header

        echo "1. Install Nginx"
        echo "2. Create website"
        echo "3. List websites"
        echo "4. Delete website"
        echo "5. Configure SSL"
        echo "6. Update server"
        echo "7. Manage Nginx"
        echo "0. Exit"

        echo
        read -rp "Select option: " choice

        case "$choice" in
            1) install_nginx; pause ;;
            2) create_website; pause ;;
            3) list_websites; pause ;;
            4) delete_website; pause ;;
            5) setup_ssl; pause ;;
            6) update_system; pause ;;
            7) manage_nginx; pause ;;
            0) echo "Goodbye!"; exit 0 ;;
            *) echo "Invalid option."; pause ;;
        esac
    done
}

main_menu
