#!/usr/bin/env bash
# config/pdf-tr.conf içindeki Türkçe PDF'leri indirir ve http://box.lan/kitaplik sayfasını üretir.
# Downloads the Turkish PDFs listed in config/pdf-tr.conf and builds the http://box.lan/kitaplik page.
# Yarıda kalırsa tekrar çalıştır: inenler atlanır, yarım kalan devam eder. / Re-run to resume.
#
# Kullanım / usage:  sudo ./scripts/download-pdfs.sh [config-dosyası]
# Ortam / environment:  DEST=/library/www/html/kitaplik
set -uo pipefail

[ "$EUID" -eq 0 ] || [ -n "${DEST:-}" ] || { echo "sudo ile çalıştır / run with sudo" >&2; exit 1; }
CONF="${1:-$(cd "$(dirname "$0")/.." && pwd)/config/pdf-tr.conf}"
DEST="${DEST:-/library/www/html/kitaplik}"
MEGEP=https://megep.meb.gov.tr/mte_program_modul/moduller_pdf
command -v python3 >/dev/null || { echo "python3 gerekli / python3 is required" >&2; exit 1; }

# Türkçe karakterleri sadeleştirip dosya adı yapar / turns a Turkish title into a file name
slug() {
  sed 's/ç/c/g;s/Ç/c/g;s/ğ/g/g;s/Ğ/g/g;s/ı/i/g;s/İ/i/g;s/ö/o/g;s/Ö/o/g;s/ş/s/g;s/Ş/s/g;s/ü/u/g;s/Ü/u/g' <<<"$1" |
    tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g;s/^-+//;s/-+$//'
}
trim() { sed -E 's/^[[:space:]]+//;s/[[:space:]]+$//' <<<"$1"; }
html() { sed 's/&/\&amp;/g;s/</\&lt;/g;s/>/\&gt;/g;s/"/\&quot;/g' <<<"$1"; }

mkdir -p "$DEST"
LIST=$(mktemp); trap 'rm -f "$LIST"' EXIT
failed=0

while IFS= read -r line; do
  line="${line%%[[:space:]]#*}"                       # satır sonu yorumu / trailing comment
  case "$(trim "$line")" in ''|\#*) continue;; esac
  IFS='|' read -r cat title src <<<"$line"
  cat=$(trim "$cat"); title=$(trim "$title"); src=$(trim "$src")
  if [ -z "$cat" ] || [ -z "$title" ] || [ -z "$src" ]; then
    echo "!! hatalı satır / bad line: $line"; failed=1; continue
  fi

  case "$src" in
    megep:*) url="$MEGEP/$(python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1]))' "${src#megep:}").pdf";;
    *) url="$src";;
  esac
  dir=$(slug "$cat"); file="$(slug "$title").pdf"
  out="$DEST/$dir/$file"
  mkdir -p "$DEST/$dir"
  printf '%s\t%s\t%s\n' "$cat" "$title" "$dir/$file" >>"$LIST"

  if [ -f "$out" ]; then echo "== $title zaten var / already present"; continue; fi
  echo ">> $title"
  if ! curl -fL --retry 3 --retry-delay 5 --connect-timeout 30 --speed-limit 1024 --speed-time 60 -m 900 -C - -sS -o "$out.part" "$url"; then
    # Sunucu devam etmeyi desteklemiyorsa baştan dene / retry from scratch if the server can't resume
    rm -f "$out.part"
    if ! curl -fL --retry 3 --retry-delay 5 --connect-timeout 30 --speed-limit 1024 --speed-time 60 -m 900 -sS -o "$out.part" "$url"; then
      echo "!! indirilemedi / download failed: $url"; rm -f "$out.part"; failed=1; continue
    fi
  fi
  if [ "$(head -c 5 "$out.part")" != "%PDF-" ]; then
    echo "!! PDF değil, silindi / not a PDF, deleted: $url"; rm -f "$out.part"; failed=1; continue
  fi
  mv "$out.part" "$out"
  echo "OK $(awk -v b="$(stat -c %s "$out")" 'BEGIN{ if (b < 1048576) printf "%d KB", b/1024; else printf "%.1f MB", b/1048576 }')"
done < "$CONF"

# Listeden çıkarılan PDF'leri sil / remove PDFs that are no longer in the list
while IFS= read -r f; do
  rel="${f#"$DEST"/}"; rel="${rel%.part}"
  cut -f3 "$LIST" | grep -qxF "$rel" || { echo "-- listede yok, siliniyor / not in list, removing: $rel"; rm -f "$f"; }
done < <(find "$DEST" -name '*.pdf' -o -name '*.pdf.part')
find "$DEST" -mindepth 1 -type d -empty -delete

