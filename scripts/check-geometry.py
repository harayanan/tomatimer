#!/usr/bin/env python3
"""Geometry checks on the 2x snapshot renders (CI fails when one fails).

Measures where things actually landed in the pixels and compares them with the layout's
intent. Every comparison is in points, with tolerance TOL:

  dial      ring centred in the popover, outer diameter = dial size, and at every angle the
            drawn band (track, arc, cap) has its centreline on the ring centreline: catches a
            cap or arc drawn off the ring.
  digits    countdown ink centred on the ring centre.
  header    phase label cap-height centre = settings button centre.
  field     scope icon centre = text cap-height centre = field box centre.
  controls  reset / primary / skip share one centre line; primary button centred, the two
            circle buttons equidistant from it.
  footer    session pips centre = "today" text cap-height centre.
  primary   button label cap-height centre = pill centre.
  mini      floating timer glyph and countdown centred in the pill; glyph x fixed across times.
  icons     circle-button symbols centred on their circles (ink centre).
  settings  every row's label cap-height centre = its control's centre; controls share a right edge.
  prompts   cards and overlays: badge on the content axis, pill labels centred, link
            separators on the link text's cap-height centre, eyebrow on the axis, overlay
            content centred in the ring, card margins equal (badge edge vs last baseline).
  menubar   status item glyph and countdown centred on the bar's centre line.

Text centres use the baseline (the most common glyph bottom) minus capHeight/2, which is how
the layout aligns text (Theme.opticalCentreOffset / capCentred). capHeight = 0.7046 * size for SF.

Usage: check-geometry.py <snapshot dir>   (needs numpy, pillow)
"""
import math
import os
import sys

import numpy as np
from PIL import Image

S = 2            # renders are 2x
TOL = 0.5        # points
CAP = 0.7046     # SF Pro capHeight / pointSize

# Layout intent (PopoverView.swift).
POPOVER_W = 300
DIAL = 214
LINE = 14
DIAL_TOP = 16 + 26 + 14          # top padding + header row (26 pt button) + spacing

failures = []
report = []


def check(name, measured, expected, tol=TOL):
    ok = abs(measured - expected) <= tol
    report.append(f"{'ok  ' if ok else 'FAIL'} {name}: {measured:.2f} vs {expected:.2f} pt")
    if not ok:
        failures.append(name)


def load(path):
    return np.asarray(Image.open(path).convert("RGB")).astype(float)


def dist(a, b):
    return np.sqrt(((a - b) ** 2).sum(axis=-1))


def sample(img, x, y):
    """Bilinear sample at float pixel coords."""
    h, w, _ = img.shape
    x = min(max(x, 0), w - 2); y = min(max(y, 0), h - 2)
    x0, y0 = int(x), int(y); fx, fy = x - x0, y - y0
    p = img[y0:y0 + 2, x0:x0 + 2]
    top = p[0, 0] * (1 - fx) + p[0, 1] * fx
    bot = p[1, 0] * (1 - fx) + p[1, 1] * fx
    return top * (1 - fy) + bot * fy


def fwhm(profile, step):
    """Edges (in profile units) of the run around the peak that stays above half the peak."""
    peak = int(np.argmax(profile)); half = profile[peak] / 2
    if profile[peak] < 12:
        return None
    lo = peak
    while lo > 0 and profile[lo - 1] >= half:
        lo -= 1
    hi = peak
    while hi < len(profile) - 1 and profile[hi + 1] >= half:
        hi += 1
    # sub-sample edge by linear interpolation
    def interp(i, j):
        a, b = profile[i], profile[j]
        return i + (half - a) / (b - a) * (j - i) if b != a else i
    left = interp(lo - 1, lo) if lo > 0 else lo
    right = interp(hi + 1, hi) if hi < len(profile) - 1 else hi
    return left * step, right * step


def fit_circle(pts):
    pts = np.asarray(pts); x, y = pts[:, 0], pts[:, 1]
    A = np.c_[2 * x, 2 * y, np.ones(len(x))]
    c, *_ = np.linalg.lstsq(A, x * x + y * y, rcond=None)
    cx, cy = c[0], c[1]
    return cx, cy, math.sqrt(c[2] + cx * cx + cy * cy)


