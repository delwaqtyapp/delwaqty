#!/usr/bin/env python3
"""Mechanical mockup check — the design team's first CI check.

Renders each HTML mockup in headless Chrome at 320dp/2x, pulls the ACTUAL
rendered output (computed styles + screenshot pixels), and compares it to
the token file (design-system.md §3). Exit code is non-zero (red) on any
failure. This is a RENDER check, never a text/grep check: a color can be
right in the file and wrong on screen (a parent with opacity, a gradient
over it, a theme override winning the cascade) — grep sees none of those.

What it checks per screen:
  A. Computed colors — every computed color/background/border/shadow/
     gradient-stop must resolve to a token (catches cascade overrides).
  B. Pixel inventory — distinct colors in the rendered screenshot (cropped
     to the .phone frame) must be tokens or blends of two tokens
     (gradient / shadow / glass tint). A non-token color covering a real
     area is a FAIL. Small clusters (emoji) are reported, not failed.
  C. Render drift — for each element, the color on screen must match the
     color in the file: solid backgrounds (center pixel vs computed) and
     text (darkest pixel in the rect vs computed color). This is the
     opacity/gradient/overlay detector: if an ancestor's opacity or an
     overlay changes the color, the pixel will not match the computed
     color and the screen FAILS. If this check ever passes a screen that
     has an opacity defect, THE CHECK is wrong and gets fixed, not the
     screen.
  D. Font — the family that ACTUALLY RESOLVED is Cairo, proven from the
     render (document.fonts.check + a width test against generic
     sans-serif), not from the style name.
  E. Four states — on every screen in FETCHING_SCREENS (every screen
     that fetches something from the network: live order/flow data,
     suggestions, settings, or a network action), all four states
     (loading/empty/error/offline) must be DRAWN as panels, not merely
     mentioned in a note. Four on every screen, not four in one screen.
     A screen NOT on the list is static and exempt (checked on tokens,
     font, and overflow only). All 12 are on the list (verified
     2026-12-09: no static screen among the 12).
  F. Overflow at 320dp/2x — no horizontal scroll, nothing laid out
     outside the phone frame, nothing clipped by the phone's overflow.
  G. Deadline rule (screens 08/09) — one source for the deadline: the
     countdown renders from it; when it reaches zero the text and the
     bar change in the same frame (no countdown shown once the deadline
     passed); the bar % matches remaining/total; and in 09 the countdown
     binds to the CURRENT order's shop, not a shop id taken at build time.
  H. Auto-busy 60 minutes (screens 07/12) — DECIDED by the owner:
     60 minutes default, the merchant can change it, the switch is the
     merchant's switch. The check verifies the text says so; text saying
     "needs owner confirmation" is stale and FAILS.
  I. Artifact completeness — the screenshot IS the proof the owner
     sees, not the DOM. The screenshot is captured full-page
     (captureBeyondViewport), and the check FAILS when the image is
     shorter than the page's scrollHeight. A page can be complete
     while the delivered image is cut (7 of 12 on 2026-12-09: the
     offline block was in the DOM but not in the image) — a
     truncated image is a FAIL, not a PASS. If this check ever
     passes a truncated image, THE CHECK is wrong and gets fixed,
     not the screen.
  J. Touch targets — every element the user taps must measure
     >= 48x48 CSS px on the render, BOTH dimensions, not height
     only. On 2026-12-09 the cashier set passed A-I with .back at
     48 tall x 44 wide, because no check measured a target's width;
     the reviewer's independent probe caught it. A target is a
     natively interactive element (button, link, input, ...), an
     element with role=button / onclick / tabindex, or one of the
     team's target classes (controls drawn as SPAN/DIV in the
     mockups: .back/.retry are SPANs, .chip/.step are DIVs). NOT a
     target: .switch (the 58x32 visual inside .switchwrap — the hit
     area is the 48x48 wrapper) and .sign (the 44x44 badge in
     04-item-history, ruled a badge not a target 2026-12-09 15:52 —
     it displays a number, it does nothing). If this check ever
     passes a 48x44 target, THE CHECK is wrong and gets fixed, not
     the screen (same logic as opacity).
  K. Internal IDs / order numbers — nothing internal inside a
     customer/merchant frame: no order numbers, internal IDs, or
     internal field names drawn on screen. Scans the RENDERED text
     (innerText), not the source: a hex color in a <style> block is
     not a leak, but "#1025" drawn on screen is. Each pattern is a
     LABELLED shape, not a bare number: a bare number is a price, a
     quantity, or a date, and the check does not guess which.
     Matched: #<2+ digits> (#1025, #١٠٢٥); ID[:]<digits> (ID: 526);
     order|أوردر #<2+ digits> (order #1025, أوردر #1025);
     snake_case field name + colon (busy_until:); a UUID; an ISO
     datetime (2026-12-09T10:00:00). The label and the number must
     be on the SAME line (a label above a price — "أوردر" over
     "245 ج" — is not an ID), and the order-word pattern REQUIRES
     the #: a bare "order 1025" without # is indistinguishable from
     a price ("أوردر 245 ج"). Deliberately NOT matched: bare
     numbers; "#1" (single digit — a ranking badge); bare
     UPPER_SNAKE_CASE reason codes (MERCHANT_BUSY in 07 — a merchant
     rejection reason, decided 2026-12-09, not an order number or
     internal ID). If this check ever passes a screen that leaks an
     order number, THE CHECK is wrong and gets fixed, not the screen
     (same logic as opacity).

Usage:
  python3 check-mockups.py [mockup_dir] [--report PATH] [--self-test]
  Exit 0 = all screens PASS (render). Exit 1 = any screen FAIL.
"""

import json
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile

CHROME = "google-chrome"
# Viewport: 320dp wide, tall enough to fit the whole phone (content-driven
# height, ~1000-1400px). Height does not affect the 320dp width check.
WIN_W, WIN_H, DSF = 320, 2000, 2

# --- Fetching screens: which mockups fetch from the network. --------------
# The four-states rule (E) applies ONLY to the screens on this list: a
# screen that fetches something from the network (live order/flow data,
# suggestions, settings, or a network action) must draw all four states
# (loading/empty/error/offline). A screen NOT on this list is static —
# fixed content, no fetch, no network action — and is checked on tokens,
# font, and overflow only, not on the four states.
#
# Determined 2026-12-09 by reading all 12 mockups + REVIEW.md +
# design-system.md §7 + BACKEND-NOTE-11.md (owner question 2026-12-09
# 14:30). Verdict: ALL 12 fetch — there is no static screen among the
# 12, so the rule applies to all 12. The list stays explicit anyway:
# if a future screen is static, it is left OFF this list (not given a
# special case in the rule), and the probe cross-check below flags a
# screen that has actions but is not on the list — because then the
# LIST is wrong and gets fixed, not the screen (same logic as opacity).
FETCHING_SCREENS = {
    # Live incoming order (#1025, total, items, distance, cash/paid) +
    # Accept/Reject actions (network).
    "01-accept-grocery.html": "live order + accept/reject",
    # Live second order (#1024) + swap bar + Accept/Reject.
    "02-second-order-bar.html": "live second order + swap + accept/reject",
    # Reject action sends the rejection to the server (live order context).
    "03-reject-grocery.html": "reject action (network)",
    "04-reject-cafe.html": "reject action (network)",
    # Reject + book-a-visit (network).
    "05-reject-home-service.html": "reject + book-a-visit (network)",
    # Sends one-tap messages to the customer via the server.
    "06-quick-messages.html": "send messages (network)",
    # Busy state from the server (busy_until) + "I'm here" / "leave it
    # busy" write busy state.
    "07-busy-auto-on.html": "busy state + wake/leave-busy (network)",
    # Restaurant suggestions fetched (other restaurants in the area) +
    # countdown + cancel.
    "08-customer-restaurant.html": "fetched suggestions + countdown + cancel",
    # Live transfer status + countdown for the current shop + cancel.
    "09-customer-grocery.html": "live transfer + countdown + cancel",
    # Live cancellation data (order #1024, 0 EGP fees) + "try again"
    # re-queries the server for shops + "order something else" starts a
    # new order flow. Looks terminal, but retry is a network re-query.
    "10-no-other-shop.html": "live cancellation + retry re-query + order",
    # Live flow (two shops missed, order cancelled, busy_until note) +
    # retry (re-query) + order something else; the .err panel proves
    # retry can fail when the net drops.
    "11-second-shop-no-response.html": "live flow + retry re-query + order",
    # Settings fetched from the server (restaurant_settings.auto_accept_
    # orders, busy) + switches/chips write settings.
    "12-auto-accept-settings.html": "fetched settings + switches/chips write",
    # Cashier inventory set (2026-12-09) — all six fetch live inventory
    # data and carry network actions, so the four-states rule applies.
    # Live inventory list (84 items) + search + filter chips.
    "01-inventory-dashboard.html": "live inventory + search + filters",
    # Live single-item stock (shelf/stock/total/expiry/sales) + 4 actions.
    "02-item-inventory.html": "live item stock + receive/move/count/edit",
    # Quantity-change sheet: receive/move/count write stock (network).
    "03-quantity-change-sheet.html": "quantity change writes (network)",
    # Live item history (9 moves) + type filter + jump-to-date.
    "04-item-history.html": "live history + filter + jump to date",
    # Live alerts (order-now suggestions + near-expiry) + hide-for-day.
    "05-inventory-alerts.html": "live alerts + hide for day",
    # Live item photos (gallery + reorder/delete/upload) + no-photo list.
    "06-item-photos.html": "live photos + reorder/delete/upload",
    # Batch picker on the transfer screen: live batches (expiry,
    # shelf/stock split) + transfer + write-off (network).
    "07-batch-picker.html": "live batches + transfer + write-off",
    # Unrendered-screens set (2026-12-09) — 5 screens x 3 states
    # (loaded / empty / failed). All fetch live data and carry network
    # actions, so the four-states rule applies.
    # Home: live categories + promo + nearby merchants + search.
    "01-home-loaded.html": "live categories + promo + nearby merchants",
    "02-home-empty.html": "live categories + promo + nearby merchants",
    "03-home-failed.html": "live categories + promo + nearby merchants",
    # Shop page: live menu + offers + reviews + cart bar (network).
    "04-shop-loaded.html": "live menu + offers + reviews + cart",
    "05-shop-empty.html": "live menu + offers + reviews + cart",
    "06-shop-failed.html": "live menu + offers + reviews + cart",
    # Merchant orders: live orders + filter chips + accept/reject/chat.
    "07-merchant-orders-loaded.html": "live orders + accept/reject/chat",
    "08-merchant-orders-empty.html": "live orders + accept/reject/chat",
    "09-merchant-orders-failed.html": "live orders + accept/reject/chat",
    # Register: auth_methods lookup + register submit (network).
    "10-register-loaded.html": "auth lookup + register submit",
    "11-register-empty.html": "auth lookup + register submit",
    "12-register-failed.html": "auth lookup + register submit",
    # Admin overview: live stats + review queue + activity (network).
    "13-admin-loaded.html": "live stats + review queue + activity",
    "14-admin-empty.html": "live stats + review queue + activity",
    "15-admin-failed.html": "live stats + review queue + activity",
}

