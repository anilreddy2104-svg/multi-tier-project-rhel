#!/bin/bash
# ============================================================
# Multi-Tier App - Automated Single-VM Deployment Script
# Tested on Ubuntu 22.04 / 24.04
#
# Run this on a fresh Ubuntu VM as a sudo-capable user:
#   chmod +x deploy.sh
#   ./deploy.sh
#
# It sets up:
#   Tier 1 - Apache (web/reverse-proxy)
#   Tier 2 - Flask API (app, via systemd)
#   Tier 3 - MySQL (database)
# ============================================================
set -e

DB_NAME="studentdb"
DB_USER="appuser"
DB_PASS="StrongPass123!"
APP_DIR="/opt/myapp"
WEB_DIR="/var/www/myapp"
SERVICE_USER="appuser"

echo ">>> [1/8] Updating system & installing packages..."
sudo apt update -y
sudo apt install -y apache2 python3 python3-pip python3-venv mysql-server git

echo ">>> [2/8] Creating dedicated service user..."
if ! id "$SERVICE_USER" &>/dev/null; then
    sudo useradd -m -s /bin/bash "$SERVICE_USER"
fi
sudo mkdir -p "$APP_DIR"
sudo chown -R "$SERVICE_USER:$SERVICE_USER" "$APP_DIR"

echo ">>> [3/8] Starting MySQL and configuring database..."
sudo systemctl enable --now mysql
sudo mysql -e "CREATE DATABASE IF NOT EXISTS ${DB_NAME};"
sudo mysql -e "CREATE USER IF NOT EXISTS '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASS}';"
sudo mysql -e "GRANT ALL PRIVILEGES ON ${DB_NAME}.* TO '${DB_USER}'@'localhost';"
sudo mysql -e "FLUSH PRIVILEGES;"
sudo mysql "$DB_NAME" -e "CREATE TABLE IF NOT EXISTS students (id INT AUTO_INCREMENT PRIMARY KEY, name VARCHAR(100), course VARCHAR(100));"
sudo mysql "$DB_NAME" -e "INSERT INTO students (name, course) SELECT * FROM (SELECT 'Asha Rao','Linux Administration') AS tmp WHERE NOT EXISTS (SELECT id FROM students LIMIT 1);"

echo ">>> [4/8] Deploying app code..."
sudo cp -r app/* "$APP_DIR"/
sudo chown -R "$SERVICE_USER:$SERVICE_USER" "$APP_DIR"
sudo -u "$SERVICE_USER" python3 -m venv "$APP_DIR/venv"
sudo -u "$SERVICE_USER" "$APP_DIR/venv/bin/pip" install -q -r "$APP_DIR/requirements.txt"

echo ">>> [5/8] Creating systemd service for app tier..."
sudo tee /etc/systemd/system/myapp.service > /dev/null << SERVICEEOF
[Unit]
Description=Flask App Tier - Student API
After=network.target mysql.service

[Service]
User=${SERVICE_USER}
WorkingDirectory=${APP_DIR}
Environment=DB_HOST=127.0.0.1
Environment=DB_USER=${DB_USER}
Environment=DB_PASS=${DB_PASS}
Environment=DB_NAME=${DB_NAME}
ExecStart=${APP_DIR}/venv/bin/python3 ${APP_DIR}/app.py
Restart=always

[Install]
WantedBy=multi-user.target
SERVICEEOF

sudo systemctl daemon-reload
sudo systemctl enable --now myapp

echo ">>> [6/8] Setting up Apache web tier..."
sudo a2enmod proxy proxy_http > /dev/null
sudo mkdir -p "$WEB_DIR"
sudo cp frontend/index.html "$WEB_DIR"/index.html
sudo chown -R www-data:www-data "$WEB_DIR"

sudo tee /etc/apache2/sites-available/myapp.conf > /dev/null << APACHEEOF
<VirtualHost *:80>
    ServerName myapp.local
    DocumentRoot ${WEB_DIR}

    ProxyPreserveHost On
    ProxyPass /api/ http://127.0.0.1:5000/
    ProxyPassReverse /api/ http://127.0.0.1:5000/

    ErrorLog \${APACHE_LOG_DIR}/myapp_error.log
    CustomLog \${APACHE_LOG_DIR}/myapp_access.log combined
</VirtualHost>
APACHEEOF

sudo a2ensite myapp.conf > /dev/null
sudo a2dissite 000-default.conf > /dev/null || true
sudo apachectl configtest
sudo systemctl reload apache2

echo ">>> [7/8] Opening firewall (if ufw is active)..."
if command -v ufw &> /dev/null; then
    sudo ufw allow 'Apache Full' || true
fi

echo ">>> [8/8] Running end-to-end test..."
sleep 2
echo "--- /api/health ---"
curl -s localhost/api/health && echo
echo "--- /api/students ---"
curl -s localhost/api/students && echo

echo ""
echo "============================================================"
echo " Deployment complete!"
echo " Visit http://<your-server-ip>/ in a browser to see it live."
echo "============================================================"