def ray_band(img, cx, cy, deg, r0, r1, extent=False):
    """Band edges (px radius) along a ray, measured against the colour just inside/outside it.
    Default: full width at half maximum around the peak. extent=True: the outermost points
    above 30% of the peak, which spans a cap whose soft shadow dips the profile inside the
    band (the midpoint is what matters, and a symmetric shadow does not move it)."""
    a = math.radians(deg); step = 0.25
    rs = np.arange(r0, r1, step)
    prof = np.array([sample(img, cx + r * math.sin(a), cy - r * math.cos(a)) for r in rs])
    ref_in = prof[:8].mean(axis=0); ref_out = prof[-8:].mean(axis=0)
    d = np.minimum(dist(prof, ref_in), dist(prof, ref_out))
    if extent:
        if d.max() < 12:
            return None
        idx = np.where(d >= 0.3 * d.max())[0]
        return r0 + idx[0] * step, r0 + (idx[-1] + 1) * step
    e = fwhm(d, step)
    return None if e is None else (r0 + e[0], r0 + e[1])


# --- popover -------------------------------------------------------------------------------

def check_dial(img, tag):
    cx, cy = POPOVER_W / 2 * S, (DIAL_TOP + DIAL / 2) * S
    R = DIAL / 2 * S
    for _ in range(2):   # refine the centre from the band's outer edge
        outer = []
        for deg in range(0, 360, 3):
            b = ray_band(img, cx, cy, deg, R - 30 * S / 2, R + 8 * S)
            if b and abs((b[1] - b[0]) / S - LINE) <= 2:    # a clean ring section
                a = math.radians(deg)
                outer.append((cx + b[1] * math.sin(a), cy - b[1] * math.cos(a)))
        cx, cy, R = fit_circle(outer)
    check(f"{tag} dial centre x", cx / S, POPOVER_W / 2)
    check(f"{tag} dial outer diameter", 2 * R / S, DIAL, 1.0)
    centre_r = R - LINE / 2 * S
    worst = (0, 0)
    for deg in np.arange(0, 360, 1.0):
        b = ray_band(img, cx, cy, deg, R - 30 * S / 2, R + 8 * S, extent=True)
        if not b:
            continue
        off = ((b[0] + b[1]) / 2 - centre_r) / S
        if abs(off) > abs(worst[0]):
            worst = (off, deg)
    # 1 pt: on light teal / grey caps the antialiased edge and the cap's soft shadow move the
    # measured midpoint by up to ~0.9 pt. The bug this guards against was 7 pt.
    check(f"{tag} dial band off ring centreline (worst at {worst[1]:.0f} deg)", worst[0], 0, 1.0)
    return cx, cy


def check_digits(img, tag, cx, cy):
    half_h = 24 * S
    box = img[int(cy - half_h):int(cy + half_h), int(cx - 85 * S):int(cx + 85 * S)]
    bg = np.median(box.reshape(-1, 3), axis=0)
    d = dist(box, bg)
    rows = np.where((d > d.max() / 2).sum(axis=1) > 0)[0]
    centre = (cy - half_h + (rows[0] + rows[-1] + 1) / 2) / S
    check(f"{tag} countdown centre y", centre, cy / S)


def row_bg(img, y0, y1):
    return img[y0:y1, 2:16].reshape(-1, 3).mean(axis=0)


def bands_below(img, y_start):
    """Rows of content below y_start (px), split by blank gaps."""
    h = img.shape[0]; out = []; run = None
    for y in range(int(y_start), h - 2):
        ref = img[y, 2:16].mean(axis=0)
        ink = (dist(img[y, 20:-20], ref) > 6).sum() >= 3
        if ink and run is None:
            run = y
        elif not ink and run is not None:
            if y - run >= 6:
                out.append((run, y))
            run = None
    return out


def column_clusters(mask, gap):
    cols = np.where(mask.any(axis=0))[0]
    if len(cols) == 0:
        return []
    groups = [[cols[0], cols[0]]]
    for c in cols[1:]:
        if c - groups[-1][1] > gap:
            groups.append([c, c])
        else:
            groups[-1][1] = c
    return groups


