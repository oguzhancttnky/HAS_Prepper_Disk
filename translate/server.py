#!/usr/bin/env python3
"""İnternetsiz İngilizce <-> Türkçe çeviri sayfası (http://box.lan/ceviri/).
Offline English <-> Turkish translation page.

Argos Translate modellerini CTranslate2 ile çalıştırır; yalnızca Python standart kütüphanesi,
ctranslate2 ve sentencepiece gerekir. Modeller ilk istekte yüklenir, boştayken işlemci harcamaz.
Runs Argos Translate models with CTranslate2. Models load on first use; idle costs no CPU.

Kurulum / install: sudo ./scripts/install-translate.sh
"""
import json
import os
import re
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MODELS = os.environ.get("CEVIRI_MODELS", "/library/ceviri/models")
HOST, PORT = "127.0.0.1", int(os.environ.get("CEVIRI_PORT", "5005"))
MAX_CHARS = 6000
PAIRS = {"en_tr": "translate-en_tr-1_5", "tr_en": "translate-tr_en-1_5"}

_lock = threading.Lock()
_loaded = {}


def _model(pair):
    if pair not in _loaded:
        import ctranslate2
        import sentencepiece as spm
        d = os.path.join(MODELS, PAIRS[pair])
        sp = spm.SentencePieceProcessor(model_file=os.path.join(d, "sentencepiece.model"))
        tr = ctranslate2.Translator(os.path.join(d, "model"), device="cpu",
                                    inter_threads=1, intra_threads=os.cpu_count() or 4)
        _loaded[pair] = (sp, tr)
    return _loaded[pair]


# Cümle sonu: . ! ? … ardından boşluk / sentence end followed by whitespace
_SENT = re.compile(r"(?<=[.!?…])\s+")
_END = ".!?…:;"


def _run(sp, tr, text):
    src = sp.encode(text, out_type=str)
    res = tr.translate_batch([src], beam_size=4, replace_unknowns=True, repetition_penalty=1.3,
                             no_repeat_ngram_size=3, max_decoding_length=min(256, 2 * len(src) + 8))
    return sp.decode(res[0].hypotheses[0]).strip()


def _lower_first(s, pair):
    # "CPR", "NHS" gibi kısaltmalara dokunma / leave acronyms alone
    if len(s) > 1 and s[1].isupper():
        return s
    c = s[0]
    if pair == "tr_en":
        c = {"I": "ı", "İ": "i"}.get(c, c.lower())
    elif not (c == "I" and (len(s) == 1 or not s[1].isalpha())):  # İngilizce "I" zamiri kalsın
        c = c.lower()
    return c + s[1:]


def _norm(s):
    return re.sub(r"[\W_]+", "", s).casefold()


def _one(sp, tr, sent, pair):
    # Model noktasız tek kelimeyi sözlük maddesi sanıp tekrarlıyor ("Su su su..."): nokta ekle, sonra sil.
    # Without a full stop the model treats a lone word as a dictionary entry and repeats it.
    added = sent[-1] not in _END
    text = sent + "." if added else sent
    # Büyük harfle başlayan kısa ifadeyi özel isim sanıp çevirmiyor ("Observe" -> "Observe",
    # "Şişlik" -> "Stolen"); kısa ifadede ilk harfi küçült, uzun cümlede yalnızca kopyalarsa küçültüp tekrar dene.
    # Capitalised short phrases get treated as names; lowercase them, or retry long ones that came back copied.
    if len(sent.split()) <= 3:
        out = _run(sp, tr, _lower_first(text, pair))
    else:
        out = _run(sp, tr, text)
        if _norm(out) == _norm(text):
            out = _run(sp, tr, _lower_first(text, pair))
    if sent[0].isupper() and out:
        out = out[0].upper() + out[1:]
    return out[:-1].rstrip() if added and out.endswith(".") else out


def translate(text, pair):
    sp, tr = _model(pair)
    out = []
    for para in text.split("\n"):
        sents = [s for s in _SENT.split(para.strip()) if s]
        out.append(" ".join(_one(sp, tr, s, pair) for s in sents))
    return "\n".join(out)


