#!/usr/bin/env python3
"""Tofu rule test — every text style in the app renders ٠١٢٣٤٥٦٧٨٩ with no tofu.

Two layers, both must pass per style:
  LAYER 1 (definitive, environment-independent): the style's OWN font file must
  contain U+0660-U+0669 (٠١٢٣٤٥٦٧٨٩) in its cmap. A style whose font lacks the
  glyphs is broken even where a browser fallback masks it — the defect only
  shows where the fallback font is absent, which is exactly what the gate's
  reference renders show (sale discount = ♦♦, product count = red ♦).
  LAYER 2 (render): Chrome renders ٠١٢٣٤٥٦٧٨٩ in every style; a canvas check
  asserts no digit renders as .notdef and no two digits render identically.
  (On a machine with Cairo installed, Chrome falls back to Cairo for a broken
  style, so layer 2 passes vacuously there — layer 1 is the decider. Layer 2
  catches tofu where fallback is absent.)

Reads text-styles.json (the app's text styles + the mockup overrides).
Writes tofu-test.html (the render page) and tofu-test.png (the screenshot).
Exit 0 = all styles pass. Exit 1 = any style fails. Prints one line per style.
"""
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
MANIFEST = os.path.join(HERE, "text-styles.json")
RENDER_HTML = os.path.join(HERE, "tofu-test.html")
RENDER_PNG = os.path.join(HERE, "tofu-test.png")
CHROME = os.path.join(HERE, "chrome-extract", "opt", "google", "chrome", "chrome")
DIGITS = "٠١٢٣٤٥٦٧٨٩"
DIGIT_CPS = [ord(d) for d in DIGITS]

CAIRO_DIR = os.path.expanduser("~/.local/share/fonts")
LIB_DIR = "/usr/share/fonts/truetype/liberation"


def font_file(family, weight):
    """Resolve (family, weight) to a font file on this machine."""
    if family == "Cairo":
        # weights 300..900 map to Cairo-<w>.ttf; 500->500, 600->600, 800->800
        w = min(900, max(300, int(round(weight / 100.0)) * 100))
        p = os.path.join(CAIRO_DIR, "Cairo-%d.ttf" % w)
        return p if os.path.exists(p) else None
    if family == "Liberation Sans":
        name = "LiberationSans-Bold.ttf" if weight >= 700 else "LiberationSans-Regular.ttf"
        p = os.path.join(LIB_DIR, name)
        return p if os.path.exists(p) else None
    return None


def cmap_missing(path):
    """Return the list of Eastern Arabic-Indic digits missing from the font's cmap."""
    from fontTools.ttLib import TTFont

    f = TTFont(path)
    cmap = f.getBestCmap()
    return [d for d in DIGITS if ord(d) not in cmap]