# --- Kitaplık sayfası / library page ---
echo ">> kitaplık sayfası yazılıyor / writing $DEST/index.html"
{
cat <<'EOF'
<!doctype html>
<html lang="tr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>HAS_PrepperDisk :: PDF Kitaplık</title>
<style>
  body{margin:0;background:#E5E5E5;color:#000;font-family:Verdana,Tahoma,Arial,sans-serif;font-size:12px}
  a{color:#006699;text-decoration:none}
  a:hover{color:#DD6900;text-decoration:underline}
  .wrap{max-width:980px;margin:0 auto;padding:10px}
  .bodyline{background:#fff;border:1px solid #98AAB1;padding:8px}
  .logo{font-family:"Trebuchet MS",Verdana,sans-serif;font-size:26px;font-weight:bold;color:#006699;letter-spacing:-1px;
    text-shadow:1px 1px 0 #C7D0D7;padding:4px}
  .logo span{color:#DD6900}
  .crumb{font-weight:bold;font-size:12px;margin:8px 2px}
  .toc{margin:0 2px 10px;line-height:1.8}
  table.forumline{width:100%;border-collapse:collapse;border:1px solid #006699;background:#fff;margin-bottom:10px}
  .forumline td{padding:6px 8px;border:1px solid #fff}
  td.cat{background:linear-gradient(#EEF2F5,#C7D0D7);height:22px;font-weight:bold;font-size:13px;letter-spacing:1px}
  td.row1{background:#EFEFEF}
  td.size{background:#DEE3E7;width:70px;text-align:right;font-size:11px;color:#444;white-space:nowrap}
  .search td{background:#EFEFEF}
  .search input{font-family:Verdana,sans-serif;font-size:12px;border:1px solid #7F9DB9;padding:3px;width:260px;max-width:100%;box-sizing:border-box}
  .copy{text-align:center;font-size:10px;color:#444;margin:12px 0 4px;line-height:1.6}
  @media (max-width:640px){
    body{font-size:15px} .wrap{padding:4px} .logo{font-size:22px} .crumb{font-size:14px}
    .forumline td{padding:10px 6px} td.cat{font-size:14px} td.size{font-size:12px}
    .search input{font-size:16px;padding:6px;width:100%}
  }
</style>
</head>
<body>
<div class="wrap"><div class="bodyline">
  <div class="logo">HAS_<span>Prepper</span>Disk</div>
  <div class="crumb"><a href="/home">HAS_PrepperDisk Ana Sayfa</a> &raquo; PDF Kitaplık</div>
  <table class="forumline search"><tr><td>
    <b>Süz:</b> <input type="search" id="q" placeholder="ilk yardım, domates, akü..." autocomplete="off">
  </td></tr></table>
EOF
# İçindekiler / table of contents
printf '  <div class="toc">'
cut -f1 "$LIST" | awk '!s[$0]++' | while IFS= read -r c; do
  printf '<a href="#%s">%s</a> &middot; ' "$(slug "$c")" "$(html "$c")"
done | sed 's/ &middot; $//'
printf '</div>\n'

cut -f1 "$LIST" | awk '!s[$0]++' | while IFS= read -r c; do
  printf '  <table class="forumline" id="%s">\n    <tr><td class="cat" colspan="2">%s</td></tr>\n' "$(slug "$c")" "$(html "$c")"
  awk -F'\t' -v c="$c" '$1==c' "$LIST" | while IFS=$'\t' read -r _ t p; do
    [ -f "$DEST/$p" ] || continue
    mb=$(awk -v b="$(stat -c %s "$DEST/$p")" 'BEGIN{printf "%.1f MB", b/1048576}')
    printf '    <tr class="it"><td class="row1"><a href="%s">%s</a></td><td class="size">%s</td></tr>\n' "$p" "$(html "$t")" "$mb"
  done
  printf '  </table>\n'
done

cat <<'EOF'
  <div class="copy">PDF'ler MEB (MEGEP, ilk yardım), İPKB, Hacettepe, Tarım ve Orman Bakanlığı, Hesperian ve diğer Türkçe kaynaklardan indirildi.<br>
  Liste: config/pdf-tr.conf &middot; Güncellemek için: sudo ./scripts/download-pdfs.sh</div>
</div></div>
<script>
// Başlığa göre süz; Türkçe küçük harf ve aksansız eşleşme / filter by title, Turkish-aware and accent-insensitive
const norm = s => s.toLocaleLowerCase("tr").normalize("NFD").replace(/[̀-ͯ]/g, "").replace(/ı/g, "i");
const q = document.getElementById("q");
q.addEventListener("input", () => {
  const v = norm(q.value.trim());
  document.querySelectorAll("table.forumline[id]").forEach(t => {
    let any = false;
    t.querySelectorAll("tr.it").forEach(r => { const ok = !v || norm(r.textContent).includes(v); r.hidden = !ok; any ||= ok; });
    t.hidden = !any;
  });
});
</script>
</body>
</html>
EOF
} >"$DEST/index.html.tmp" && mv "$DEST/index.html.tmp" "$DEST/index.html"

n=$(find "$DEST" -name '*.pdf' | wc -l)
echo "Kitaplık hazır / library ready: $n PDF, $(du -sh "$DEST" | cut -f1) -> http://box.lan/kitaplik"
exit $failed