PAGE = r"""<!doctype html>
<html lang="tr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>HAS_PrepperDisk :: Çeviri</title>
<style>
  body{margin:0;background:#E5E5E5;color:#000;font-family:Verdana,Tahoma,Arial,sans-serif;font-size:12px}
  a{color:#006699;text-decoration:none} a:hover{color:#DD6900;text-decoration:underline}
  .wrap{max-width:980px;margin:0 auto;padding:10px}
  .bodyline{background:#fff;border:1px solid #98AAB1;padding:8px}
  .logo{font-family:"Trebuchet MS",Verdana,sans-serif;font-size:26px;font-weight:bold;color:#006699;letter-spacing:-1px;
    text-shadow:1px 1px 0 #C7D0D7;padding:4px}
  .logo span{color:#DD6900}
  .crumb{font-weight:bold;font-size:12px;margin:8px 2px}
  table.forumline{width:100%;border-collapse:collapse;border:1px solid #006699;background:#fff;margin-bottom:10px}
  .forumline td{padding:8px;border:1px solid #fff;vertical-align:top}
  td.cat{background:linear-gradient(#EEF2F5,#C7D0D7);font-weight:bold;font-size:13px;letter-spacing:1px}
  td.row1{background:#EFEFEF}
  textarea{width:100%;box-sizing:border-box;min-height:150px;font-family:Verdana,sans-serif;font-size:13px;
    border:1px solid #7F9DB9;padding:6px;resize:vertical}
  #out{white-space:pre-wrap;min-height:60px;background:#fff;border:1px solid #98AAB1;padding:6px;font-size:13px}
  .btns{margin:8px 0;display:flex;gap:6px;flex-wrap:wrap}
  button{font-family:Verdana,sans-serif;font-size:13px;font-weight:bold;padding:8px 12px;border:1px solid #006699;
    background:linear-gradient(#fff,#DEE3E7);color:#006699;cursor:pointer}
  button:disabled{color:#999;border-color:#999;cursor:wait}
  .hint{color:#444;font-size:11px;line-height:1.6}
  @media (max-width:640px){ body{font-size:15px} .wrap{padding:4px} .logo{font-size:22px}
    textarea,#out{font-size:16px} button{flex:1;font-size:15px;padding:12px} }
</style>
</head>
<body>
<div class="wrap"><div class="bodyline">
  <div class="logo">HAS_<span>Prepper</span>Disk</div>
  <div class="crumb"><a href="/home">HAS_PrepperDisk Ana Sayfa</a> &raquo; Çeviri</div>
  <table class="forumline">
    <tr><td class="cat">İnternetsiz Çeviri: İngilizce &harr; Türkçe</td></tr>
    <tr><td class="row1">
      <textarea id="in" maxlength="6000" placeholder="Çevrilecek metni buraya yapıştır..."></textarea>
      <div class="btns">
        <button data-pair="en_tr">İngilizce &rarr; Türkçe</button>
        <button data-pair="tr_en">Türkçe &rarr; İngilizce</button>
      </div>
      <div id="out"></div>
      <p class="hint">Kütüphanedeki İngilizce bir paragrafı (MedlinePlus, WikiMed, NHS...) kopyalayıp buraya yapıştır.
      Bir cümle 1&ndash;3 saniyede çevrilir; uzun metinlerde bekle. Makine çevirisidir: ilaç dozu gibi kritik bilgiyi
      asıl metinden de kontrol et.</p>
    </td></tr>
  </table>
</div></div>
<script>
const inp = document.getElementById("in"), out = document.getElementById("out");
const btns = document.querySelectorAll("button[data-pair]");
btns.forEach(b => b.addEventListener("click", async () => {
  const text = inp.value.trim();
  if (!text) return;
  btns.forEach(x => x.disabled = true);
  out.textContent = "Çevriliyor...";
  try {
    const r = await fetch("api", {method: "POST", headers: {"Content-Type": "application/json"},
      body: JSON.stringify({text, pair: b.dataset.pair})});
    const j = await r.json();
    out.textContent = j.translation ?? ("Hata: " + (j.error || r.status));
  } catch (e) {
    out.textContent = "Hata: çeviri servisine ulaşılamadı.";
  }
  btns.forEach(x => x.disabled = false);
}));
</script>
</body>
</html>
"""


class Handler(BaseHTTPRequestHandler):
    def _send(self, code, body, ctype):
        data = body.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def _json(self, code, obj):
        self._send(code, json.dumps(obj, ensure_ascii=False), "application/json; charset=utf-8")

    def do_GET(self):
        if self.path.split("?")[0] in ("/ceviri/", "/ceviri/index.html", "/"):
            self._send(200, PAGE, "text/html; charset=utf-8")
        else:
            self._send(404, "not found", "text/plain")

    def do_POST(self):
        if self.path.split("?")[0] not in ("/ceviri/api", "/api"):
            return self._send(404, "not found", "text/plain")
        try:
            n = int(self.headers.get("Content-Length", "0"))
            req = json.loads(self.rfile.read(min(n, 64 * 1024)) or b"{}")
            text, pair = str(req.get("text", ""))[:MAX_CHARS], req.get("pair")
            if pair not in PAIRS:
                return self._json(400, {"error": "bilinmeyen dil yönü / unknown pair"})
            with _lock:  # aynı anda tek çeviri: Pi'yi ve pili yormasın / one at a time
                result = translate(text, pair)
            self._json(200, {"translation": result})
        except Exception as e:  # noqa: BLE001 — hata sayfada görünsün / show the error on the page
            self._json(500, {"error": str(e)})

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    ThreadingHTTPServer((HOST, PORT), Handler).serve_forever()
