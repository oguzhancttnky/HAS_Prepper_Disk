#!/usr/bin/env bash
# Kurulu bir Internet-in-a-Box'a tüm dünya OpenStreetMap haritasını kurar (sokak ve bina seviyesi).
# Installs the whole-world OpenStreetMap (street and building level) on an existing Internet-in-a-Box.
#
# config/iiab-overrides.yml içindeki maps_* ayarlarını /etc/iiab/local_vars.yml'e yazar ve IIAB'ın
# harita modülünü yeniden kurar. İndirme aria2 ile yapılır; yarıda kalırsa tekrar çalıştır, devam eder.
# Writes the maps_* settings to local_vars.yml and reinstalls IIAB's maps role. Re-run to resume.
#
# ~90 GB indirir, internet hızına göre saatler sürer. SSH koptuğunda durmaması için tmux içinde çalıştır:
# Downloads ~90 GB. Run inside tmux so it survives an SSH disconnect:
#   sudo apt install -y tmux && tmux        (sonra / then)  sudo ./scripts/install-maps.sh
#   Bağlantı koparsa / if disconnected:  tmux attach
#
# Kullanım / usage:  sudo ./scripts/install-maps.sh [--yes]
#   --yes: soru sorma (tmux uyarısı) / don't ask (tmux warning)
set -euo pipefail

[ "$EUID" -eq 0 ] || { echo "sudo ile çalıştır / run with sudo" >&2; exit 1; }
REPO="$(cd "$(dirname "$0")/.." && pwd)"
VARS=/etc/iiab/local_vars.yml
IIAB=/opt/iiab/iiab
NEED_GB=95   # ~89 GB vektör + ~1,2 GB uydu + pay / vector + satellite + headroom

if [ ! -f "$VARS" ] || [ ! -x "$IIAB/runrole" ]; then
  echo "Internet-in-a-Box kurulu değil / not installed. Önce / first: sudo ./install.sh" >&2; exit 1
fi
if [ "${1:-}" != "--yes" ] && [ -z "${TMUX:-}${STY:-}" ]; then
  echo "Uyarı / warning: tmux ya da screen içinde değilsin. SSH koparsa indirme durur (tekrar çalıştırınca devam eder)."
  echo "Not inside tmux/screen: an SSH disconnect stops the download (re-running resumes it)."
  read -rp "Devam? / Continue? [e/y/N] " a
  case "$a" in e|E|y|Y) ;; *) exit 1;; esac
fi

# Eski harita sistemi (osm-vector-maps, 2020 verisi) yeni /maps sayfasında görünmez; yerini boşalt
# The old osm-vector-maps data (2020) is not shown by /maps; free its space
if [ -d /library/www/osm-vector-maps ]; then
  echo ">> Eski harita siliniyor / removing old map: $(du -sh /library/www/osm-vector-maps | cut -f1) /library/www/osm-vector-maps"
  rm -rf /library/www/osm-vector-maps
  idx=/library/www/html/common/assets/vector-map-idx.json
  [ -f "$idx" ] && echo '{}' > "$idx"
fi

# Yer kontrolü: zaten inmiş harita dosyaları sayılır / free-space check counts map files already downloaded
have=$(du -sb /library/maps 2>/dev/null | cut -f1); have=${have:-0}
avail=$(df -B1 --output=avail /library | tail -1 | tr -dc '0-9')
if [ $((avail + have)) -lt $((NEED_GB * 1000 * 1000 * 1000)) ]; then
  echo "!! Yer yok / not enough space: gerekli / needed ~${NEED_GB} GB, boş / free $((avail / 1000000000)) GB" >&2
  echo "   Yer açmak için kapattığın ZIM'leri sil / free space by deleting ZIMs you turned off: /library/zims/content" >&2
  exit 1
fi

# Ayarları yaz / write settings
cp "$VARS" "$VARS.bak.$(date +%Y%m%d%H%M%S)"
grep -E '^(maps|osm_vector_maps)_[a-z_]+:' "$REPO/config/iiab-overrides.yml" | while IFS= read -r line; do
  key="${line%%:*}"
  # IIAB kaldırmayı desteklemez: eski sistem bir kez kurulduysa _install True kalmalı (_enabled False yeter)
  # IIAB doesn't support uninstalls: once installed, _install must stay True (_enabled False is enough)
  if [ "$key" = osm_vector_maps_install ] && grep -q '^osm_vector_maps_installed:' /etc/iiab/iiab_state.yml 2>/dev/null; then
    line="osm_vector_maps_install: True"
  fi
  sed -i "/^${key}:/d" "$VARS"
  printf '%s\n' "$line" >> "$VARS"
  echo "   $line"
done

# En güncel harita kataloğunu kullan / use the newest map catalog (IIAB README: "How to change or upgrade")
rm -f /library/www/maps/maps-catalog-global-orig.json

echo ">> Harita modülü yeniden kuruluyor / reinstalling the maps role (saatler sürebilir / may take hours)"
cd "$IIAB"
# --reinstall yalnız harita modülü daha önce kurulduysa geçerli / --reinstall only works if the role was installed
if grep -q '^maps_' /etc/iiab/iiab_state.yml 2>/dev/null; then
  ./runrole --reinstall maps
else
  ./runrole maps
fi

echo ">> Kurulan harita dosyaları / installed map files:"
find /library/maps /library/www/maps -maxdepth 2 -name '*.pmtiles' -size +100M -exec ls -lh {} + 2>/dev/null | awk '{print "   " $5 "  " $NF}'
IP=$(hostname -I | awk '{print $1}')
echo "Bitti / done: http://$IP/maps  (hotspot üzerinden / via hotspot: http://box.lan/maps)"
