"""Build the lab guide (every .md in <src_dir>, in file-name order) into one HTML file.

Usage: python build_book.py <src_dir> <out_html>
Open with ?print=1 to expand every answer (used for PDF output).
"""
import re
import sys
from pathlib import Path

import markdown

src = Path(sys.argv[1])
out = Path(sys.argv[2])

chapters, toc = [], []
for i, f in enumerate(sorted(src.glob("*.md"))):
    text = f.read_text(encoding="utf-8")
    text = text.replace("<details><summary>", "<details markdown=\"1\"><summary>")
    body = markdown.markdown(text, extensions=["tables", "fenced_code", "sane_lists", "md_in_html", "toc"])
    title = re.search(r"^# (.+)$", text, re.M).group(1)
    subs = re.findall(r"^## (.+)$", text, re.M)
    anchor = f"ch{i}"
    sub_items = "".join(f"<li>{s}</li>" for s in subs)
    toc.append(f'<li><a href="#{anchor}">{title}</a><ul>{sub_items}</ul></li>')
    chapters.append(f'<section class="chapter" id="{anchor}">{body}</section>')

css = """
@page { size: A4; margin: 14mm 13mm; }
:root { --ink:#1d2330; --mute:#5b6475; --line:#d9dde5; --accent:#2f6fb5; --soft:#f4f6fa; }
* { box-sizing: border-box; }
body { margin:0; font-family:"Malgun Gothic","Apple SD Gothic Neo",system-ui,sans-serif; color:var(--ink);
       line-height:1.7; font-size:15px; background:#fff; }
nav { position:fixed; top:0; left:0; bottom:0; width:270px; overflow-y:auto; background:var(--soft);
      border-right:1px solid var(--line); padding:18px 14px; font-size:13px; }
nav h2 { font-size:15px; margin:0 0 10px; }
nav ul { list-style:none; padding-left:0; margin:0; }
nav li { margin:6px 0; }
nav li ul { padding-left:12px; color:var(--mute); font-size:12px; }
nav li ul li { margin:2px 0; }
nav a { color:var(--ink); font-weight:bold; text-decoration:none; }
main { margin-left:270px; padding:28px 48px 80px; max-width:1060px; }
.cover { padding:40px 0 10px; border-bottom:3px solid var(--ink); margin-bottom:20px; }
.cover h1 { font-size:30px; margin:0 0 6px; border:none; }
.cover p { color:var(--mute); margin:0; }
h1 { font-size:26px; border-bottom:3px solid var(--ink); padding-bottom:8px; margin-top:10px; }
h2 { font-size:20px; color:#22457a; border-bottom:1px solid var(--line); padding-bottom:4px; margin-top:36px; }
h3 { font-size:17px; color:#2c3e66; margin-top:24px; }
table { border-collapse:collapse; width:100%; font-size:13.5px; margin:12px 0; }
th, td { border:1px solid var(--line); padding:6px 8px; vertical-align:top; }
th { background:#eaf0f8; text-align:left; }
tr:nth-child(even) td { background:#fafbfd; }
code { font-family:Consolas,monospace; font-size:13px; background:#eef1f6; padding:1px 4px; border-radius:3px; }
blockquote { margin:14px 0; padding:8px 14px; background:#fff8e6; border-left:4px solid #e0a100; border-radius:4px; }
blockquote p { margin:4px 0; }
.meta { background:var(--soft); border:1px solid var(--line); border-radius:6px; padding:8px 14px; font-size:14px; }
.meta p { margin:4px 0; }
.summary { background:#eef7f1; border:1px solid #bfe0cb; border-radius:6px; padding:8px 16px; }
.analysis table { font-size:13px; }
p > strong:first-child { color:#1b3d6e; }
details { margin:6px 0 22px; border:1px solid var(--line); border-radius:6px; background:#fbfcfe; }
summary { cursor:pointer; padding:7px 12px; font-weight:bold; color:var(--accent); }
details > div { padding:2px 16px 8px; border-top:1px solid var(--line); }
.chapter { page-break-before: always; }
@media print {
  nav { display:none; }
  main { margin:0; padding:0; max-width:none; }
  body { font-size:12.5px; }
  table { font-size:11.5px; }
  details { break-inside: avoid-page; }
  h2, h3 { break-after: avoid; }
}
@media (max-width: 900px) { nav { display:none; } main { margin-left:0; padding:16px; } }
"""

script = """
<script>
if (location.search.includes('print')) document.querySelectorAll('details').forEach(d => d.open = true);
window.addEventListener('beforeprint', () => document.querySelectorAll('details').forEach(d => d.open = true));
</script>
"""

html = f"""<!DOCTYPE html>
<html lang="ko"><head><meta charset="utf-8">
<title>Santa's Secure Workshop 실습 교재</title><style>{css}</style></head>
<body>
<nav><h2>목차</h2><ul>{''.join(toc)}</ul></nav>
<main>
<div class="cover"><h1>Santa's Secure Workshop 실습 교재</h1>
<p>Docker × Terraform × 보안 · 크리스마스 특별 실습 · 취약 버전과 보안 버전을 직접 비교한다</p></div>
{''.join(chapters)}
</main>{script}
</body></html>"""

out.write_text(html, encoding="utf-8")
print(f"built {len(chapters)} chapters -> {out}")