# --- Tokens: design-system.md §3 (AppColors), verbatim. -------------------
TOKENS = {
    "5B3DF0": "brandPurple", "3B1DB0": "brandPurpleDeep",
    "8B5CF6": "brandViolet", "EDE9FE": "brandLavender",
    "F5F3FF": "brandLavenderSoft", "F5F6F8": "brandSoftGray",
    "A78BFA": "brandGradientEndSoft", "06B6D4": "brandCyan",
    "4057D8": "brandBlue", "D8A84E": "brandGold",
    "FFF3D6": "goldSurfaceStart", "F9DFA8": "goldSurfaceEnd",
    "14B8A6": "brandTeal", "1A1035": "textPrimary",
    "6B7280": "textMuted", "E5E7EB": "borderSubtle",
    "6750A4": "primaryLight", "D0BCFF": "primaryDark",
    "B3261E": "errorLight", "F2B8B5": "errorDark",
    "2E7D32": "successLight", "81C784": "successDark",
    "F57C00": "warningLight", "FFB74D": "warningDark",
    "8A5A00": "warningTextLight", "0288D1": "infoLight",
    "4FC3F7": "infoDark", "1565C0": "linkLight",
    "64B5F6": "linkDark", "FFFBFE": "surfaceLight",
    "1C1B1F": "surfaceDark", "FFC107": "rating",
    "E65100": "merchantFood", "512DA8": "merchantElectronics",
    "AD1457": "merchantFashion", "4E342E": "merchantFurniture",
    "7B1FA2": "orderPreparing", "00897B": "orderReady",
    "C62828": "orderCancelled", "558B2F": "serviceVeg",
    "00838F": "serviceFish", "EF6C00": "serviceBakery",
    "D81B60": "serviceSweets", "0277BD": "serviceMobiles",
    "6D4C41": "serviceCafe", "6241C8": "shadowBrand-base",
    # Pure white is the glass-tint base (rgba(255,255,255,.62/.7/.8) and
    # #fff text on filled buttons). It is within 5 RGB of surfaceLight
    # #FFFBFE and is an explicit allowance, not a token.
    "FFFFFF": "white-glass-base",
}
TOKEN_RGB = {tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)): n
             for h, n in TOKENS.items()}
TOKEN_LIST = list(TOKEN_RGB.keys())

# The reviewer's forbidden set (G2) — must never appear, computed or pixel.
FORBIDDEN = {"7C3AED", "4C1D95", "1F2937", "34D399", "059669", "E11D48",
             "DC2626", "FEF3C7", "FBBF24", "92400E", "FDA4AF"}

TOL_TOKEN = 8      # px/RGB distance allowed to call a color "a token"
TOL_BLEND = 10     # distance allowed to a segment between two tokens
TOL_DRIFT_BG = 12  # solid-background drift tolerance (px)
TOL_DRIFT_TX = 30  # text drift tolerance (min distance to token color)
BG_MATCH_FRAC = 0.30  # fraction of an element's pixels that must match its
#                       # computed background (the rest may be text glyphs)
PIXEL_FAIL_COUNT = 500  # a non-token pixel color covering >= this many
#                       # pixels (in the 2x screenshot) is a FAIL
BAR_TOL_PCT = 5    # countdown bar % tolerance vs remaining/total

# --- Chrome, reinstalled after a VM restart ------------------------------
# /usr/bin is NOT persistent across VM restarts/replacements: Chrome
# disappeared (google-chrome not found) after a restart on 2026-12-09.
# Reinstalled Chrome 159.0.8154.58 from the official Google .deb, and the
# .deb is saved in ~/workspace/zizo-company/ so it is not lost again.
# If the check fails with "chrome not found", reinstall from that .deb
# before debugging the mockups — the failure is environmental, not design.

# --- Cairo, served locally for the check ---------------------------------
# Headless Chrome in this environment has no network (fetch() to
# fonts.googleapis.com / fonts.gstatic.com fails — the shell reaches them
# through the runtime egress proxy, Chrome does not pick it up). The
# mockups load Cairo from Google Fonts, so without a local copy the font
# can never resolve here and check D could never pass. The check therefore
# serves the SAME Cairo files Google Fonts serves (downloaded once via
# curl, verified woff2 magic) from a local dir, injected into the TEMP
# COPY only — the original mockup is never modified. The font is
# identical; only the source differs. If Google Fonts becomes reachable
# from Chrome, the local copy is still harmless (it is the same font).
FONT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fonts")
LOCAL_FONT_CSS = (
    "<style>\n"
    "@font-face{font-family:'Cairo';font-style:normal;"
    "font-weight:200 1000;font-display:swap;"
    "src:url('file://%s/cairo-arabic.woff2') format('woff2');}\n"
    "@font-face{font-family:'Cairo';font-style:normal;"
    "font-weight:200 1000;font-display:swap;"
    "src:url('file://%s/cairo-latin.woff2') format('woff2');}\n"
    "</style>\n" % (FONT_DIR, FONT_DIR)
)
_GOOGLE_FONTS_LINK = re.compile(
    r'<link[^>]*fonts\.googleapis\.com[^>]*>', re.I)


def substitute_local_font(html):
    """Replace the Google Fonts <link> with local @font-face (temp copy)."""
    if _GOOGLE_FONTS_LINK.search(html):
        return _GOOGLE_FONTS_LINK.sub(LOCAL_FONT_CSS, html, count=1)
    return html


def has_letters(text):
    """True if the text has a letter or digit (i.e. it is real text, not
    an emoji/symbol-only run — emoji ignore the CSS text color)."""
    return bool(re.search(r"[A-Za-z0-9\u0600-\u06FF]", text or ""))


def rgb_dist(a, b):
    return math.sqrt(sum((x - y) ** 2 for x, y in zip(a, b)))


def nearest_token(rgb):
    best, bestd = None, 1e9
    for t in TOKEN_LIST:
        d = rgb_dist(rgb, t)
        if d < bestd:
            best, bestd = t, d
    return best, bestd


def on_token_segment(rgb):
    """True if rgb lies on the segment between two tokens (gradient /
    shadow / glass blend), or between a token and black/white (a tint or
    shade — e.g. a token at 40% alpha over white, which is FAR from the
    saturated token but lies on the token<->white segment). The white/black
    segments are checked against ALL tokens, not just the nearest few:
    a light tint is far from its saturated token, so a nearest-only check
    misses it."""
    near = sorted(TOKEN_LIST, key=lambda t: rgb_dist(rgb, t))[:6]
    # (a) tint/shade: white or black <-> every token
    for t in TOKEN_LIST:
        for end in ((255, 255, 255), (0, 0, 0)):
            if _on_segment(rgb, t, end):
                return True, (t, end)
    # (b) gradient: segment between two nearby tokens
    for i, a in enumerate(near):
        for b in near[i + 1:]:
            if _on_segment(rgb, a, b):
                return True, (a, b)
    return False, None


def _on_segment(rgb, a, b):
    ab = [y - x for x, y in zip(a, b)]
    denom = sum(v * v for v in ab)
    if denom == 0:
        return False
    t = sum((rgb[k] - a[k]) * ab[k] for k in range(3)) / denom
    t = max(0.0, min(1.0, t))
    p = tuple(a[k] + t * ab[k] for k in range(3))
    return rgb_dist(rgb, p) <= TOL_BLEND


def parse_colors(s):
    """Extract (rgb, alpha) pairs from a computed-style value."""
    out = []
    for m in re.finditer(r"rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)"
                         r"(?:\s*,\s*([\d.]+))?\s*\)", s or ""):
        rgb = (int(m.group(1)), int(m.group(2)), int(m.group(3)))
        alpha = float(m.group(4)) if m.group(4) is not None else 1.0
        out.append((rgb, alpha))
    for m in re.finditer(r"#([0-9a-fA-F]{6})\b", s or ""):
        h = m.group(1).upper()
        out.append((tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)), 1.0))
    for m in re.finditer(r"#([0-9a-fA-F]{3})\b", s or ""):
        h = m.group(1)
        out.append((tuple(int(c * 2, 16) for c in h), 1.0))
    return out


