#!/usr/bin/env bash
# İnternetsiz İngilizce <-> Türkçe çeviriyi kurar: http://box.lan/ceviri/
# Installs offline English <-> Turkish translation at http://box.lan/ceviri/
#
# Argos Translate modelleri (~260 MB) ve CTranslate2 (~90 MB) /library/ceviri altına iner.
# Argos Translate models and CTranslate2 go to /library/ceviri. Re-run to update; safe to repeat.
#
# Kullanım / usage:  sudo ./scripts/install-translate.sh
set -euo pipefail

[ "$EUID" -eq 0 ] || { echo "sudo ile çalıştır / run with sudo" >&2; exit 1; }
REPO="$(cd "$(dirname "$0")/.." && pwd)"
DIR=/library/ceviri
PORT=5005
ARGOS=https://argos-net.com/v1

mkdir -p "$DIR/models"

# --- Modeller / models
for pair in en_tr tr_en; do
  name="translate-${pair}-1_5"
  if [ -f "$DIR/models/$name/model/model.bin" ]; then
    echo "== $name zaten var / already present"; continue
  fi
  echo ">> $name indiriliyor / downloading"
  tmp=$(mktemp)
  curl -fL --retry 3 -sS -o "$tmp" "$ARGOS/$name.argosmodel"
  python3 -c 'import sys,zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$tmp" "$DIR/models"
  rm -f "$tmp"
done

# --- Çeviri motoru / translation engine
if [ ! -x "$DIR/venv/bin/python" ]; then
  echo ">> Python ortamı kuruluyor / creating venv"
  python3 -m venv "$DIR/venv"
fi
"$DIR/venv/bin/pip" install -q --no-cache-dir --upgrade ctranslate2 sentencepiece
install -m 644 "$REPO/translate/server.py" "$DIR/server.py"

# --- Servis / service
cat > /etc/systemd/system/ceviri.service <<EOF
[Unit]
Description=HAS_PrepperDisk internetsiz çeviri (İngilizce <-> Türkçe)
After=network.target

[Service]
ExecStart=$DIR/venv/bin/python $DIR/server.py
Environment=CEVIRI_MODELS=$DIR/models CEVIRI_PORT=$PORT
DynamicUser=yes
Nice=5
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable ceviri >/dev/null 2>&1
systemctl restart ceviri

# --- nginx: /ceviri/ -> 127.0.0.1:5005
cat > /etc/nginx/conf.d/ceviri-nginx.conf <<EOF
location = /ceviri { return 301 /ceviri/; }
location /ceviri/ {
    proxy_pass http://127.0.0.1:$PORT;
    proxy_read_timeout 300;
    client_max_body_size 64k;
}
EOF
nginx -t -q 2>/dev/null || { nginx -t; exit 1; }
systemctl reload nginx

sleep 1
code=$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1/ceviri/ || true)
[ "$code" = 200 ] || { echo "!! Sayfa açılmadı / page check failed: HTTP $code (sudo journalctl -u ceviri)" >&2; exit 1; }
echo "Çeviri hazır / translation ready: $(du -sh "$DIR" | cut -f1) -> http://box.lan/ceviri/"