def text_cap_centre(mask, y0, size):
    """Cap-height centre (pt) of a text run: baseline = most common glyph bottom."""
    bottoms = []
    for a, b in column_clusters(mask, 1):
        rows = np.where(mask[:, a:b + 1].any(axis=1))[0]
        bottoms.append(rows[-1] + 1)
    vals, counts = np.unique(bottoms, return_counts=True)
    baseline = vals[np.argmax(counts)]
    return (y0 + baseline) / S - CAP * size / 2


def shape_centre(img, y0, y1, x, ref):
    """Vertical centre (pt) of a filled shape, from a vertical chord at column x."""
    prof = dist(img[y0:y1, int(x)], ref)
    e = fwhm(prof, 1)
    return (y0 + (e[0] + e[1] + 1) / 2) / S


def label_mask(region):
    """Half-coverage mask of light text on a filled pill: the fill is the region's median."""
    fill = np.median(region.reshape(-1, 3), axis=0)
    d = dist(region, fill)
    light = region.mean(axis=-1) > fill.mean()
    return (d > d.max() / 2) & light


def ink_centre_y(img, y0, y1, x0, x1, ref):
    """Vertical centre (pt) of the strongest ink (an icon glyph) inside a button's box."""
    d = dist(img[y0:y1, x0:x1], ref)
    rows = np.where((d > d.max() * 0.6).any(axis=1))[0]
    return (y0 + (rows[0] + rows[-1] + 1) / 2) / S


