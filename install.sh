#!/usr/bin/env bash
# FaceGate – Installation auf dem Raspberry Pi in einem Rutsch.
#
#   curl -fsSL https://raw.githubusercontent.com/FelixHCySe/FaceGate/main/install.sh | bash
#
# oder im geklonten Ordner:  ./install.sh
set -euo pipefail

REPO="https://github.com/FelixHCySe/FaceGate.git"
DIR="$HOME/facegate"
USER_NAME="$(id -un)"

step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
ok()   { printf '\033[1;32m✓ %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m! %s\033[0m\n' "$*"; }

if [ "$(id -u)" -eq 0 ]; then
  echo "Bitte NICHT mit sudo starten, sondern als normaler Benutzer." >&2
  exit 1
fi

step "1/6 Systempakete installieren (fragt evtl. nach deinem Passwort)"
sudo apt-get update
sudo apt-get install -y python3-picamera2 python3-gpiozero python3-venv python3-numpy git curl
ok "Systempakete installiert"

step "2/6 Kamera prüfen"
CAMS="$(rpicam-hello --list-cameras 2>&1 || true)"
if printf '%s' "$CAMS" | grep -q "Available cameras"; then
  ok "Kamera gefunden"
else
  warn "Keine Kamera gefunden – Kabel prüfen (Pi 5 braucht 22-auf-15-Pin). Installation läuft trotzdem weiter."
fi

step "3/6 FaceGate holen"
if [ -f "./main.py" ] && [ -f "./recognizer.py" ]; then
  DIR="$(pwd)"
  ok "Verwende vorhandenen Ordner $DIR"
elif [ -d "$DIR/.git" ]; then
  git -C "$DIR" pull --ff-only
  ok "Aktualisiert: $DIR"
else
  git clone "$REPO" "$DIR"
  ok "Geklont nach $DIR"
fi
cd "$DIR"

step "4/6 Python-Umgebung einrichten"
[ -d .venv ] || python3 -m venv --system-site-packages .venv
.venv/bin/pip install --upgrade pip -q
.venv/bin/pip install -r requirements.txt -q
ok "Python-Pakete installiert"

step "5/6 KI-Modelle laden"
chmod +x download_models.sh
./download_models.sh

step "6/6 Admin-Passwort fürs Dashboard"
if [ -f data/admin.hash ]; then
  ok "Passwort ist schon gesetzt (ändern mit: .venv/bin/python cli.py set-password)"
else
  .venv/bin/python cli.py set-password </dev/tty
fi

# Autostart mit dem richtigen Benutzer und Pfad
echo
read -r -p "Soll FaceGate beim Booten automatisch starten? [j/N] " AUTO </dev/tty || AUTO=n
if [[ "$AUTO" =~ ^[jJyY] ]]; then
  read -r -p "Ist ein Monitor am Pi angeschlossen? [j/N] " MON </dev/tty || MON=n
  EXTRA=""; [[ "$MON" =~ ^[jJyY] ]] || EXTRA=" --headless"
  sed -e "s|^User=.*|User=$USER_NAME|" \
      -e "s|^WorkingDirectory=.*|WorkingDirectory=$DIR|" \
      -e "s|^ExecStart=.*|ExecStart=$DIR/.venv/bin/python main.py$EXTRA|" \
      facegate.service | sudo tee /etc/systemd/system/facegate.service >/dev/null
  sudo systemctl daemon-reload
  sudo systemctl enable --now facegate
  ok "Autostart eingerichtet – Logs: journalctl -u facegate -f"
fi

IP="$(hostname -I | awk '{print $1}')"
printf '\n\033[1;32mFertig!\033[0m\n'
echo "Dashboard:      http://$IP:8080"
echo "Manuell starten: cd $DIR && .venv/bin/python main.py   (ohne Monitor: --headless)"
