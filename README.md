# Multi-Tier Web Application Deployment (Capstone Project)

A hands-on project for students who already know core Linux (users/groups,
permissions, sudo, package management, services, processes, storage, Apache,
troubleshooting). This project puts all of it together into one real,
working 3-tier deployment.

## Architecture

```
                 Internet / Browser
                        |
                        v
   ┌─────────────────────────────────────────┐
   │   TIER 1 — WEB TIER (Apache)             │
   │   - Serves static frontend                │
   │   - Reverse proxies /api/* to App Tier    │
   │   - Port 80                                │
   └───────────────────┬───────────────────────┘
                        |  ProxyPass /api/ -> 127.0.0.1:5000
                        v
   ┌─────────────────────────────────────────┐
   │   TIER 2 — APP TIER (Flask API)           │
   │   - Runs as a systemd service              │
   │   - Business logic                          │
   │   - Port 5000 (internal only)                │
   └───────────────────┬───────────────────────┘
                        |  MySQL connection
                        v
   ┌─────────────────────────────────────────┐
   │   TIER 3 — DATABASE TIER (MySQL)           │
   │   - Stores application data                 │
   │   - Port 3306 (internal only)                 │
   └─────────────────────────────────────────┘
```

You can deploy this on **ONE VM** (all 3 tiers as separate services — good for teaching)
or on **THREE separate VMs** (real production-style — good for a more advanced batch).
Both paths are given below. Start with the single-VM path for teaching; mention the
3-VM path as the "how it looks in a real company" extension.

---

## Quick Start (Automated)

If you just want it running fast (for a demo, or to show students the target
end-state before they build it manually), a one-shot script is included:

```bash
git clone <your-repo-url>
cd multi-tier-capstone
chmod +x deploy.sh
./deploy.sh
```

This runs every step in Part A below automatically on a fresh Ubuntu 22.04/24.04
VM, and finishes by curling `/api/health` and `/api/students` to confirm it
works. Then open `http://<server-ip>/` in a browser.

**Recommended teaching flow:** have students run `deploy.sh` once to see the
target end-state working, then tear it down and rebuild it manually using
Part A step-by-step so they actually learn each piece.

---

## PART A — Single VM Deployment (manual, step-by-step)

### Step 1: Update system & install prerequisites
```bash
sudo dnf update && sudo dnf upgrade -y
sudo dnf install -y httpd python3 python3-pip python3-venv mysql-server git
```

### Step 2: Create a dedicated service user (Users & Groups + Sudo lessons in action)
```bash
sudo useradd -m -s /bin/bash appuser
sudo mkdir -p /opt/myapp
sudo chown -R appuser:appuser /opt/myapp
```

### Step 3: Set up the Database Tier (MySQL)
```bash
sudo systemctl enable --now mysql
sudo mysql_secure_installation      # set root password, remove test DB, etc.
```
Log in and create the database, table, and app-specific DB user:
```bash
sudo mysql -u root -p
```
```sql
CREATE DATABASE studentdb;
CREATE USER 'appuser'@'localhost' IDENTIFIED BY 'StrongPass123!';
GRANT ALL PRIVILEGES ON studentdb.* TO 'appuser'@'localhost';
FLUSH PRIVILEGES;

USE studentdb;
CREATE TABLE students (
    id INT AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(100),
    course VARCHAR(100)
);
INSERT INTO students (name, course) VALUES
  ('Asha Rao', 'Linux Administration'),
  ('Ravi Kumar', 'DevOps Fundamentals');
EXIT;
```

### Step 4: Deploy the App Tier (Flask API)
Copy the `app/` folder (already in this repo) to the server:
```bash
sudo cp -r app/* /opt/myapp/
sudo chown -R appuser:appuser /opt/myapp
cd /opt/myapp
sudo -u appuser python3 -m venv venv
sudo -u appuser ./venv/bin/pip install -r requirements.txt
```
Test it manually first:
```bash
sudo -u appuser /opt/myapp/venv/bin/python3 /opt/myapp/app.py
# In another terminal: curl localhost:5000/health
# Ctrl+C to stop once confirmed working
```

### Step 5: Run the App Tier as a systemd service (Service Management lesson in action)
Create `/etc/systemd/system/myapp.service`:
```ini
[Unit]
Description=Flask App Tier - Student API
After=network.target mysql.service

[Service]
User=appuser
WorkingDirectory=/opt/myapp
Environment=DB_HOST=127.0.0.1
Environment=DB_USER=appuser
Environment=DB_PASS=StrongPass123!
Environment=DB_NAME=studentdb
ExecStart=/opt/myapp/venv/bin/python3 /opt/myapp/app.py
Restart=always

[Install]
WantedBy=multi-user.target
```
```bash
sudo systemctl daemon-reload
sudo systemctl enable --now myapp
sudo systemctl status myapp
curl localhost:5000/health
curl localhost:5000/students
```