def main():
    with open(MANIFEST, encoding="utf-8") as fh:
        manifest = json.load(fh)
    styles = manifest["styles"]

    # --- Layer 1: cmap check (definitive) ---
    rows = []
    for st in styles:
        path = font_file(st["font"], st["weight"])
        if path is None:
            rows.append((st, None, ["FONT FILE NOT FOUND"], None))
            continue
        missing = cmap_missing(path)
        rows.append((st, path, missing, None))

    # --- Layer 2: render ٠١٢٣٤٥٦٧٨٩ in every style, canvas pixel check ---
    # Build the render page: one row per style, each digit in its own span.
    html_rows = []
    for st in styles:
        spans = "".join(
            '<span class="d" data-digit="%s">%s</span>' % (d, d) for d in DIGITS
        )
        html_rows.append(
            '<div class="row" data-style="%s" data-font="%s" data-weight="%d">'
            '<div class="lbl">%s · %s %d · %dsp</div>'
            '<div class="val" style="font-family:\'%s\';font-weight:%d;font-size:%dpx">%s</div>'
            "</div>"
            % (
                st["name"],
                st["font"],
                st["weight"],
                st["name"],
                st["font"],
                st["weight"],
                st["size_sp"],
                st["font"],
                st["weight"],
                max(18, st["size_sp"]),
                spans,
            )
        )
    html = """<!DOCTYPE html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<title>tofu test — ٠١٢٣٤٥٦٧٨٩ in every text style</title>
<style>body{font-family:Cairo,sans-serif;background:#fff;margin:0;padding:16px;direction:rtl}
.row{display:flex;align-items:baseline;gap:14px;border-bottom:1px solid #eee;padding:10px 4px}
.lbl{width:340px;flex:none;font-size:14px;color:#444}
.val{font-size:28px;letter-spacing:2px}
.d{display:inline-block;min-width:30px;text-align:center}</style></head><body>
%s
<pre id="results"></pre>
<script>
const DIGITS = %s;
function glyphPixels(font, ch, size){
  const c = document.createElement('canvas'); c.width = 64; c.height = 64;
  const x = c.getContext('2d'); x.font = font; x.fillStyle = '#000';
  x.fillText(ch, 6, 48);
  return x.getImageData(0,0,64,64).data.join(',');
}
const out = {};
document.querySelectorAll('.row').forEach(row => {
  const style = row.dataset.style, font = row.dataset.font, weight = row.dataset.weight;
  const size = 40;
  const f = weight + ' ' + size + 'px "' + font + '"';
  const px = DIGITS.map(d => glyphPixels(f, d, size));
  const notdef = glyphPixels(f, '\\uE000', size);  // private-use: renders .notdef
  const tofuDigits = [];
  const seen = {};
  DIGITS.forEach((d, i) => {
    if (px[i] === notdef) tofuDigits.push(d + '(=notdef)');
    if (px[i] in seen) tofuDigits.push(d + '(=dup of ' + seen[px[i]] + ')');
    else seen[px[i]] = d;
  });
  out[style] = {tofu: tofuDigits};
});
document.getElementById('results').textContent = JSON.stringify(out);
</script></body></html>
""" % ("\n".join(html_rows), json.dumps(DIGITS))
    with open(RENDER_HTML, "w", encoding="utf-8") as fh:
        fh.write(html)

    render = {}
    if os.path.exists(CHROME):
        # screenshot (visual evidence)
        subprocess.run(
            [
                CHROME,
                "--headless=new",
                "--no-sandbox",
                "--disable-gpu",
                "--user-data-dir=/tmp/chrome-tofu",
                "--window-size=900,900",
                "--screenshot=" + RENDER_PNG,
                "--virtual-time-budget=4000",
                "file://" + RENDER_HTML,
            ],
            capture_output=True,
        )
        # dump-dom to read the canvas check results
        dom = subprocess.run(
            [
                CHROME,
                "--headless=new",
                "--no-sandbox",
                "--disable-gpu",
                "--user-data-dir=/tmp/chrome-tofu",
                "--dump-dom",
                "--virtual-time-budget=4000",
                "file://" + RENDER_HTML,
            ],
            capture_output=True,
            text=True,
        ).stdout
        import re

        m = re.search(r'<pre id="results">([^<]*)</pre>', dom)
        if m:
            try:
                render = json.loads(m.group(1))
            except json.JSONDecodeError:
                render = {}
    else:
        print("WARN: Chrome not found at %s — render layer skipped" % CHROME)

    # --- Report ---
    print("TOFU RULE — every text style renders ٠١٢٣٤٥٦٧٨٩ with no tofu")
    print("digits: %s (U+0660-U+0669)" % DIGITS)
    print("-" * 78)
    failed = 0
    for st, path, missing, _ in rows:
        r = render.get(st["name"], {})
        tofu = r.get("tofu", [])
        cmap_ok = missing == []
        # render layer: tofu only counts where it actually rendered as .notdef/dup.
        # (On this machine Chrome falls back to Cairo, so a broken style can pass
        #  the render layer — the cmap layer is the decider. See docstring.)
        render_ok = tofu == []
        ok = cmap_ok and render_ok
        if not ok:
            failed += 1
        status = "PASS" if ok else "FAIL"
        detail = []
        if not cmap_ok:
            detail.append("cmap missing: %s" % "".join(missing))
        if not render_ok:
            detail.append("render tofu: %s" % ",".join(tofu))
        print(
            "%-4s %-26s %-16s w%-3d  %s"
            % (status, st["name"], st["font"], st["weight"], "; ".join(detail) if detail else "ok")
        )
    print("-" * 78)
    print("styles checked: %d · failed: %d" % (len(rows), failed))
    if render:
        print("render: %s (screenshot, all styles)" % RENDER_PNG)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
