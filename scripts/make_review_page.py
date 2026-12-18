#!/usr/bin/env python3
"""Build a local HTML page to review generated seed items.

    python3 scripts/make_review_page.py data/seed/sample50_gpt-5.5.json
Opens nothing by itself; the page is written next to the JSON file.
Marks and notes are kept in the browser (localStorage); "Copy feedback" copies a summary.
"""
import json
import os
import sys

PAGE = """<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Review seed items</title>
<style>
body{margin:0;font-family:-apple-system,system-ui,sans-serif;background:#FAFAF7;color:#1A1A1A}
main{max-width:760px;margin:0 auto;padding:24px 16px 120px}
h1{font-size:26px;margin:0 0 6px}
.lead{color:#5F5A54;margin:0 0 20px;line-height:1.5}
.card{background:#fff;border:1px solid #E7E3DC;border-radius:16px;padding:18px;margin:0 0 14px}
.card.ok{border-color:#2F6B3A}.card.bad{border-color:#C2410C;background:#FFF8F3}
.top{display:flex;gap:10px;align-items:baseline;flex-wrap:wrap}
.lemma{font-size:22px;font-weight:700}
.badge{font-size:12px;font-weight:700;padding:2px 8px;border-radius:6px;background:#EEEBE5;color:#5F5A54}
.gloss{color:#9A3412;font-weight:600;margin:6px 0 10px}
.meta{font-size:13px;color:#5F5A54}
ul{margin:6px 0 10px;padding-left:20px}li{margin:4px 0;line-height:1.45}
.en{color:#5F5A54}
h3{font-size:13px;text-transform:uppercase;letter-spacing:.05em;color:#5F5A54;margin:12px 0 4px}
.actions{display:flex;gap:8px;align-items:center;margin-top:10px;flex-wrap:wrap}
button{font:inherit;font-weight:600;border-radius:10px;border:1.5px solid #D6D1C9;background:#fff;padding:8px 14px;cursor:pointer;min-height:40px}
button.on.okb{background:#2F6B3A;border-color:#2F6B3A;color:#fff}
button.on.badb{background:#C2410C;border-color:#C2410C;color:#fff}
input[type=text]{flex:1;min-width:200px;font:inherit;padding:8px 10px;border:1px solid #D6D1C9;border-radius:10px}
.skip{opacity:.6}
.bar{position:fixed;left:0;right:0;bottom:0;background:#fff;border-top:1px solid #E7E3DC;padding:12px 16px;display:flex;gap:12px;justify-content:center;align-items:center;flex-wrap:wrap}
.bar button{background:#C2410C;border-color:#C2410C;color:#fff}
textarea{width:100%;height:80px;font:inherit;padding:10px;border:1px solid #D6D1C9;border-radius:10px;box-sizing:border-box}
</style></head><body><main>
<h1>Review seed items</h1>
<p class="lead">Model: <b>__MODEL__</b>. For each item, mark <b>OK</b> or <b>Problem</b> and add a note if something is off: an unnatural sentence, a wrong translation, a wrong level, or an "expression" nobody uses. Your marks are saved in this browser. When done, press <b>Copy feedback</b> and paste it in the chat.</p>
<label for="general" style="font-weight:600">General impressions</label>
<textarea id="general" placeholder="Overall: too easy? too formal? sentences natural?"></textarea>
<div id="list"></div>
</main>
<div class="bar"><span id="count"></span><button id="copy">Copy feedback</button></div>
<script>
const DATA = __DATA__;
const KEY = 'seed-review-' + DATA.model;
const saved = JSON.parse(localStorage.getItem(KEY) || '{}');
const save = () => localStorage.setItem(KEY, JSON.stringify(saved));
const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
const list = document.getElementById('list');
const general = document.getElementById('general');
general.value = saved.__general || '';
general.oninput = () => { saved.__general = general.value; save(); };

DATA.items.forEach((it, i) => {
  const id = String(i);
  const s = saved[id] || (saved[id] = { mark: '', note: '' });
  const card = document.createElement('section');
  card.className = 'card' + (it.skip ? ' skip' : '');
  const ex = it.examples.map((e) => '<li>' + esc(e.dutch) + '<br><span class="en">' + esc(e.english) + '</span></li>').join('');
  const xp = it.expressions.map((e) => '<li><b>' + esc(e.dutch) + '</b> <span class="badge">' + e.cefr + '</span> = ' + esc(e.english) + '<br>' + esc(e.example.dutch) + '<br><span class="en">' + esc(e.example.english) + '</span></li>').join('');
  card.innerHTML =
    '<div class="top"><span class="lemma">' + esc(it.lemma || it.input) + '</span>' +
    (it.skip ? '<span class="badge">SKIPPED</span>' : '<span class="badge">' + it.cefr + '</span><span class="badge">' + it.kind + '</span><span class="badge">usefulness ' + it.usefulness + '/5</span>') +
    '</div><div class="meta">from "' + esc(it.input) + '", frequency rank ' + it.rank + '</div>' +
    (it.skip ? '<p class="meta">' + esc(it.skip_reason) + '</p>' :
      '<div class="gloss">' + esc(it.english) + '</div><h3>Examples</h3><ul>' + ex + '</ul>' +
      (xp ? '<h3>Expressions</h3><ul>' + xp + '</ul>' : '')) +
    '<div class="actions"><button class="okb">OK</button><button class="badb">Problem</button><input type="text" placeholder="Note (optional)"></div>';
  const [okb, badb] = card.querySelectorAll('button');
  const note = card.querySelector('input');
  note.value = s.note;
  const paint = () => {
    card.classList.toggle('ok', s.mark === 'ok'); card.classList.toggle('bad', s.mark === 'bad');
    okb.classList.toggle('on', s.mark === 'ok'); badb.classList.toggle('on', s.mark === 'bad'); count();
  };
  okb.onclick = () => { s.mark = s.mark === 'ok' ? '' : 'ok'; save(); paint(); };
  badb.onclick = () => { s.mark = s.mark === 'bad' ? '' : 'bad'; save(); paint(); };
  note.oninput = () => { s.note = note.value; save(); };
  list.appendChild(card); paint();
});

function count() {
  let ok = 0, bad = 0;
  DATA.items.forEach((_, i) => { const m = (saved[i] || {}).mark; if (m === 'ok') ok++; if (m === 'bad') bad++; });
  document.getElementById('count').textContent = ok + ' OK · ' + bad + ' problems · ' + (DATA.items.length - ok - bad) + ' unmarked';
}

document.getElementById('copy').onclick = async () => {
  const lines = ['Seed review feedback (' + DATA.model + ')', document.getElementById('count').textContent];
  if (saved.__general) lines.push('General: ' + saved.__general);
  DATA.items.forEach((it, i) => {
    const s = saved[i] || {};
    if (s.mark === 'bad' || s.note) lines.push('- ' + (it.lemma || it.input) + ' [' + (s.mark || 'unmarked') + ']' + (s.note ? ': ' + s.note : ''));
  });
  const text = lines.join('\\n');
  try { await navigator.clipboard.writeText(text); alert('Copied. Paste it in the chat.'); }
  catch (e) { prompt('Copy this:', text); }
};
</script></body></html>
"""


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: make_review_page.py <seed json>")
    src = sys.argv[1]
    with open(src, encoding="utf-8") as f:
        data = json.load(f)
    payload = json.dumps(data, ensure_ascii=False).replace("</", "<\\/")
    html = PAGE.replace("__DATA__", payload).replace("__MODEL__", data["model"])
    out = os.path.splitext(src)[0] + "_review.html"
    with open(out, "w", encoding="utf-8") as f:
        f.write(html)
    print(out)


if __name__ == "__main__":
    main()