# --- Probe (runs inside the mockup via CDP, returns the RENDER) ----------
# The probe is evaluated with Runtime.evaluate + awaitPromise, so it can
# wait for the webfont before measuring. It returns a plain object; the
# HTML file itself is never modified (read-only check).
PROBE_EXPR = r"""
(async function(){
  var out = {error:null, computed:[], font:{}, states:{}, overflow:{},
             phone:null, deadline:null, busy60:null, actions:[]};
  try {
    try { await Promise.race([document.fonts.ready,
      new Promise(function(r){ setTimeout(r, 5000); })]); } catch(e){}
    function vis(el){ var r=el.getBoundingClientRect();
      var cs=getComputedStyle(el);
      return r.width>0 && r.height>0 && cs.display!=='none'
        && cs.visibility!=='hidden' && cs.opacity!=='0'; }
    var els = document.querySelectorAll('body *');
    els.forEach(function(el){
      var cs = getComputedStyle(el);
      var r = el.getBoundingClientRect();
      var hasText = false;
      el.childNodes.forEach(function(n){
        if(n.nodeType===3 && n.textContent.trim()) hasText=true; });
      var rec = {tag: el.tagName.toLowerCase(),
        cls: (''+(el.className && el.className.baseVal!==undefined
                 ? el.className.baseVal : (el.className||''))).slice(0,60),
        txt: (el.textContent||'').trim().slice(0,40),
        x: Math.round(r.x*10)/10, y: Math.round(r.y*10)/10,
        w: Math.round(r.width*10)/10, h: Math.round(r.height*10)/10,
        vis: vis(el), hasText: hasText, colors: {}};
      function add(p,v){ if(v && v!=='rgba(0, 0, 0, 0)' && v!=='transparent')
        rec.colors[p]=v; }
      if(hasText) add('color', cs.color);
      add('backgroundColor', cs.backgroundColor);
      if(cs.borderTopWidth!=='0px') add('borderTopColor', cs.borderTopColor);
      if(cs.borderRightWidth!=='0px') add('borderRightColor', cs.borderRightColor);
      if(cs.borderBottomWidth!=='0px') add('borderBottomColor', cs.borderBottomColor);
      if(cs.borderLeftWidth!=='0px') add('borderLeftColor', cs.borderLeftColor);
      if(cs.outlineWidth!=='0px' && cs.outlineStyle!=='none')
        add('outlineColor', cs.outlineColor);
      if(cs.boxShadow!=='none') rec.colors.boxShadow = cs.boxShadow;
      if(cs.textShadow!=='none') rec.colors.textShadow = cs.textShadow;
      if(cs.backgroundImage!=='none')
        rec.colors.backgroundImage = cs.backgroundImage;
      var op = parseFloat(cs.opacity);
      if(op<1) rec.opacity = op;
      if(cs.backdropFilter!=='none') rec.backdropFilter = cs.backdropFilter;
      if(cs.mixBlendMode!=='normal') rec.mixBlendMode = cs.mixBlendMode;
      out.computed.push(rec);
    });
    // Font: what ACTUALLY resolved, from the render.
    var f = {};
    f.bodyFamily = getComputedStyle(document.body).fontFamily;
    f.cairoCheck = document.fonts
      ? document.fonts.check('16px "Cairo"') : false;
    f.faces = [];
    if(document.fonts) document.fonts.forEach(function(x){
      f.faces.push(x.family+' '+x.weight+' '+x.status); });
    var s1 = document.createElement('span');
    s1.style.cssText = 'position:absolute;left:-9999px;top:0;font-size:16px;'
      + 'font-family:"Cairo",sans-serif;white-space:nowrap;';
    // Latin string on purpose: the Arabic glyphs of the system sans-serif
    // fall back to Cairo once it is loaded, which would make an Arabic
    // width test always equal. Latin has glyphs in the system sans, so
    // only a really-resolved Cairo changes the width.
    s1.textContent = 'Cairo 123 Test';
    document.body.appendChild(s1);
    var s2 = document.createElement('span');
    s2.style.cssText = 'position:absolute;left:-9999px;top:0;font-size:16px;'
      + 'font-family:sans-serif;white-space:nowrap;';
    s2.textContent = 'Cairo 123 Test';
    document.body.appendChild(s2);
    f.cairoWidth = s1.offsetWidth; f.sansWidth = s2.offsetWidth;
    f.widthDiffers = s1.offsetWidth !== s2.offsetWidth;
    s1.remove(); s2.remove();
    out.font = f;
    // Four states: panel (class) / block (leaf block whose text IS the
    // state) / mention (the state is only named inside a longer note).
    function stateFind(clsRe, textRe){
      var res = {panel:[], block:[], mention:[]};
      els.forEach(function(el){
        if(!vis(el)) return;
        var cls = ''+(el.className && el.className.baseVal!==undefined
          ? el.className.baseVal : (el.className||''));
        var txt = (el.textContent||'').trim();
        if(clsRe && clsRe.test(cls)){
          res.panel.push({cls:cls.slice(0,40), txt:txt.slice(0,60)}); return; }
        if(textRe && textRe.test(txt)){
          var leaf = el.children.length===0;
          if(leaf && txt.length<90) res.block.push({txt:txt.slice(0,60)});
          else res.mention.push({txt:txt.slice(0,60)});
        }
      });
      return res;
    }
    out.states = {
      error:   stateFind(/err/i, /فشل|حاول تاني/),
      loading: stateFind(/load|shimmer|skeleton|spinner/i,
                         /جار[يي]\s|بيتحم|تحميل|استنى/),
      empty:   stateFind(/empty/i, /^(مفيش|لا يوجد|فاضي|فارغ)/),
      offline: stateFind(/offline/i, /أوفلاين|مفيش نت|انقطع|غير متصل/),
    };
    // Transactional actions (buttons / controls that call the server).
    els.forEach(function(el){
      if(!vis(el)) return;
      var tag = el.tagName.toLowerCase();
      var cls = ''+(el.className||'');
      var txt = (el.textContent||'').trim();
      if(tag==='button' || /btn|retry|switch|chip/.test(cls)
         || /^(اقبل|ارفض|ابعت|احجز|صحّي|سيبه|بدّل|اطلب من ده|شيل)/
            .test(txt)){
        if(txt) out.actions.push({tag:tag, cls:cls.slice(0,30),
                                  txt:txt.slice(0,40)});
      }
    });
    // Overflow at 320dp.
    var ov = {docScrollW: document.documentElement.scrollWidth,
              docScrollH: document.documentElement.scrollHeight,
              bodyScrollH: document.body ? document.body.scrollHeight : 0,
              winW: window.innerWidth,
              winH: window.innerHeight,
              pageH: Math.max(document.documentElement.scrollHeight,
                              document.body
                                ? document.body.scrollHeight : 0),
              hasHScroll: document.documentElement.scrollWidth
                          > window.innerWidth + 1,
              outsidePhone: [], phoneClipped: false, clippedBy: []};
    var phone = document.querySelector('.phone');
    if(phone){
      var pr = phone.getBoundingClientRect();
      out.phone = {x:pr.x, y:pr.y, w:pr.width, h:pr.height,
                   scrollW: phone.scrollWidth, clientW: phone.clientWidth};
      ov.phoneClipped = phone.scrollWidth > phone.clientWidth + 1;
      // Which descendant is wider than its own box (text cut off inside
      // a clipped container)? The phone's overflow:hidden hides it, so
      // the element's rect can look fine while its scrollWidth is not.
      phone.querySelectorAll('*').forEach(function(el){
        if(el.scrollWidth > el.clientWidth + 1){
          ov.clippedBy.push({tag:el.tagName.toLowerCase(),
            cls:(''+(el.className||'')).slice(0,30),
            txt:(el.textContent||'').trim().slice(0,40),
            sw: el.scrollWidth, cw: el.clientWidth});
        }
      });
      els.forEach(function(el){
        var r = el.getBoundingClientRect();
        if(r.width===0||r.height===0||!vis(el)) return;
        if(r.right > pr.x + pr.width + 1)
          ov.outsidePhone.push({tag:el.tagName.toLowerCase(),
            cls:(''+(el.className||'')).slice(0,30),
            txt:(el.textContent||'').trim().slice(0,40),
            right: Math.round(r.right*10)/10});
      });
    }
    out.overflow = ov;
    // J. Touch targets: every element the user taps, measured on the
    // render in BOTH dimensions. See the module docstring (J) for
    // what counts as a target and what does not (.switch inner
    // visual and .sign badge are NOT targets).
    var targets = [];
    var tsel = 'button, a[href], input, select, textarea,'
      + '[role="button"], [onclick], [tabindex], .back, .act, .btn,'
      + ' .chip, .step, .retry, .scan, .go, .hide, .mini, .kill,'
      + ' .brow, .link, .switchwrap';
    document.querySelectorAll(tsel).forEach(function(el){
      if(!vis(el)) return;
      var r = el.getBoundingClientRect();
      if(r.width===0 || r.height===0) return;
      if(out.phone){
        var ph = out.phone;
        if(r.left < ph.x-1 || r.right > ph.x+ph.w+1 ||
           r.top < ph.y-1 || r.bottom > ph.y+ph.h+1) return;
      }
      var tcls = ''+(el.className && el.className.baseVal!==undefined
        ? el.className.baseVal : (el.className||''));
      targets.push({tag: el.tagName.toLowerCase(),
                    cls: tcls.slice(0,40),
                    txt: (el.textContent||'').trim().slice(0,30),
                    w: Math.round(r.width*10)/10,
                    h: Math.round(r.height*10)/10});
    });
    out.targets = targets;
    // Emoji glyph boxes (precise): emoji legitimately use non-token
    // colors, so the pixel check must ignore the pixels of an emoji
    // glyph (expanded 2px for its anti-aliasing fringe). The Range API
    // gives the glyph's own box, not its whole element's rect.
    out.emojiBoxes = [];
    try {
      var EMOJI_RE = /[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}\u{FE0F}\u{2190}-\u{21FF}\u{2300}-\u{23FF}]/gu;
      var walker = document.createTreeWalker(document.body,
        NodeFilter.SHOW_TEXT);
      var node;
      while ((node = walker.nextNode())) {
        var text = node.textContent;
        var m;
        EMOJI_RE.lastIndex = 0;
        while ((m = EMOJI_RE.exec(text)) !== null) {
          var range = document.createRange();
          range.setStart(node, m.index);
          range.setEnd(node, m.index + m[0].length);
          var r = range.getBoundingClientRect();
          if (r.width > 0 && r.height > 0)
            out.emojiBoxes.push({x: r.x, y: r.y, w: r.width, h: r.height});
        }
      }
    } catch (e) { /* emoji boxes are best-effort */ }
    // Deadline rule: one source; countdown renders from it; at zero the
    // text and the bar change in the same frame.
    var bodyText = document.body.innerText || '';
    var dl = {countdowns:[], barPct:null, totalSecs:null, totalSrc:null,
              capShop:null, passedText:false, curShop:null, missedShop:null};
    var numEl = document.querySelector('.num');
    document.querySelectorAll('.num').forEach(function(el){
      var t=(el.textContent||'').trim();
      var mm = t.match(/^([0-9]{1,2}):([0-9]{2})$/);
      if(mm) dl.countdowns.push({text:t, secs:(+mm[1])*60+(+mm[2])});
    });
    var bar = document.querySelector('.bar');
    var fill = document.querySelector('.bar i');
    if(bar && fill){
      var bw = bar.getBoundingClientRect().width;
      var fw = fill.getBoundingClientRect().width;
      if(bw>0) dl.barPct = Math.round(fw/bw*1000)/10;
    }
    if(/دقيقتين/.test(bodyText)){ dl.totalSecs=120; dl.totalSrc='دقيقتين'; }
    else if(/5 دقايق/.test(bodyText)){ dl.totalSecs=300; dl.totalSrc='5 دقايق'; }
    var cm = bodyText.match(/بنستنى رد ([^—\n]+?) —/);
    if(cm) dl.capShop = cm[1].trim();
    // "Deadline passed" is scoped to the COUNTDOWN's own card, not the
    // whole screen: screen 09 mentions that the FIRST shop (النور)
    // missed its deadline in the flow steps, while the live countdown
    // is for the CURRENT shop (السلام). A global match would falsely
    // claim the live countdown contradicts itself.
    if(numEl){
      var card = numEl.closest('.card') || numEl.parentElement;
      var cardText = card ? (card.innerText || '') : '';
      dl.passedText = /خلصت|مردش في المهلة/.test(cardText);
    } else {
      dl.passedText = /خلصت|فاتت المهلة|مردش في المهلة/.test(bodyText);
    }
    var nx = document.querySelector('.step.next .tx');
    if(nx) dl.curShop = (nx.textContent||'').split('—')[0].trim();
    var dn = document.querySelector('.step.done .tx');
    if(dn) dl.missedShop = (dn.textContent||'').split('—')[0].trim();
    out.deadline = dl;
    // Auto-busy 60 min: DECIDED by the owner (default, merchant can
    // change it, the switch is the merchant's). Stale text fails.
    // NOTE: no \b after an Arabic word — JS \b is ASCII-only, so it
    // never matches after an Arabic letter and would always fail.
    out.busy60 = {
      has60: /60\s*(دقيقة|د)(?![\u0600-\u06FF])/.test(bodyText),
      saysOwnerDecision: /قرار المالك/.test(bodyText),
      saysMerchantCanChange: /(التاجر يقدر يغي|تقدر تغي)/.test(bodyText),
      saysMerchantSwitch: /المفتاح مفتاح التاجر/.test(bodyText),
      saysNeedsConfirmation: /محتاجة تأكيد المالك|محتاج تأكيد المالك/
        .test(bodyText),
    };
    // K. internal IDs / order numbers — nothing internal inside a
    // customer/merchant frame. Scans the RENDERED text (innerText),
    // not the source: a hex color in a <style> block is not a leak,
    // but "#1025" drawn on screen is. Each pattern is a LABELLED
    // shape, not a bare number — a bare number is a price, a
    // quantity, or a date, and the check does not guess which.
    // Matched: #<2+ digits>; ID[:]<digits>; order|أوردر #<2+ digits>;
    // snake_case field + colon; a UUID; an ISO datetime.
    // The label and the number must be on the SAME line ([ \t] only,
    // never \n): a label above a price ("أوردر" over "245 ج" in 07)
    // is not an ID. The order-word pattern REQUIRES the #: a bare
    // "order 1025" without # is indistinguishable from a price.
    // NOT matched: bare numbers; "#1" (single digit); bare
    // UPPER_SNAKE_CASE reason codes (MERCHANT_BUSY in 07).
    var INTERNAL_ID_RES = [
      /#[ \t]*[0-9\u0660-\u0669]{2,}/,
      /\bID[ \t]*:?[ \t]*[0-9\u0660-\u0669]+/i,
      /(?:order|أوردر)[ \t]*#[ \t]*[0-9\u0660-\u0669]{2,}/i,
      /[a-z][a-z0-9]*_[a-z0-9_]+[ \t]*:/,
      /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i,
      /\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2})?/
    ];
    out.internalIds = [];
    INTERNAL_ID_RES.forEach(function(re){
      var m = bodyText.match(re);
      if (m) out.internalIds.push(m[0]);
    });
  } catch(e){ out.error = String(e && e.stack || e); }
  return out;
})()
"""