### Step 6: Set up the Web Tier (Apache reverse proxy + static frontend)
```bash
sudo a2enmod proxy proxy_http
sudo mkdir -p /var/www/myapp
```
Copy the ready-made frontend from this repo (`frontend/index.html` — a nicer
table view instead of raw JSON):
```bash
sudo cp frontend/index.html /var/www/myapp/index.html
sudo chown -R www-data:www-data /var/www/myapp
```
Create the Virtual Host `/etc/httpd/sites-available/myapp.conf`:
```apache
<VirtualHost *:80>
    ServerName myapp.local
    DocumentRoot /var/www/myapp

    ProxyPreserveHost On
    ProxyPass /api/ http://127.0.0.1:5000/
    ProxyPassReverse /api/ http://127.0.0.1:5000/

    ErrorLog ${APACHE_LOG_DIR}/myapp_error.log
    CustomLog ${APACHE_LOG_DIR}/myapp_access.log combined
</VirtualHost>
```
```bash
sudo a2ensite myapp.conf
sudo a2dissite 000-default.conf
sudo apachectl configtest
sudo systemctl reload httpd
```

### Step 7: Open the firewall
```bash
sudo ufw allow 'Apache Full'
sudo ufw status
```

### Step 8: Test end to end
```bash
curl localhost/                 # frontend HTML
curl localhost/api/health         # -> {"status":"ok","tier":"app"}
curl localhost/api/students        # -> JSON list of students from MySQL
```
Open `http://<server-ip>/` in a browser — you should see the student list load via
the API, proving all 3 tiers are talking to each other.

---

## PART B — Three-VM "real production" layout (optional stretch goal)

| VM | Role | What to install |
|---|---|---|
| VM1 (Web) | Apache reverse proxy + static frontend | httpd only |
| VM2 (App) | Flask API | python3, pip, the app code |
| VM3 (DB)  | MySQL | mysql-server |

Differences from Part A:
- On VM3, edit `/etc/mysql/mysql.conf.d/mysqld.cnf`, change `bind-address` from
  `127.0.0.1` to `0.0.0.0` (or the VM2 private IP), then:
  ```sql
  CREATE USER 'appuser'@'<VM2_IP>' IDENTIFIED BY 'StrongPass123!';
  GRANT ALL PRIVILEGES ON studentdb.* TO 'appuser'@'<VM2_IP>';
  FLUSH PRIVILEGES;
  ```
- On VM2's systemd service, set `Environment=DB_HOST=<VM3_IP>`.
- On VM1's Apache VirtualHost, set `ProxyPass /api/ http://<VM2_IP>:5000/`.
- Use firewall rules (`ufw allow from <VM2_IP> to any port 3306`) to only allow
  the App tier to reach the DB tier — a real security practice.

This variant is a great "final exam" — walk students through re-deploying the exact
same app across 3 machines and explaining why each tier is isolated.

---

## Troubleshooting Checklist for This Project
| Symptom | Check |
|---|---|
| Blank page / can't connect | `systemctl status httpd`, `ufw status` |
| `/api/health` gives 502 | `systemctl status myapp`, `journalctl -u myapp -f` |
| `/api/students` gives 500 / DB error | `systemctl status mysql`, verify DB user/password, `mysql -u appuser -p studentdb` |
| Permission denied errors | `ls -l /var/www/myapp`, `ls -l /opt/myapp`, correct ownership with `chown` |
| Changes to code not reflecting | Did you `systemctl restart myapp`? |

## What Students Learn By Completing This
- Users/groups & sudo: created a dedicated non-root service account
- Permissions: correctly owns web root and app directory
- Package management: installed httpd/mysql-server/python3 via apt
- Service management: ran the app as a systemd service, enabled on boot
- Process management: verified via `ps`, `systemctl status`, `journalctl`
- Storage: checked disk space before/after installs
- Apache hosting: static frontend + reverse proxy to a backend API
- Troubleshooting: diagnosed and fixed intentional breakages using the checklist

## Suggested Grading / Demo Format
Ask each student to:
1. Deploy this end-to-end on their own VM.
2. Take a screenshot of `curl localhost/api/students` returning real data.
3. Intentionally break one tier (stop a service, change a permission) and write a
   1-paragraph explanation of how they diagnosed and fixed it.