def check_popover(path, tag):
    img = load(path)
    cx, cy = check_dial(img, tag)
    check_digits(img, tag, cx, cy)
    W = img.shape[1]

    # header: label (12 pt) vs settings button (26 pt circle at the right margin)
    y0, y1 = 4 * S, DIAL_TOP * S - 4 * S
    bx0, bx1 = (POPOVER_W - 20 - 26) * S, (POPOVER_W - 20) * S
    ref = img[y0:y1, bx0 - 8 * S:bx0 - 4 * S].reshape(-1, 3).mean(axis=0)   # panel just left of the button
    btn_c = shape_centre(img, y0, y1, bx0 + 0.2 * (bx1 - bx0), ref)
    check(f"{tag} settings icon vs circle", ink_centre_y(img, y0, y1, bx0, bx1, ref), btn_c)
    d = dist(img[y0:y1, :W // 2], img[y0:y1, 2:16].reshape(-1, 3).mean(axis=0))
    text = d > d.max() / 2
    check(f"{tag} header label vs button", text_cap_centre(text, y0, 12), btn_c)

    # field box: found from a column between its left edge and the icon (clear of the dial glow)
    top = int(cy + (DIAL / 2 + 2) * S)
    col = 30 * S
    prof = np.array([dist(img[y, col], img[y, 2:10].mean(axis=0)) for y in range(top, top + 70 * S)])
    e = fwhm(prof, 1)
    fy0, fy1 = int(round(top + e[0])), int(round(top + e[1] + 1))
    bands = bands_below(img, fy1 + 2 * S)
    if len(bands) < 2:
        failures.append(f"{tag} rows below field: found {len(bands)}"); return
    controls, footer = bands[0], bands[-1]

    # field: box centre, icon centre, text cap centre (13 pt)
    box_c = (fy0 + fy1) / 2 / S
    ref = img[fy0 + 3 * S, 20 * S + 6 * S]           # field fill
    region = img[fy0 + 2:fy1 - 2]
    d = dist(region, ref)
    strong = d > d.max() / 2
    cl = column_clusters(strong[:, 20 * S:W - 20 * S], 6)
    icon = cl[0]
    icon_rows = np.where(strong[:, 20 * S + icon[0]:20 * S + icon[1] + 1].any(axis=1))[0]
    icon_c = (fy0 + 2 + (icon_rows[0] + icon_rows[-1] + 1) / 2) / S
    text_mask = strong[:, 20 * S + cl[1][0]:]
    check(f"{tag} field icon vs box", icon_c, box_c)
    check(f"{tag} field text vs box", text_cap_centre(text_mask, fy0 + 2, 13), box_c)

    # controls
    cy0, cy1 = controls
    ref = row_bg(img, cy0, cy1)
    d = dist(img[cy0:cy1], ref)
    parts = column_clusters(d > 10, 6)
    parts = [p for p in parts if p[1] - p[0] > 20 * S]
    if len(parts) != 3:
        failures.append(f"{tag} controls: found {len(parts)} buttons"); return
    centres = []
    for a, b in parts:
        centres.append(shape_centre(img, cy0, cy1, a + (b - a) * 0.2, ref))
    for name, (a0, b0), c in [("reset", parts[0], centres[0]), ("skip", parts[2], centres[2])]:
        check(f"{tag} {name} icon vs circle", ink_centre_y(img, cy0, cy1, a0, b0, ref), c)
    check(f"{tag} reset vs primary", centres[0], centres[1])
    check(f"{tag} skip vs primary", centres[2], centres[1])
    mids = [(a + b + 1) / 2 / S for a, b in parts]
    # primary label (13 pt semibold, white) centred on the pill
    a, b = parts[1]
    e = fwhm(dist(img[cy0:cy1, int(a + (b - a) * 0.2)], ref), 1)
    py0, py1 = cy0 + int(e[0]) + 3 * S, cy0 + int(e[1]) - 3 * S
    label = label_mask(img[py0:py1, a + 12 * S:b - 12 * S])
    check(f"{tag} primary label vs pill", text_cap_centre(label, py0, 13), centres[1])
    check(f"{tag} primary centre x", mids[1], POPOVER_W / 2)
    check(f"{tag} reset/skip symmetric", mids[1] - mids[0], mids[2] - mids[1])

    # footer: pips vs text
    fy0, fy1 = footer
    fy0 -= 2; fy1 += 2
    ref = row_bg(img, fy0, fy1)
    d = dist(img[fy0:fy1], ref)
    pips = column_clusters(d[:, :W // 2] > 10, 3)
    pip_c = np.mean([shape_centre(img, fy0, fy1, (a + b) / 2, ref) for a, b in pips])
    text = d[:, W // 2:] > d[:, W // 2:].max() / 2
    check(f"{tag} footer pips vs text", text_cap_centre(text, fy0, 12), pip_c)


# --- mini timer ------------------------------------------------------------------------------

def check_mini(path, tag):
    img = load(path)
    h, w, _ = img.shape
    bg = img[2, 2]
    d = dist(img, bg)
    # pill body: rows/cols where the fill differs from the window background
    # pill is 92 x 30 pt centred in the render; this column is inside the left cap, before the glyph
    col = int((w / S - 92) / 2 * S + 8 * S)
    inside = d[:, col] > 5            # the fill differs only slightly from the backdrop
    py0 = py1 = h // 2
    while py0 > 0 and inside[py0 - 1]:
        py0 -= 1
    while py1 < h and inside[py1]:
        py1 += 1
    pill_c = (py0 + py1) / 2 / S
    body = img[py0 + 2:py1 - 2]
    fill = np.median(body.reshape(-1, 3), axis=0)
    dd = dist(body, fill)
    strong = dd > dd.max() / 2
    cl = column_clusters(strong, 4)
    cl = [c for c in cl if c[1] - c[0] > 2]
    glyph = cl[0]
    rows = np.where(strong[:, glyph[0]:glyph[1] + 1].any(axis=1))[0]
    check(f"{tag} glyph vs pill", (py0 + 2 + (rows[0] + rows[-1] + 1) / 2) / S, pill_c)
    pill_cols = np.where(d[h // 2] > 5)[0]
    left_gap = (glyph[0] - pill_cols[0]) / S
    right_gap = (pill_cols[-1] + 1 - (cl[-1][1] + 1)) / S
    # 2 pt: margins are measured to ink, and a digit's ink sits up to ~1 pt inside its
    # tabular cell depending on the digit ("5" vs "0"). An unbalanced layout shows as 5+ pt.
    check(f"{tag} content centred in pill (left vs right margin)", left_gap, right_gap, 2.0)
    digits = strong[:, cl[1][0]:]
    rows = np.where(digits.any(axis=1))[0]
    check(f"{tag} countdown vs pill", (py0 + 2 + (rows[0] + rows[-1] + 1) / 2) / S, pill_c)


# --- settings --------------------------------------------------------------------------------

def check_settings(path, tag):
    """Each row: label cap-height centre = centre of the control at the row's right end."""
    img = load(path)
    h, W, _ = img.shape
    lx0, lx1 = 30 * S, 160 * S                 # label column
    cx0, cx1 = 250 * S, 279 * S                # stepper / switch / remove button column
    y = (DIAL_TOP - 4) * S
    rows = 0
    right_edges = []
    while y < h - 30 * S:
        ref = img[y, 22 * S]
        d = dist(img[y, lx0:lx1], ref)
        if d.max() < 60:
            y += 1; continue
        y0 = y
        while y < h and dist(img[y, lx0:lx1], img[y, 22 * S]).max() >= 60:
            y += 1
        y1 = y
        wy0, wy1 = y0 - 8 * S, y1 + 8 * S
        refw = img[wy0:wy1, 22 * S].mean(axis=0)
        dl = dist(img[wy0:wy1, lx0:lx1], refw)
        dc = dist(img[wy0:wy1, cx0:cx1], refw)
        if dc.max() < 25:                     # no control on this row ("Add app", "Quit")
            continue
        crow = np.where((dc > 25).any(axis=1))[0]
        ccols = np.where((dc > 25).any(axis=0))[0]
        right_edges.append(((cx0 + ccols[-1] + 1) / S, y0 / S))
        ctrl_c = (wy0 + (crow[0] + crow[-1] + 1) / 2) / S
        label = text_cap_centre(dl > dl.max() / 2, wy0, 12)
        # 1 pt: these are AppKit controls (NSSwitch, NSStepper). The CI screen is 1x, so
        # their frames land on whole points, and in light mode their ink includes a drop shadow.
        check(f"{tag} row at {y0 / S:.0f} pt: label vs control", label, ctrl_c, 1.0)
        rows += 1
    if rows < 8:
        failures.append(f"{tag}: found {rows} rows with controls, expected at least 8")
    edge = max(e for e, _ in right_edges)
    for e, yy in right_edges:
        # 1 pt: light-mode steppers draw a shadow 1 pt past their body
        check(f"{tag} row at {yy:.0f} pt: control right edge", e, edge, 1.0)


# --- prompts (cards and full-screen overlays) ---------------------------------------------------

def sat(img):
    return img.max(axis=-1) - img.min(axis=-1)


def check_prompt(path, tag, card):
    img = load(path)
    h, w, _ = img.shape
    lum = img.mean(axis=-1)
    if card:
        dark = lum < 60
        cols = np.where(dark.sum(axis=0) > 100)[0]; rws = np.where(dark.sum(axis=1) > 100)[0]
        ax, top, bottom = (cols[0] + cols[-1] + 1) / 2, rws[0], rws[-1] + 1
    else:
        ax, top, bottom = w / 2, 0, h
    # badge: the first strongly saturated blob from the top of the content
    vio = sat(img) > 90
    vio[:top] = False; vio[bottom:] = False
    if card:
        vio[:, :cols[0]] = False; vio[:, cols[-1] + 1:] = False
    vr = np.where(vio.any(axis=1))[0]
    b0 = vr[0]; b1 = b0
    while b1 < h and vio[b1].any():
        b1 += 1
    bc = np.where(vio[b0:b1].any(axis=0))[0]
    check(f"{tag} badge centre x", (bc[0] + bc[-1] + 1) / 2 / S, ax / S)
    check(f"{tag} badge diameter = height", (bc[-1] - bc[0] + 1) / S, (b1 - b0) / S, 1.0)
    # primary pill: next saturated band below the badge
    # eyebrow: first saturated band below the badge shorter than 20 pt; its ink on the axis
    eb = [r for r in vr if r > b1 + 2 * S]
    if eb:
        e0 = e1 = eb[0]
        while e1 < h and vio[e1].any():
            e1 += 1
        if e1 - e0 < 20 * S:
            ec = np.where(vio[e0:e1].any(axis=0))[0]
            check(f"{tag} eyebrow centre x", (ec[0] + ec[-1] + 1) / 2 / S, ax / S)
    # primary pill: the next saturated band at least 20 pt tall (skips the violet eyebrow text)
    y = b1
    while True:
        nxt = [r for r in vr if r > y]
        if not nxt:
            failures.append(f"{tag}: primary pill not found"); return
        p0 = nxt[0]; p1 = p0
        while p1 < h and vio[p1].any():
            p1 += 1
        if p1 - p0 >= 20 * S:
            break
        y = p1
    pcols = np.where(vio[p0:p1].any(axis=0))[0]
    pill_c = (p0 + p1) / 2 / S
    label = label_mask(img[p0 + 3 * S:p1 - 3 * S, pcols[0] + 10 * S:pcols[-1] - 10 * S])
    check(f"{tag} primary label vs pill", text_cap_centre(label, p0 + 3 * S, 17 if not card else 13), pill_c)
    # secondary pill, left of the primary on the same row: neutral fill, light label
    left = img[p0 - 4 * S:p1 + 4 * S, :pcols[0] - 4 * S]
    bright = left.min(axis=-1) > 200
    if bright.any():
        lc = column_clusters(bright, 30 * S)
        a0, a1 = lc[-1]
        lab = label_mask(left[:, max(a0 - 4 * S, 0):a1 + 4 * S])
        check(f"{tag} secondary label vs primary pill", text_cap_centre(lab, p0 - 4 * S, 17 if not card else 13), pill_c)
    # links row: last text row; dots are small square blobs
    region_top = p1 + 6 * S
    lx = int(ax - 200 * S)                       # stay inside the ring / card, away from its edge
    sub = img[region_top:min(bottom - (6 * S if card else 0), region_top + 60 * S), lx:int(ax + 200 * S)]
    ref = np.median(sub.reshape(-1, 3), axis=0)
    d = dist(sub, ref)
    ink = d > 60
    rws = np.where(ink.any(axis=1))[0]
    if len(rws) == 0:
        return
    # take the first text row band below the pills
    l0 = rws[0]; l1 = l0
    while l1 < len(ink) and ink[l1].any():
        l1 += 1
    band = d[max(l0 - 4, 0):l1 + 4]
    y0 = region_top + max(l0 - 4, 0)
    strong = band > 60
    cl = column_clusters(strong, 2)
    dots = [c for c in cl if (c[1] - c[0] + 1) <= 5 * S]
    words = [c for c in cl if (c[1] - c[0] + 1) > 5 * S]
    for a0, a1 in dots:
        drows = np.where((band[:, a0:a1 + 1] > band[:, a0:a1 + 1].max() / 2).any(axis=1))[0]
        if len(drows) > 5 * S:
            continue                          # an "i" or "l" stem, not a dot
        dot_c = (y0 + (drows[0] + drows[-1] + 1) / 2) / S
        mask = np.zeros_like(strong)
        for c0, c1 in words:
            mask[:, c0:c1 + 1] = strong[:, c0:c1 + 1]
        check(f"{tag} link separator vs text", dot_c, text_cap_centre(mask, y0, 15 if not card else 12.5))
    if card and len(words):
        mask = np.zeros_like(strong)
        for c0, c1 in words:
            mask[:, c0:c1 + 1] = strong[:, c0:c1 + 1]
        baseline = text_cap_centre(mask, y0, 0)          # size 0: returns the baseline itself
        check(f"{tag} card margin: badge top vs last baseline to bottom",
              (bottom - baseline * S) / S, (b0 - top) / S, 1.0)
    if not card:
        # content sits in the middle of the ring: ink above vs below the ring centre
        content = np.where((dist(img[:, lx:int(ax + 200 * S)], img[h // 2, 40]) > 60).any(axis=1))[0]
        content = content[(content > b0 - 2) & (content < y0 + len(band))]
        check(f"{tag} content centre vs ring centre", (b0 + content[-1] + 1) / 2 / S, h / 2 / S, 2.0)


def check_status_item_x(paths):
    lefts = []
    for p in paths:
        alpha = np.asarray(Image.open(p).convert("RGBA")).astype(float)[..., 3]
        cl = column_clusters(alpha > 40, 3)
        # first digit's ink centre: tabular digits are centred in equal cells, so this is the
        # first cell's centre whatever the digit (ink left edges differ: "1" is narrow)
        first = column_clusters(alpha[:, cl[1][0]:] > 40, 1)[0]
        lefts.append((cl[1][0] + (first[0] + first[1] + 1) / 2) / S)
        report.append(f"info status item {os.path.basename(p)}: glyph-to-digits gap {(cl[1][0] - cl[0][1] - 1) / S:.1f} pt")
    check("status item first digit cell x (14:32 vs 9:05)", lefts[1], lefts[0])


def check_mini_x(paths):
    xs = []
    for p in paths:
        img = load(p)
        s_ = sat(img)
        cols = np.where((s_ > 60).any(axis=0))[0]
        if len(cols):
            xs.append((cols[0] / S, p))
    if xs:
        base = xs[0][0]
        for x, p in xs[1:]:
            check(f"mini glyph x {os.path.basename(p)}", x, base)


# --- menu bar ---------------------------------------------------------------------------------

def check_status_item(path, tag, thickness=22):
    im = np.asarray(Image.open(path).convert("RGBA")).astype(float)
    alpha = im[..., 3]
    mask = alpha > 40
    cl = column_clusters(mask, 3)
    glyph = cl[0]
    rows = np.where(mask[:, glyph[0]:glyph[1] + 1].any(axis=1))[0]
    check(f"{tag} glyph centre", (rows[0] + rows[-1] + 1) / 2 / S, thickness / 2)
    text_cols = mask[:, cl[1][0]:]
    rows = np.where(text_cols.any(axis=1))[0]
    check(f"{tag} countdown centre", (rows[0] + rows[-1] + 1) / 2 / S, thickness / 2)


def main():
    d = sys.argv[1]
    for state in ["running", "paused", "break", "idle"]:
        for scheme in ["light", "dark"]:
            p = os.path.join(d, f"popover-{state}-{scheme}@appkit.png")
            if os.path.exists(p):
                check_popover(p, f"popover {state} {scheme}")
            else:
                failures.append(f"missing {p}")
    for state in ["running", "paused", "break", "attention"]:
        for scheme in ["light", "dark"]:
            p = os.path.join(d, f"mini-{state}-{scheme}@appkit.png")
            if os.path.exists(p):
                check_mini(p, f"mini {state} {scheme}")
    for scheme in ["light", "dark"]:
        p = os.path.join(d, f"popover-settings-{scheme}@appkit.png")
        if os.path.exists(p):
            check_settings(p, f"settings {scheme}")
    for name in ["card-away", "card-distraction"]:
        p = os.path.join(d, f"{name}@appkit.png")
        if os.path.exists(p):
            check_prompt(p, name, card=True)
    for name in ["overlay-break", "overlay-back", "overlay-awaydone"]:
        p = os.path.join(d, f"{name}@appkit.png")
        if os.path.exists(p):
            check_prompt(p, name, card=False)
    minis = [os.path.join(d, f"mini-{st}-dark@appkit.png") for st in ["running", "paused", "break", "attention"]]
    check_mini_x([p for p in minis if os.path.exists(p)])
    sis = [os.path.join(d, f"statusitem-{i}.png") for i in range(2)]
    if all(os.path.exists(p) for p in sis):
        check_status_item_x(sis)
    for i in range(2):
        p = os.path.join(d, f"statusitem-{i}.png")
        if os.path.exists(p):
            check_status_item(p, f"status item {i}")
    print("\n".join(report))
    if failures:
        print(f"\n{len(failures)} geometry check(s) failed:")
        for f in failures:
            print("  -", f)
        sys.exit(1)
    print(f"\nall {len(report)} geometry checks passed")


if __name__ == "__main__":
    main()