# --- CDP runner: a TRUE 320dp viewport (media queries fire) ------------
# Chrome's headless --window-size clamps the layout viewport to 500px,
# which is wider than 320dp and does NOT fire @media (max-width:360px).
# So the viewport is set through the DevTools Protocol instead:
# Emulation.setDeviceMetricsOverride width=320, DSF=2. The screenshot is
# then a true 640px-wide render of the 320dp layout.
import base64
import time
import urllib.request

import websocket


class ChromeCDP:
    def __init__(self, port=9222):
        self.port = port
        self.proc = None
        self.ws = None
        self.msg_id = 0

    def start(self):
        self.proc = subprocess.Popen(
            [CHROME, "--headless=new", "--disable-gpu", "--no-sandbox",
             "--hide-scrollbars",
             "--remote-debugging-port=%d" % self.port,
             "--window-size=800,600", "about:blank"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for _ in range(50):
            try:
                with urllib.request.urlopen(
                        "http://127.0.0.1:%d/json/version" % self.port,
                        timeout=1) as r:
                    json.load(r)
                break
            except Exception:
                time.sleep(0.2)
        else:
            raise RuntimeError("chrome devtools endpoint did not come up")
        with urllib.request.urlopen("http://127.0.0.1:%d/json" % self.port,
                                    timeout=5) as r:
            targets = json.load(r)
        page = next(t for t in targets if t["type"] == "page")
        self.ws = websocket.create_connection(
            page["webSocketDebuggerUrl"], timeout=60)

    def call(self, method, params=None):
        self.msg_id += 1
        mid = self.msg_id
        self.ws.send(json.dumps({"id": mid, "method": method,
                                 "params": params or {}}))
        while True:
            msg = json.loads(self.ws.recv())
            if msg.get("id") == mid:
                if "error" in msg:
                    raise RuntimeError("CDP %s: %s" % (method, msg["error"]))
                return msg.get("result", {})

    def render(self, html_path, shot_path):
        """Navigate, probe the render, screenshot the FULL page.

        Returns the probe dict. The screenshot is captured with
        captureBeyondViewport, so it covers the whole page
        (scrollHeight), not just the 2000px viewport: the delivered
        image is the artifact the owner approves, and a viewport-only
        shot cut the offline block at the bottom of 7 of 12 screens
        on 2026-12-09 while the DOM was complete. The image's pixel
        height is recorded on the probe (shotHpx) so rule I can FAIL
        a screen whose image is shorter than its page.
        """
        self.call("Page.enable")
        self.call("Emulation.setDeviceMetricsOverride",
                  {"width": WIN_W, "height": WIN_H,
                   "deviceScaleFactor": DSF, "mobile": True})
        self.call("Page.navigate", {"url": "file://" + html_path})
        time.sleep(2.5)  # page + webfont load
        res = self.call("Runtime.evaluate",
                        {"expression": PROBE_EXPR, "awaitPromise": True,
                         "returnByValue": True, "timeout": 25000})
        probe = res.get("result", {}).get("value")
        if not isinstance(probe, dict):
            raise RuntimeError("probe did not return an object: %r" % (res,))
        shot = self.call("Page.captureScreenshot",
                         {"format": "png", "captureBeyondViewport": True})
        with open(shot_path, "wb") as f:
            f.write(base64.b64decode(shot["data"]))
        try:
            from PIL import Image
            with Image.open(shot_path) as im:
                probe["shotHpx"] = im.height
                probe["shotWpx"] = im.width
        except Exception:
            probe["shotHpx"] = None
            probe["shotWpx"] = None
        return probe

    def stop(self):
        try:
            if self.ws:
                self.ws.close()
        except Exception:
            pass
        try:
            if self.proc:
                self.proc.terminate()
                self.proc.wait(timeout=10)
        except Exception:
            try:
                self.proc.kill()
            except Exception:
                pass


def check_screen(name, html_path, tmpdir, cdp):
    """Render one mockup and run checks A-K. Returns a result dict."""
    res = {"screen": name, "fail": [], "info": {}, "verdict": "PASS"}
    # Work on a TEMP COPY with Cairo served locally (the original is never
    # modified — read-only check). See LOCAL_FONT_CSS above for why.
    work = os.path.join(tmpdir, os.path.basename(html_path))
    with open(html_path, encoding="utf-8") as f:
        src = f.read()
    with open(work, "w", encoding="utf-8") as f:
        f.write(substitute_local_font(src))
    shot = os.path.join(tmpdir, os.path.basename(html_path) + ".png")
    try:
        probe = cdp.render(os.path.abspath(work), shot)
    except Exception as e:
        res["fail"].append("chrome run failed: %s" % e)
        res["verdict"] = "FAIL"
        return res
    if probe.get("error"):
        res["fail"].append("probe error: %s" % probe["error"])
        res["verdict"] = "FAIL"
        return res
    if not os.path.exists(shot):
        res["fail"].append("no screenshot produced")
        res["verdict"] = "FAIL"
        return res
    res["shot"] = shot
    return evaluate(name, probe, shot, res)


def check_computed_colors(probe):
    """A: every computed color must be a token (or a token with alpha)."""
    bad = []
    for rec in probe.get("computed", []):
        if not rec.get("vis"):
            continue
        for prop, val in rec.get("colors", {}).items():
            # An emoji-only run ignores the CSS text color, so a missing
            # color on it is not a defect (the bell renders in color
            # regardless). Real text is still checked.
            if prop == "color" and not has_letters(rec.get("txt", "")):
                continue
            for rgb, alpha in parse_colors(val):
                hexv = "%02X%02X%02X" % rgb
                if hexv in FORBIDDEN:
                    bad.append({"el": "%s.%s %r" % (rec["tag"], rec["cls"],
                                                    rec["txt"][:25]),
                                "prop": prop, "value": val,
                                "why": "forbidden color %s" % hexv})
                    continue
                _, d = nearest_token(rgb)
                if d > TOL_TOKEN:
                    bad.append({"el": "%s.%s %r" % (rec["tag"], rec["cls"],
                                                    rec["txt"][:25]),
                                "prop": prop, "value": val,
                                "why": "not a token (nearest %s, dist %.1f)"
                                       % (TOKEN_RGB.get(nearest_token(rgb)[0],
                                                        "?"), d)})
    return bad


def check_pixels(shot_path, phone, emoji_boxes=None):
    """B: distinct rendered pixel colors must be tokens or token blends.
    Emoji glyph pixels are ignored (their precise boxes come from the
    probe): emoji legitimately use non-token colors. Returns (offending,
    masked_px)."""
    from PIL import Image, ImageDraw
    im = Image.open(shot_path).convert("RGB")
    if phone:
        x0 = max(0, int(phone["x"] * DSF))
        y0 = max(0, int(phone["y"] * DSF))
        x1 = min(im.width, int((phone["x"] + phone["w"]) * DSF))
        y1 = min(im.height, int((phone["y"] + phone["h"]) * DSF))
        im = im.crop((x0, y0, x1, y1))
        ox, oy = x0, y0
    else:
        ox, oy = 0, 0
    masked_px = 0
    if emoji_boxes:
        draw = ImageDraw.Draw(im)
        for b in emoji_boxes:
            x0b = max(0, int((b["x"] - 2) * DSF) - ox)
            y0b = max(0, int((b["y"] - 2) * DSF) - oy)
            x1b = min(im.width, int((b["x"] + b["w"] + 2) * DSF) - ox)
            y1b = min(im.height, int((b["y"] + b["h"] + 2) * DSF) - oy)
            if x1b > x0b and y1b > y0b:
                masked_px += (x1b - x0b) * (y1b - y0b)
                draw.rectangle([x0b, y0b, x1b, y1b], fill=(255, 255, 255))
    colors = im.getcolors(maxcolors=500000)
    if colors is None:  # too many distinct colors: quantize first
        q = im.quantize(colors=2048, method=Image.Quantize.MEDIANCUT)
        colors = q.convert("RGB").getcolors(maxcolors=500000) or []
    offending = []
    for count, rgb in colors:
        if count < 3:
            continue
        _, d = nearest_token(rgb)
        if d <= TOL_TOKEN:
            continue
        ok, _ = on_token_segment(rgb)
        if ok:
            continue
        hexv = "%02X%02X%02X" % rgb
        offending.append({"rgb": rgb, "hex": hexv, "count": count,
                          "forbidden": hexv in FORBIDDEN})
    return offending, masked_px


def sample_pixel(im, css_x, css_y):
    """Median color of a 3x3 block at a CSS coordinate (2x screenshot)."""
    px, py = int(css_x * DSF), int(css_y * DSF)
    vals = []
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            x, y = px + dx, py + dy
            if 0 <= x < im.width and 0 <= y < im.height:
                vals.append(im.getpixel((x, y)))
    if not vals:
        return None
    vals.sort()
    return vals[len(vals) // 2]


def sample_pixel_raw(im, css_x, css_y):
    """Single pixel at a CSS coordinate (2x screenshot). Used for text
    drift: a glyph stroke is 1-2px wide, and a 3x3 median dilutes it with
    background. The raw pixel finds the stroke core."""
    px, py = int(css_x * DSF), int(css_y * DSF)
    if 0 <= px < im.width and 0 <= py < im.height:
        return im.getpixel((px, py))
    return None


def check_drift(probe, shot_path):
    """C: the color on screen must match the color in the file."""
    from PIL import Image
    im = Image.open(shot_path).convert("RGB")
    drifts = []
    for rec in probe.get("computed", []):
        if not rec.get("vis"):
            continue
        w, h = rec.get("w", 0), rec.get("h", 0)
        if w < 10 or h < 10:
            continue
        cx, cy = rec["x"] + w / 2, rec["y"] + h / 2
        if cy > WIN_H - 2:
            continue  # below the rendered viewport: not pixel-verified
        colors = rec.get("colors", {})
        # Solid background: a fraction of the element's pixels must match
        # the computed color. (Not the center pixel — that lands on the
        # text glyphs of a button. Not a majority either — text glyphs
        # legitimately cover part of the rect. An opacity/overlay defect
        # changes ALL of the background, so the match fraction collapses.)
        bg = colors.get("backgroundColor")
        if bg:
            for rgb, alpha in parse_colors(bg):
                if alpha >= 0.95:
                    total, match = 0, 0
                    step = 3
                    for yy in range(int(rec["y"]) + 1,
                                   int(rec["y"] + h) - 1, step):
                        if yy > WIN_H - 2:
                            break
                        for xx in range(int(rec["x"]) + 1,
                                       int(rec["x"] + w) - 1, step):
                            got = sample_pixel(im, xx, yy)
                            if got:
                                total += 1
                                if rgb_dist(got, rgb) <= TOL_DRIFT_BG:
                                    match += 1
                    if total and match / total < BG_MATCH_FRAC:
                        drifts.append({
                            "el": "%s.%s %r" % (rec["tag"], rec["cls"],
                                                rec["txt"][:25]),
                            "kind": "background",
                            "computed": "#%02X%02X%02X" % rgb,
                            "matched_frac": round(match / total, 2),
                            "hint": "background does not render as computed"
                                    " — opacity/overlay/gradient?"})
        # Text: some pixel in the rect must be close to the computed color.
        # (Skipped for emoji-only runs — emoji ignore the text color.)
        # Step 1px, raw pixel: a glyph stroke is 1-2px wide and a 3x3
        # median would dilute it with background.
        if rec.get("hasText") and "color" in colors \
                and has_letters(rec.get("txt", "")):
            if rec["y"] > WIN_H - 2:
                continue  # below the rendered viewport: not pixel-verified
            for rgb, alpha in parse_colors(colors["color"]):
                if alpha < 0.95:
                    continue
                best = 1e9
                for yy in range(int(rec["y"]) + 1,
                               int(rec["y"] + h) - 1):
                    for xx in range(int(rec["x"]) + 1,
                                   int(rec["x"] + w) - 1):
                        got = sample_pixel_raw(im, xx, yy)
                        if got:
                            best = min(best, rgb_dist(got, rgb))
                if best > TOL_DRIFT_TX:
                    drifts.append({
                        "el": "%s.%s %r" % (rec["tag"], rec["cls"],
                                            rec["txt"][:25]),
                        "kind": "text",
                        "computed": "#%02X%02X%02X" % rgb,
                        "closest_rendered_dist": round(best, 1),
                        "hint": "text never renders in its token color — "
                                "opacity/overlay ancestor?"})
    return drifts


def evaluate(name, probe, shot, res):
    """Run checks A-J on a rendered probe + screenshot. Returns res."""

    # A. computed colors
    bad = check_computed_colors(probe)
    res["info"]["computed_violations"] = bad
    if bad:
        res["fail"].append("A: %d non-token computed color(s)" % len(bad))

    # B. pixel inventory (emoji glyph pixels masked out — see check_pixels)
    try:
        off, masked_px = check_pixels(shot, probe.get("phone"),
                                      probe.get("emojiBoxes"))
    except Exception as e:
        off, masked_px = [], 0
        res["fail"].append("B: pixel inventory failed: %s" % e)
    res["info"]["pixel_offenders"] = off
    res["info"]["pixel_masked_emoji_px"] = masked_px
    big = [o for o in off if o["count"] >= PIXEL_FAIL_COUNT]
    if big:
        res["fail"].append("B: %d non-token pixel color(s) covering >= %d px"
                           % (len(big), PIXEL_FAIL_COUNT))
    small = [o for o in off if o["count"] < PIXEL_FAIL_COUNT]
    res["info"]["pixel_small_clusters"] = small

    # C. render drift
    try:
        drifts = check_drift(probe, shot)
    except Exception as e:
        drifts = []
        res["fail"].append("C: drift check failed: %s" % e)
    res["info"]["drifts"] = drifts
    if drifts:
        res["fail"].append("C: %d render drift(s) — color on screen != "
                           "color in file" % len(drifts))

    # D. font
    font = probe.get("font", {})
    res["info"]["font"] = font
    if not font.get("cairoCheck"):
        res["fail"].append("D: Cairo NOT loaded (document.fonts.check false)")
    if "Cairo" not in (font.get("bodyFamily") or ""):
        res["fail"].append("D: body font-family does not contain Cairo: %r"
                           % font.get("bodyFamily"))
    if not font.get("widthDiffers"):
        res["fail"].append("D: Cairo width == sans-serif width — the family "
                           "that resolved is NOT Cairo (fallback rendering)")

    # E. four states
    states = probe.get("states", {})
    actions = probe.get("actions", [])
    res["info"]["actions"] = len(actions)
    res["info"]["states"] = {k: {"panel": len(v.get("panel", [])),
                                 "block": len(v.get("block", [])),
                                 "mention": len(v.get("mention", []))}
                             for k, v in states.items()}
    # E applies ONLY to screens on FETCHING_SCREENS. The list is the
    # authority, not the probe: a screen that fetches is on the list
    # even if the probe finds no action (e.g. read-only live data).
    fetching = name in FETCHING_SCREENS
    res["info"]["network_fetching"] = fetching
    res["info"]["fetching_reason"] = FETCHING_SCREENS.get(name, "")
    if not fetching and len(actions) > 0:
        # The list is wrong (the screen does fetch) — fix the LIST,
        # not the screen. Same logic as the opacity rule.
        res["fail"].append("E: screen not in FETCHING_SCREENS but probe "
                           "found %d transactional action(s) — the list "
                           "is wrong, fix the list" % len(actions))
        res["info"]["states_note"] = ("list mismatch — probe found actions "
                                      "on a screen not in FETCHING_SCREENS")
    elif fetching:
        missing = []
        for st in ("loading", "empty", "error", "offline"):
            s = states.get(st, {})
            if not s.get("panel") and not s.get("block"):
                missing.append(st)
        if missing:
            res["fail"].append("E: four states missing (drawn): %s"
                               % ", ".join(missing))
    else:
        res["info"]["states_note"] = ("static screen — no network fetch, "
                                      "four-state rule waived; checked on "
                                      "tokens, font, overflow only")

    # F. overflow at 320dp
    ov = probe.get("overflow", {})
    res["info"]["overflow"] = ov
    if ov.get("hasHScroll"):
        res["fail"].append("F: horizontal scroll at 320dp (docScrollW=%s)"
                           % ov.get("docScrollW"))
    if ov.get("outsidePhone"):
        res["fail"].append("F: %d element(s) laid out outside the phone "
                           "frame" % len(ov["outsidePhone"]))
    if ov.get("phoneClipped"):
        clip = ov.get("clippedBy", [])[:3]
        res["fail"].append("F: content clipped by the phone's overflow "
                           "(%s)" % "; ".join(
                               "%s.%s %r sw=%s cw=%s" % (
                                   c["tag"], c["cls"], c["txt"][:25],
                                   c["sw"], c["cw"]) for c in clip))

    # G. deadline rule
    dl = probe.get("deadline", {})
    res["info"]["deadline"] = dl
    if dl.get("countdowns"):
        if dl.get("passedText"):
            res["fail"].append("G: countdown shown while the text says the "
                               "deadline passed")
        if dl.get("totalSecs"):
            for cd in dl["countdowns"]:
                expect = round(cd["secs"] / dl["totalSecs"] * 100, 1)
                if dl.get("barPct") is not None and \
                        abs(dl["barPct"] - expect) > BAR_TOL_PCT:
                    res["fail"].append(
                        "G: bar %.1f%% != remaining/total %.1f%% "
                        "(%s of %s)" % (dl["barPct"], expect, cd["text"],
                                        dl.get("totalSrc")))
        else:
            res["fail"].append("G: countdown present but the total is not "
                               "stated on the screen — the bar is "
                               "unverifiable")
        if dl.get("capShop") and dl.get("curShop"):
            if dl["capShop"] != dl["curShop"]:
                res["fail"].append("G: countdown names %r, but the current "
                                   "shop is %r" % (dl["capShop"],
                                                   dl["curShop"]))
        if dl.get("capShop") and dl.get("missedShop") and \
                dl["capShop"] == dl["missedShop"]:
            res["fail"].append("G: countdown bound to the MISSED shop %r, "
                               "not the current shop"
                               % dl["capShop"])
    else:
        if dl.get("passedText") and dl.get("barPct"):
            res["fail"].append("G: deadline passed but a bar (%.1f%%) is "
                               "still shown" % dl["barPct"])

    # H. auto-busy 60 min (decided — verify the text says so)
    b60 = probe.get("busy60", {})
    res["info"]["busy60"] = b60
    if b60.get("saysNeedsConfirmation"):
        res["fail"].append("H: text still says the 60 minutes need owner "
                           "confirmation — decided, stale text")
    # H applies ONLY to the two incoming-order auto-busy screens, by
    # exact name — a "07-"/"12-" prefix collided with the cashier
    # set's 07-batch-picker.html (2026-12-09).
    if name in ("07-busy-auto-on.html", "12-auto-accept-settings.html"):
        if not b60.get("has60"):
            res["fail"].append("H: the 60-minute default is not shown")
        if not b60.get("saysOwnerDecision"):
            res["fail"].append("H: the 60 minutes are not attributed to the "
                               "owner's decision")
        if not b60.get("saysMerchantCanChange"):
            res["fail"].append("H: the text does not say the merchant can "
                               "change the 60 minutes")
        if not b60.get("saysMerchantSwitch"):
            res["fail"].append("H: the text does not say the switch is the "
                               "merchant's switch")

    # I. artifact completeness — the IMAGE is the proof the owner
    # sees, not the DOM. The page can be complete while the delivered
    # image is cut: on 2026-12-09 the user read the 12 delivered
    # images one by one and found 7 (01, 02, 05, 07, 08, 11, 12) end
    # before the offline block is drawn completely — the offline
    # block was in the DOM (rule E passed) but not in the image.
    # FAIL when the screenshot is shorter than the page's
    # scrollHeight. A truncated image is a FAIL, not a PASS. If this
    # check ever passes a truncated image, THE CHECK is wrong and
    # gets fixed, not the screen (same logic as opacity).
    ov_i = probe.get("overflow", {})
    page_h = ov_i.get("pageH")
    shot_h = probe.get("shotHpx")
    res["info"]["shot_h_px"] = shot_h
    res["info"]["page_h_css"] = page_h
    if page_h and shot_h is not None:
        expect_h = page_h * DSF
        if shot_h < expect_h - 2:
            res["fail"].append(
                "I: screenshot is %d px tall but the page is %d CSS px "
                "(expect %d px at DSF %d) — the image is cut, the "
                "artifact is incomplete" % (shot_h, page_h, expect_h, DSF))
    elif page_h and shot_h is None:
        res["fail"].append("I: screenshot height could not be read — "
                           "the artifact is unverified")

    # J. touch targets — every element the user taps must measure
    # >= 48x48 CSS px on the render, BOTH dimensions. The 15:36 EET
    # cashier run passed A-I with .back at 48 tall x 44 wide because
    # no check measured a target's width; the reviewer's independent
    # probe caught it. If this check ever passes a 48x44 target, THE
    # CHECK is wrong and gets fixed, not the screen (same logic as
    # opacity).
    targets = probe.get("targets", [])
    small = [t for t in targets
             if t.get("w", 0) < 48 or t.get("h", 0) < 48]
    res["info"]["targets"] = {"count": len(targets), "undersized": small}
    for t in small:
        dims = []
        if t.get("w", 0) < 48:
            dims.append("width %.1f" % t["w"])
        if t.get("h", 0) < 48:
            dims.append("height %.1f" % t["h"])
        res["fail"].append(
            "J: %s.%s %r renders %.1f wide x %.1f tall — %s < 48dp" % (
                t["tag"], t["cls"], t["txt"][:25], t["w"], t["h"],
                ", ".join(dims)))

    # K. internal IDs / order numbers — nothing internal inside a
    # customer/merchant frame. The probe scans the RENDERED text
    # (innerText), so a hex color in a <style> block is not a leak
    # but "#1025" drawn on screen is. Each pattern is a labelled
    # shape, not a bare number: a bare number is a price, a quantity,
    # or a date, and the check does not guess which. The label and
    # the number must be on the same line, and the order-word
    # pattern requires the #: a bare "order 1025" without # is
    # indistinguishable from a price ("أوردر 245 ج"). If this check
    # ever passes a screen that leaks an order number, THE CHECK is
    # wrong and gets fixed, not the screen (same logic as opacity).
    # Deliberately NOT matched: bare numbers; "#1" (single digit —
    # a ranking badge); bare UPPER_SNAKE_CASE reason codes
    # (MERCHANT_BUSY in 07 — a merchant rejection reason, decided
    # 2026-12-09, not an order number or internal ID).
    leaked = probe.get("internalIds", [])
    res["info"]["internal_ids"] = leaked
    for hit in leaked:
        res["fail"].append(
            "K: internal ID / order number on screen: %r" % hit)

    if res["fail"]:
        res["verdict"] = "FAIL"
    return res


def self_test(tmpdir, cdp):
    """Prove the check catches opacity/gradient/override defects."""
    html = """<!DOCTYPE html><html><head><meta charset="utf-8">""" + \
        LOCAL_FONT_CSS + """<style>
    body{font-family:'Cairo',sans-serif;background:#F5F3FF}
    .phone{width:375px;max-width:100%;background:#F5F3FF}
    .faded{opacity:.5}
    .txt{color:#1A1035;font-size:16px}
    .box{background:#5B3DF0;color:#fff;padding:16px}
    .grad{background:linear-gradient(90deg,#5B3DF0,#FF0000)}
    .over{color:#00FF00}
    </style></head><body><div class="phone">
    <div class="faded"><div class="txt">نص جوه أب شفاف</div>
    <div class="box">خلفية جوه أب شفاف</div></div>
    <div class="grad">جراديانت فيه أحمر مش توكن</div>
    <div class="over">لون override أخضر مش توكن</div>
    </div></body></html>"""
    p = os.path.join(tmpdir, "opacity-defect.html")
    with open(p, "w", encoding="utf-8") as f:
        f.write(html)
    return check_screen("SELF-TEST-opacity-defect", p, tmpdir, cdp)


def self_test_touch(tmpdir, cdp):
    """Prove check J catches a 48x44 target (the 2026-12-09 defect).

    Synthetic screen: a .back at 48 tall x 44 wide (the exact defect
    the 15:36 EET cashier run passed on A-I) inside a flex .head that
    mirrors the real mockups' header — without the flex parent the
    span would stretch to the full phone width and the defect would
    not reproduce. Next to it an <a class="ok"> at 48x48 is the
    control: a good generic target (a[href]) that J must not fail.
    The control is an anchor, not a .retry span, because .retry
    matches check E's action regex and would fail the screen on E;
    this self-test must fail on J only. Expected: FAIL, with exactly
    one J failure naming .back 44.0 wide x 48.0 tall.
    """
    html = """<!DOCTYPE html><html><head><meta charset="utf-8">""" + \
        LOCAL_FONT_CSS + """<style>
    body{font-family:'Cairo',sans-serif;background:#F5F3FF}
    .phone{width:320px;max-width:100%;background:#F5F3FF}
    .head { display: flex; align-items: center; gap: 8px;
      padding: 8px 16px 0; }
    .title { color: #1A1035; font-size: 18px; font-weight: 800; }
    .back { min-width: 44px; min-height: 48px; border-radius: 999px;
      background: rgba(255,255,255,.7); color: #5B3DF0; font-size: 20px;
      display: flex; align-items: center; justify-content: center; }
    .ok { min-width: 48px; min-height: 48px; background: #5B3DF0;
      color: #fff; display: inline-flex; align-items: center;
      justify-content: center; border-radius: 12px; font-size: 16px;
      text-decoration: none; }
    </style></head><body><div class="phone">
    <div class="head"><span class="back">→</span>
      <div class="title">عنوان</div></div>
    <a class="ok" href="#">تمام</a>
    </div></body></html>"""
    p = os.path.join(tmpdir, "touch-defect.html")
    with open(p, "w", encoding="utf-8") as f:
        f.write(html)
    return check_screen("SELF-TEST-touch-defect", p, tmpdir, cdp)


def main():
    import argparse
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("dir", nargs="?",
                    default=os.path.expanduser(
                        "~/workspace/delwaqty-design-team/"
                        "incoming-order-mockups"))
    ap.add_argument("--report", default=None)
    ap.add_argument("--self-test", action="store_true")
    ap.add_argument("--port", type=int, default=9222,
                    help="CDP port for the headless Chrome this run starts "
                    "(default 9222). Use a free port when another Chrome "
                    "already holds 9222 — otherwise this run silently "
                    "attaches to THAT Chrome's tab and its renders die "
                    "when the tab is navigated or closed by its owner "
                    "(2026-12-09: the client-path run's Chrome on 9222 "
                    "killed renders 07-15 of the unrendered-screens run).")
    args = ap.parse_args()

    files = sorted(f for f in os.listdir(args.dir)
                   if re.match(r"^\d\d-.*\.html$", f))
    tmpdir = tempfile.mkdtemp(prefix="mockup-check-")
    results = []
    cdp = ChromeCDP(port=args.port)
    st = None
    st2 = None
    try:
        print("starting headless chrome (CDP, 320dp viewport) ...",
              flush=True)
        cdp.start()
        for fn in files:
            print("rendering %s ..." % fn, flush=True)
            results.append(check_screen(fn, os.path.join(args.dir, fn),
                                        tmpdir, cdp))
        if args.self_test:
            print("running self-test (synthetic opacity/gradient/override "
                  "defects) ...", flush=True)
            st = self_test(tmpdir, cdp)
            print("running self-test (synthetic 48x44 touch target) ...",
                  flush=True)
            st2 = self_test_touch(tmpdir, cdp)
    finally:
        cdp.stop()
        # keep screenshots for the report; drop the injected copies
        keep = os.path.join(tmpdir, "shots")
        os.makedirs(keep, exist_ok=True)
        for r in results:
            if r.get("shot") and os.path.exists(r["shot"]):
                shutil.copy(r["shot"], os.path.join(
                    keep, os.path.basename(r["shot"])))
        for r in results:
            r["shot"] = os.path.join(
                keep, os.path.basename(r.get("shot", ""))) \
                if r.get("shot") else None
        if st and st.get("shot"):
            shutil.copy(st["shot"], os.path.join(keep, "self-test.png"))
        if st2 and st2.get("shot"):
            shutil.copy(st2["shot"],
                        os.path.join(keep, "self-test-touch.png"))
        print("work dir kept at %s" % tmpdir)

    npass = sum(1 for r in results if r["verdict"] == "PASS")
    print("\n== RESULT: %d PASS (render) / %d FAIL (render) / %d total =="
          % (npass, len(results) - npass, len(results)))
    for r in results:
        print("%-32s %s  %s" % (r["screen"], r["verdict"],
                                "; ".join(r["fail"]) if r["fail"] else ""))
    if st:
        print("SELF-TEST: %s — %s" % (st["verdict"], "; ".join(st["fail"])))
        print("  (expected: FAIL — if it PASSED, the check is broken)")
    if st2:
        print("SELF-TEST-TOUCH: %s — %s" % (st2["verdict"],
                                            "; ".join(st2["fail"])))
        print("  (expected: FAIL on J naming the 48x44 .back — if it "
              "PASSED, check J is broken)")
    if args.report:
        write_report(args.report, results, st, st2)
        print("report: %s" % args.report)
    return 0 if npass == len(results) \
        and (not st or st["verdict"] == "FAIL") \
        and (not st2 or st2["verdict"] == "FAIL") \
        else 1


def write_report(path, results, st, st2=None):
    lines = []
    lines.append("# الفحص الميكانيكي للموك أب — تقرير الرندر")
    lines.append("")
    lines.append("الفحص: `check-mockups.py` — بيرندر كل شاشة في headless Chrome "
                 "على 320dp/2x، وبيسحب الألوان الفعلية من الصورة ومن الـcomputed "
                 "styles، وبيقارنها بتوكنز `design-system.md` §3، وبيثبت إن "
                 "الـfamily اللي اتحل فعلاً Cairo من الرندر مش من اسم الـstyle. "
                 "مفيش PASS من فحص نصي — الرندر هو اللي بيقرر.")
    lines.append("")
    lines.append("## قواعد الفحص بيطبقها")
    lines.append("")
    lines.append("- **قاعدة المهلة (08 و09):** مصدر واحد للمهلة، العد بيرندر "
                 "منه، ولما يوصل صفر النص والبار يتغيروا في نفس الفريم. "
                 "وفي 09: العد لازم يت bind لمحل الأوردر الحالي، مش لـshop id "
                 "اتاخد وقت بناء الشاشة.")
    lines.append("- **الـ60 دقيقة للـ«مشغول» التلقائي (07 و12): مقررة** — "
                 "60 دقيقة default، والتاجر يقدر يغيرها، والمفتاح مفتاح "
                 "التاجر — المنصة مش بتولّع «مشغول» عنه أبعد من الـdefault.")
    lines.append("- **لو الفحص عدّى على شاشة فيها عيب opacity، يبقى الفحص هو "
                 "الغلط ويتصلح هو، مش الشاشة.** الفحص لازم يكشف الـopacity/"
                 "gradient/override — والـself-test تحت بيثبت إنه بيكشفهم.")
    lines.append("- **الصورة هي الأرتيفاكت (قاعدة I):** اللقطة بتتاخد بطول "
                 "الصفحة كامل (captureBeyondViewport)، والفحص بيفشل لو "
                 "الصورة أقصر من scrollHeight بتاع الصفحة. الصفحة ممكن "
                 "تبقى كاملة والصورة المسلّمة مقصوصة — وده اللي حصل "
                 "2026-12-09: 7 من الـ12 صورة خلصت قبل ما بلوك الـoffline "
                 "يترسم كامل رغم إن الـDOM فيه. لو الفحص عدّى على صورة "
                 "مقصوصة، يبقى الفحص هو الغلط ويتصلح هو، مش الشاشة.")
    lines.append("- **أهداف اللمس (J):** كل عنصر العميل بيدوس عليه لازم "
                 "يقيس 48×48 CSS بكسل على الرندر — الطول والعرض مع بعض، "
                 "مش الطول بس. جولة الكاشير 15:36 EET عدّت A–I و`.back` "
                 "كان 48×44 لأن مفيش فحص كان بيقيس عرض الهدف. لو الفحص "
                 "عدّى على هدف 48×44، يبقى الفحص هو الغلط ويتصلح هو، "
                 "مش الشاشة.")
    lines.append("- **أرقام داخلية / أرقام أوردر (K):** مفيش حاجة داخلية "
                 "جوه إطار العميل/التاجر: رقم أوردر (`#1025`)، رقم داخلي "
                 "(`ID: 526`)، اسم حقل داخلي (`busy_until:`)، UUID، أو "
                 "تاريخ ISO — كلها بتتفحص من النص المرندر مش من المصدر. "
                 "رقم عريان من غير ليبل مش عيب (سعر أو كمية أو تاريخ)، "
                 "والليبل والرقم لازم يبقوا على نفس السطر. "
                 "لو الفحص عدّى على شاشة بتسرّب رقم أوردر، يبقى الفحص هو "
                 "الغلط ويتصلح هو، مش الشاشة.")
    lines.append("")
    npass = sum(1 for r in results if r["verdict"] == "PASS")
    lines.append("## النتيجة: %d PASS (رندر) / %d FAIL (رندر) / %d"
                 % (npass, len(results) - npass, len(results)))
    lines.append("")
    lines.append("| الشاشة | الحكم | اللي وقفها |")
    lines.append("|---|---|---|")
    for r in results:
        lines.append("| %s | **%s** | %s |" % (
            r["screen"], r["verdict"],
            "; ".join(r["fail"]) if r["fail"] else "—"))
    lines.append("")
    for r in results:
        lines.append("### %s — %s" % (r["screen"], r["verdict"]))
        info = r["info"]
        f = info.get("font", {})
        lines.append("- **الخط:** Cairo check=%s، body=%r، عرض Cairo=%s مقابل "
                     "sans=%s (مختلف=%s)" % (
                         f.get("cairoCheck"), f.get("bodyFamily"),
                         f.get("cairoWidth"), f.get("sansWidth"),
                         f.get("widthDiffers")))
        stt = info.get("states", {})
        lines.append("- **الحالات الأربعة:** " + ", ".join(
            "%s: panel=%d/block=%d/mention=%d" % (
                k, v.get("panel", 0), v.get("block", 0), v.get("mention", 0))
            for k, v in stt.items()))
        lines.append("- **أكشنات transactional:** %d — %s" % (
            info.get("actions", 0),
            "بتجيب من الشبكة (الأربعة إجباري)"
            if info.get("network_fetching")
            else "terminal — مفيش أكشن (الأربعة معفيين)"))
        ov = info.get("overflow", {})
        lines.append("- **overflow 320dp:** hScroll=%s، برّه الفريم=%d، "
                     "الفريم مقصوص=%s" % (
                         ov.get("hasHScroll"), len(ov.get("outsidePhone", [])),
                         ov.get("phoneClipped")))
        if ov.get("clippedBy"):
            lines.append("  - اللي مقصوص: %s" % "; ".join(
                "%s.%s %r (sw=%s cw=%s)" % (c["tag"], c["cls"],
                                            c["txt"][:25], c["sw"], c["cw"])
                for c in ov["clippedBy"][:3]))
        lines.append("- **الصورة (الأرتيفاكت):** ارتفاع %s بكسل مقابل صفحة "
                     "%s CSS بكسل (المتوقع %s بكسل)" % (
                         info.get("shot_h_px"), info.get("page_h_css"),
                         (info.get("page_h_css") * DSF
                          if info.get("page_h_css") else None)))
        cv = info.get("computed_violations", [])
        lines.append("- **ألوان computed مخالفة:** %d" % len(cv))
        for v in cv[:5]:
            lines.append("  - %s — %s=%s (%s)" % (v["el"], v["prop"],
                                                  v["value"], v["why"]))
        off = info.get("pixel_offenders", [])
        lines.append("- **ألوان بكسل مخالفة:** %d (منها %d فوق حد الفشل "
                     "%d بكسل؛ %d بكسل إيموجي متغطية ومستثناة)" % (
                         len(off),
                         sum(1 for o in off
                             if o["count"] >= PIXEL_FAIL_COUNT),
                         PIXEL_FAIL_COUNT,
                         info.get("pixel_masked_emoji_px", 0)))
        for o in sorted(off, key=lambda x: -x["count"])[:5]:
            lines.append("  - #%s — %d بكسل%s%s" % (
                o["hex"], o["count"],
                " — FORBIDDEN" if o.get("forbidden") else "",
                " — bbox %s" % (o.get("bbox"),) if o.get("bbox") else ""))
        dr = info.get("drifts", [])
        lines.append("- **render drift (اللون على الشاشة ≠ اللون في الملف):** "
                     "%d" % len(dr))
        for d in dr[:5]:
            if d.get("matched_frac") is not None:
                got = "matched %.0f%% of pixels" % (d["matched_frac"] * 100)
            elif d.get("rendered"):
                got = d["rendered"]
            else:
                got = "closest dist %s" % d.get("closest_rendered_dist")
            lines.append("  - %s — %s: %s → %s (%s)" % (
                d["el"], d["kind"], d.get("computed"), got,
                d.get("hint", "")))
        tg = info.get("targets", {})
        lines.append("- **أهداف اللمس (J):** %d هدف اتقاس على الرندر، %d تحت "
                     "48dp" % (tg.get("count", 0),
                               len(tg.get("undersized", []))))
        for t in tg.get("undersized", [])[:5]:
            lines.append("  - %s.%s %r — %.1f عرض × %.1f طول" % (
                t["tag"], t["cls"], t["txt"][:25], t["w"], t["h"]))
        dl = info.get("deadline", {})
        if dl.get("countdowns") or dl.get("passedText"):
            lines.append("- **المهلة:** عد=%s، بار=%s%%، الإجمالي=%s، "
                         "المحل في الكابشن=%s، الحالي=%s، اللي فات=%s، "
                         "نص «خلصت»=%s" % (
                             dl.get("countdowns"), dl.get("barPct"),
                             dl.get("totalSrc"), dl.get("capShop"),
                             dl.get("curShop"), dl.get("missedShop"),
                             dl.get("passedText")))
        b60 = info.get("busy60", {})
        if r["screen"] in ("07-busy-auto-on.html",
                           "12-auto-accept-settings.html"):
            lines.append("- **الـ60 دقيقة:** default=%s، قرار المالك=%s، "
                         "التاجر يغيّرها=%s، المفتاح مفتاح التاجر=%s" % (
                             b60.get("has60"), b60.get("saysOwnerDecision"),
                             b60.get("saysMerchantCanChange"),
                             b60.get("saysMerchantSwitch")))
        if r["fail"]:
            lines.append("- **أسباب الفشل:**")
            for x in r["fail"]:
                lines.append("  - %s" % x)
        lines.append("")
    if st:
        lines.append("## Self-test — إثبات إن الفحص بيكشف الـopacity")
        lines.append("")
        lines.append("ملف اصطناعي فيه 3 عيوب متعمدة: أب بـopacity:.5 حوالين نص "
                     "وخلفية توكن، وجراديانت فيه أحمر مش توكن، وoverride بلون "
                     "أخضر مش توكن. النتيجة المتوقعة: FAIL. النتيجة الفعلية: "
                     "**%s** — %s" % (st["verdict"], "; ".join(st["fail"])))
        lines.append("لو الـself-test ده عدّى PASS يبقى الفحص مكسور ومش "
                     "بيكشف الـopacity — ويتصلح هو.")
        lines.append("")
    if st2:
        lines.append("## Self-test — إثبات إن الفحص بيكشف هدف لمس 48×44")
        lines.append("")
        lines.append("ملف اصطناعي فيه هدف واحد متعمد العيب: `.back` بطول 48 "
                     "وعرض 44 (نفس عيب جولة الكاشير 15:36 EET) جوه هيدر flex "
                     "زي الحقيقي، وجنبه لينك `تمام` سليم 48×48 كـcontrol. "
                     "النتيجة المتوقعة: FAIL على J وبيسمّي `.back` بس. "
                     "النتيجة الفعلية: "
                     "**%s** — %s" % (st2["verdict"], "; ".join(st2["fail"])))
        lines.append("لو الـself-test ده عدّى PASS يبقى فحص J مكسور ومش "
                     "بيكشف هدف 48×44 — ويتصلح هو.")
        lines.append("")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))


if __name__ == "__main__":
    sys.exit(main())
