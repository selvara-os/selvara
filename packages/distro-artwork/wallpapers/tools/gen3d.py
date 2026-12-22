#!/usr/bin/env python3
"""SelvaraOS wallpapers, lit 3D set.

Source of the PNG masters of the seven 3D wallpapers. It is not run by the
package build: the shipped images are its stills, converted to JPEG with
wallpaper-intake.py (needs numpy, opencv-python, Pillow and rsvg-convert).

Each wallpaper is a stack of solid shapes (leaves, tree-ring terraces) built
from seeded geometry. Every shape gets a bevelled height field; normals come
from that field and the scene is shaded in linear light with a key light, a
rim light, specular highlights, cast shadows and bloom. No input images, no
generative models: same seed, same picture.

Usage
  python3 gen3d.py --preview                 1920x1080 previews + contact sheet
  python3 gen3d.py                           3840x2160 PNG stills
  python3 gen3d.py --animated                seamless 20 s loops (light moves, leaves sway)
"""
import argparse
import os
import subprocess
import tempfile
import time

import cv2
import numpy as np
from PIL import Image

REF_W, REF_H = 3840, 2160
TAU = 2 * np.pi


# ---------------------------------------------------------------- colour
def lin(h):
    h = h.lstrip("#")
    c = np.array([int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)], np.float32)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4).astype(np.float32)


def to_srgb8(x, rng, grain=0.0):
    x = np.clip(x, 0, 1)
    s = np.where(x <= 0.0031308, x * 12.92, 1.055 * np.power(x, 1 / 2.4) - 0.055)
    if grain:
        g = cv2.GaussianBlur(rng.normal(0, 1, s.shape[:2]).astype(np.float32), (0, 0), 0.6)
        s = s + (g * grain / (g.std() + 1e-9))[..., None]
    d = (rng.random(s.shape, dtype=np.float32) - rng.random(s.shape, dtype=np.float32)) / 255.0
    return np.clip(np.round((s + d) * 255), 0, 255).astype(np.uint8)


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def gblur(a, sigma):
    if sigma <= 0:
        return a
    if sigma > 24:
        f = int(sigma // 12)
        h, w = a.shape[:2]
        small = cv2.resize(a, (max(1, w // f), max(1, h // f)), interpolation=cv2.INTER_AREA)
        small = cv2.GaussianBlur(small, (0, 0), sigma / f)
        up = cv2.resize(small, (w, h), interpolation=cv2.INTER_CUBIC)
        return cv2.GaussianBlur(up, (0, 0), f * 0.9)     # removes the resampling grid
    return cv2.GaussianBlur(a, (0, 0), sigma)


THEMES = {
    "dark": dict(
        bg_top="#070a09", bg_mid="#0b1210", body="#06100c", body2="#0a1a13",
        rim="#3fe0a6", rim2="#2fae85", spec="#d6fff0", amb=0.020, shadow=0.85,
        glow=1.0, bloom=0.55, logo="#e8efeb", logo_op=0.30, grain=0.004),
    "light": dict(
        bg_top="#f1f3ef", bg_mid="#e3e9e3", body="#f6f8f5", body2="#e4ede7",
        rim="#2fae85", rim2="#8fd6b4", spec="#ffffff", amb=0.62, shadow=0.42,
        glow=0.60, bloom=0.10, logo="#24302a", logo_op=0.86, grain=0.006),
}


# ---------------------------------------------------------------- shapes
def leaf_polygon(base, tip, width, bend, asym, n=220):
    """Leaf blade: curved midrib from base to tip, asymmetric width profile."""
    base, tip = np.asarray(base, float), np.asarray(tip, float)
    d = tip - base
    L = np.linalg.norm(d)
    u = d / L
    v = np.array([-u[1], u[0]])
    s = np.linspace(0, 1, n)
    mid = base + np.outer(s, d) + np.outer(bend * L * 4 * s * (1 - s), v)
    # tangent and normal of the midrib
    tg = np.gradient(mid, axis=0)
    tg /= np.linalg.norm(tg, axis=1, keepdims=True)
    nm = np.stack([-tg[:, 1], tg[:, 0]], 1)
    prof = np.sin(np.pi * s ** 0.85) ** 0.9 * (1 - 0.15 * s)
    wl = width * prof * (1 + asym)
    wr = width * prof * (1 - asym)
    left = mid + nm * wl[:, None]
    right = mid - nm * wr[:, None]
    return np.concatenate([left, right[::-1]]), mid


def ring_polygon(cx, cy, r, seed, n=720):
    rng = np.random.default_rng(seed)
    th = np.linspace(0, TAU, n, endpoint=False)
    w = np.zeros(n)
    for k in range(2, 8):
        w += rng.normal(0, 0.020 / k) * np.cos(k * th + rng.uniform(0, TAU))
    rr = r * (1 + w) * (1 + 0.10 * np.cos(th - 2.4))
    return np.stack([cx + rr * np.cos(th), cy + rr * np.sin(th)], 1)


def poly_mask(pts, W, H):
    s = W / REF_W
    m = np.zeros((H, W), np.uint8)
    q = np.round(np.asarray(pts) * s * 16).astype(np.int32)
    cv2.fillPoly(m, [q], 255, lineType=cv2.LINE_AA, shift=4)
    return m.astype(np.float32) / 255.0


def polyline_mask(pts, W, H, width):
    s = W / REF_W
    m = np.zeros((H, W), np.uint8)
    q = np.round(np.asarray(pts) * s * 16).astype(np.int32)
    cv2.polylines(m, [q], False, 255, thickness=max(1, int(round(width * s))), lineType=cv2.LINE_AA, shift=4)
    return m.astype(np.float32) / 255.0


# ---------------------------------------------------------------- shading
def height_field(mask, bevel_px, crease=None, crease_depth=0.0):
    """Rounded slab. The edge profile comes from a blurred copy of the mask, so the
    normals stay smooth along any outline (no distance-transform ridges)."""
    b = (mask > 0.5).astype(np.uint8)
    dist = cv2.distanceTransform(b, cv2.DIST_L2, cv2.DIST_MASK_PRECISE)
    soft = gblur(mask, bevel_px * 0.45)
    x = np.clip((soft - 0.5) * 2.0, 0, 1)            # 0 at the outline, 1 well inside
    h = np.sqrt(1 - (1 - x) ** 2) * bevel_px
    if crease is not None:
        h = h + gblur(crease, bevel_px * 0.15)
    return h.astype(np.float32), dist


def normals(h):
    gx = cv2.Sobel(h, cv2.CV_32F, 1, 0, ksize=3) / 8.0
    gy = cv2.Sobel(h, cv2.CV_32F, 0, 1, ksize=3) / 8.0
    nz = np.ones_like(h)
    n = np.sqrt(gx * gx + gy * gy + 1)
    return -gx / n, -gy / n, nz / n


def shade_layer(mask, h, dist, T, light, rim_strength, inner_scale, body_mix, W):
    """Linear RGB colour of one layer and its emissive part (for bloom)."""
    nx, ny, nz = normals(h)
    L = np.array(light, np.float32)
    L /= np.linalg.norm(L)
    ndl = np.clip(nx * L[0] + ny * L[1] + nz * L[2], 0, 1)
    # facing: how much an edge looks toward the light in screen space
    lxy = L[:2] / (np.linalg.norm(L[:2]) + 1e-6)
    gn = np.sqrt(nx * nx + ny * ny) + 1e-6
    facing = np.clip((nx * lxy[0] + ny * lxy[1]) / gn, 0, 1) * (1 - nz) ** 0.6
    body = T["body"] * (1 - body_mix[..., None]) + T["body2"] * body_mix[..., None]
    col = body * (T["amb"] + (1.0 - T["amb"]) * 0.95 * ndl[..., None] ** 1.5)
    # fresnel-ish environment along the bevel
    fres = (1 - nz) ** 3
    col += T["rim2"] * (0.25 * fres * T["glow"])[..., None]
    # rim light on the bevel that faces the light
    rim = facing ** 1.8 * rim_strength
    col += T["rim"] * (rim * 1.6 * T["glow"])[..., None]
    # light scattered inside the material, near the lit edge
    s = W / REF_W
    edge_lit = gblur(facing * (dist < 6 * s / s), 2.0)
    inner = np.exp(-dist / (inner_scale * s)) * gblur(rim, 18 * s) * 2.2
    col += T["rim2"] * (inner * 0.55 * T["glow"])[..., None]
    # specular
    Hh = L + np.array([0, 0, 1], np.float32)
    Hh /= np.linalg.norm(Hh)
    spec = np.clip(nx * Hh[0] + ny * Hh[1] + nz * Hh[2], 0, 1) ** 90 * (1 - nz) ** 0.3
    col += T["spec"] * (spec * 0.9)[..., None]
    emis = T["rim"] * (rim * 1.6 * T["glow"] + inner * 0.3)[..., None]
    return col.astype(np.float32), emis.astype(np.float32)


def composite(layers, W, H, T, light, seed):
    """layers: back-to-front list of dict(mask, h, dist, rim, inner, mix)."""
    Y = (np.arange(H, dtype=np.float32) + 0.5) / H
    X = (np.arange(W, dtype=np.float32) + 0.5) / W
    gy = smoothstep(0.0, 1.0, Y)[:, None]
    # backdrop: faint pool of light near the light source
    lx, ly = 0.5 + 0.35 * light[0], 0.45 + 0.30 * light[1]
    pool = np.exp(-(((X[None, :] - lx) / 0.55) ** 2 + ((Y[:, None] - ly) / 0.45) ** 2))
    img = T["bg_top"] * (1 - gy[..., None]) + T["bg_mid"] * gy[..., None]
    img = img + T["rim2"] * (pool * (0.012 if T is THEMES["dark"] else 0.02))[..., None]
    img = np.broadcast_to(img, (H, W, 3)).astype(np.float32).copy()
    bloom = np.zeros((H, W, 3), np.float32)
    s = W / REF_W
    sh_off = (-light[0] * 26 * s, -light[1] * 26 * s)
    M = np.float32([[1, 0, sh_off[0]], [0, 1, sh_off[1]]])
    for Lr in layers:
        m = Lr["mask"]
        # contact + soft shadow cast on what is already there
        sh = cv2.warpAffine(m, M, (W, H), borderMode=cv2.BORDER_CONSTANT)
        sh = 0.6 * gblur(sh, 40 * s) + 0.4 * gblur(m, 8 * s)
        img *= (1 - T["shadow"] * 0.75 * sh)[..., None]
        col, emis = shade_layer(m, Lr["h"], Lr["dist"], T, light, Lr["rim"], Lr["inner"], Lr["mix"], W)
        a = m[..., None]
        img = img * (1 - a) + col * a
        bloom = bloom * (1 - a) + emis * a
    # bloom
    b = gblur(bloom, 10 * s) * 0.5 + gblur(bloom, 60 * s) * 0.6 + gblur(bloom, 180 * s) * 0.5
    img += b * T["bloom"]
    return img


# ---------------------------------------------------------------- logo
_LOGO = {}


def logo_layer(W, H, T, x, y, size):
    """SelvaraOS mark + wordmark, flat, low contrast."""
    key = (W, H, T["logo_hex"], x, y, size)
    if key in _LOGO:
        return _LOGO[key]
    s = W / REF_W
    ring, dot = T["logo_hex"], T["logo_hex"]
    sz = size * s
    lx, ly = x * s, y * s
    sc = sz / 200.0
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">'
           f'<g transform="translate({lx - 100 * sc:.2f} {ly - 100 * sc:.2f}) scale({sc:.5f})">'
           f'<circle cx="100" cy="100" r="70" fill="none" stroke="{ring}" stroke-width="12" stroke-linecap="round" stroke-dasharray="380 60" transform="rotate(-30 100 100)"/>'
           f'<circle cx="100" cy="100" r="52" fill="none" stroke="{ring}" stroke-width="12" stroke-linecap="round" stroke-dasharray="280 47" transform="rotate(60 100 100)"/>'
           f'<circle cx="100" cy="100" r="34" fill="none" stroke="{ring}" stroke-width="12" stroke-linecap="round" stroke-dasharray="180 34" transform="rotate(150 100 100)"/>'
           f'<circle cx="100" cy="100" r="13" fill="{dot}"/></g>'
           f'<text x="{lx + sz * 0.68:.1f}" y="{ly + sz * 0.21:.1f}" font-family="Geist" font-size="{sz * 0.58:.1f}" '
           f'letter-spacing="{-0.01 * sz:.2f}" fill="{ring}">'
           f'<tspan font-weight="600">Selvara</tspan><tspan font-weight="300">OS</tspan></text></svg>')
    with tempfile.TemporaryDirectory() as td:
        sp, pp = os.path.join(td, "l.svg"), os.path.join(td, "l.png")
        open(sp, "w").write(svg)
        subprocess.run(["rsvg-convert", "-w", str(W), "-h", str(H), "-o", pp, sp], check=True)
        a = np.asarray(Image.open(pp).convert("RGBA"), np.float32)[..., 3] / 255.0
    _LOGO[key] = a
    return a


_CACHE = {}


# ---------------------------------------------------------------- designs
def leaves_geometry(seed=5):
    """Five leaf blades sweeping up from the lower left, front to back = last to first."""
    rng = np.random.default_rng(seed)
    specs = [
        # base, tip, width, bend, asym
        ((-700, 1700), (2500, 260), 520, 0.06, 0.12),
        ((-200, 2550), (3350, 820), 600, 0.05, -0.06),
        ((1100, 3150), (4300, 1350), 680, 0.04, 0.08),
    ]
    leaves = []
    for i, (b, t, w, bend, asym) in enumerate(specs):
        leaves.append(dict(base=np.array(b, float), tip=np.array(t, float), w=w * rng.uniform(0.95, 1.05),
                           bend=bend, asym=asym, k=int(rng.choice([1, 1, 2])), ph=rng.uniform(0, TAU)))
    return leaves


def render_leaves(theme, W, H, t=0.0, geo=None, seed=5, logo=True):
    T = {k: (lin(v) if isinstance(v, str) else v) for k, v in THEMES[theme].items()}
    T["logo_hex"] = THEMES[theme]["logo"]
    g = geo or leaves_geometry(seed)
    s = W / REF_W
    ang = TAU * t
    light = (0.55 + 0.25 * np.cos(ang), -0.75 + 0.15 * np.sin(ang), 0.55)
    key = ("leaves", id(g), W, H)
    layers = _CACHE.get(key)
    if layers is None:
        layers = _leaf_layers(g, W, H, s)
        _CACHE.clear()
        _CACHE[key] = layers
    img = composite(layers, W, H, T, light, seed)
    if logo:
        a = logo_layer(W, H, T, 694, 1060, 120)
        img = img * (1 - a[..., None] * T["logo_op"]) + T["logo"] * (a[..., None] * T["logo_op"])
    return img


def _leaf_layers(g, W, H, s):
    layers = []
    for i, lf in enumerate(g):
        tip = lf["tip"]
        poly, mid = leaf_polygon(lf["base"], tip, lf["w"], lf["bend"], lf["asym"])
        m = poly_mask(poly, W, H)
        rib = polyline_mask(mid[4:-4], W, H, 3)
        dmid = cv2.distanceTransform((rib < 0.5).astype(np.uint8), cv2.DIST_L2, cv2.DIST_MASK_PRECISE)
        # folded leaf: two planes rising to a ridge along the midrib
        fold = np.clip(1 - dmid / (lf["w"] * 1.15 * s), 0, 1) * lf["w"] * 0.45 * s
        h, dist = height_field(m, 90 * s, fold * m)
        mix = smoothstep(0, 1, (np.arange(W, dtype=np.float32)[None, :] / W)) * np.ones((H, 1), np.float32)
        layers.append(dict(mask=m, h=h, dist=dist, rim=1.0 - 0.15 * (len(g) - 1 - i), inner=110, mix=mix * 0.6))
    return layers


def rings_geometry(seed=9):
    rng = np.random.default_rng(seed)
    cx, cy = 3050.0, 1700.0
    radii = []
    r = 160.0
    while r < 3600:
        radii.append(r)
        r += rng.uniform(120, 260) * (1 + r / 3000)
    return dict(cx=cx, cy=cy, radii=radii[::-1], seeds=rng.integers(1 << 30, size=len(radii)))


def render_rings(theme, W, H, t=0.0, geo=None, seed=9, logo=True):
    T = {k: (lin(v) if isinstance(v, str) else v) for k, v in THEMES[theme].items()}
    T["logo_hex"] = THEMES[theme]["logo"]
    g = geo or rings_geometry(seed)
    s = W / REF_W
    ang = TAU * t
    light = (-0.50 + 0.30 * np.cos(ang), -0.70 + 0.20 * np.sin(ang), 0.55)
    key = ("rings", id(g), W, H)
    layers = _CACHE.get(key)
    if layers is None:
        layers = []
        n = len(g["radii"])
        for i, (r, sd) in enumerate(zip(g["radii"], g["seeds"])):
            m = poly_mask(ring_polygon(g["cx"], g["cy"], r, int(sd)), W, H)
            h, dist = height_field(m, 70 * s)
            mix = np.full((H, W), i / max(1, n - 1), np.float32)
            layers.append(dict(mask=m, h=h, dist=dist, rim=0.55 + 0.45 * i / n, inner=40, mix=mix))
        _CACHE.clear()
        _CACHE[key] = layers
    img = composite(layers, W, H, T, light, seed)
    if logo:
        a = logo_layer(W, H, T, 694, 1060, 120)
        img = img * (1 - a[..., None] * T["logo_op"]) + T["logo"] * (a[..., None] * T["logo_op"])
    return img


DESIGNS = {"leaves": (render_leaves, leaves_geometry, 5), "rings": (render_rings, rings_geometry, 9)}


# ---------------------------------------------------------------- more designs
def arc_band(cx, cy, r, w, a0, a1, n=400):
    a = np.linspace(a0, a1, n)
    outer = np.stack([cx + (r + w / 2) * np.cos(a), cy + (r + w / 2) * np.sin(a)], 1)
    inner = np.stack([cx + (r - w / 2) * np.cos(a[::-1]), cy + (r - w / 2) * np.sin(a[::-1])], 1)
    cap = lambda ang, rev: np.stack([cx + r * np.cos(ang) + w / 2 * np.cos(ang + np.linspace(0, np.pi, 40) * (1 if rev else -1) + (0 if rev else np.pi)),
                                     cy + r * np.sin(ang) + w / 2 * np.sin(ang + np.linspace(0, np.pi, 40) * (1 if rev else -1) + (0 if rev else np.pi))], 1)
    return np.concatenate([outer, cap(a1, True), inner, cap(a0, False)])


def blob(cx, cy, rx, ry, rot, seed, n=360):
    rng = np.random.default_rng(seed)
    th = np.linspace(0, TAU, n, endpoint=False)
    w = 1 + sum(rng.normal(0, 0.05 / k) * np.cos(k * th + rng.uniform(0, TAU)) for k in range(2, 5))
    x, y = rx * w * np.cos(th), ry * w * np.sin(th)
    c, si = np.cos(rot), np.sin(rot)
    return np.stack([cx + x * c - y * si, cy + x * si + y * c], 1)


def geo_arcs(seed=13):
    # the SelvaraOS mark, huge and cropped: three arcs and the seed
    cx, cy, k = 2900.0, 1350.0, 13.0
    shapes = []
    for r, st, span in ((70, -30, np.degrees(380 / 70)), (52, 60, np.degrees(280 / 52)), (34, 150, np.degrees(180 / 34))):
        a = np.linspace(np.radians(st), np.radians(st + span), 500)
        line = np.stack([cx + r * k * np.cos(a), cy + r * k * np.sin(a)], 1)
        shapes.append(dict(line=line, width=12 * k, bevel=150, inner=120))
    shapes.append(dict(poly=blob(cx, cy, 13 * k, 13 * k, 0, 1), bevel=170, inner=90))
    return dict(shapes=shapes, light=(0.55, -0.70, 0.55), swing=(0.25, 0.15))


def geo_hills(seed=17):
    rng = np.random.default_rng(seed)
    shapes = []
    xs = np.linspace(-300, REF_W + 300, 500)
    for i in range(6):
        base = 520 + i * 280
        y = np.full_like(xs, base, dtype=float)
        for k in range(1, 6):
            y += rng.normal(0, 150 / k) * np.sin(TAU * k * xs / REF_W * rng.uniform(0.6, 1.2) + rng.uniform(0, TAU))
        poly = np.concatenate([np.stack([xs, y], 1), [[REF_W + 300, REF_H + 400], [-300, REF_H + 400]]])
        shapes.append(dict(poly=poly, bevel=140, inner=140))
    return dict(shapes=shapes, light=(0.35, -0.85, 0.50), swing=(0.30, 0.10), rim=0.55)


def geo_rosette(seed=19):
    rng = np.random.default_rng(seed)
    cx, cy = 3700.0, 2350.0
    angs = np.radians(np.linspace(-175, -95, 8)) + rng.normal(0, 0.03, 8)
    order = np.argsort(rng.random(8))
    shapes = []
    for i in order:
        L = rng.uniform(2300, 3100)
        tip = np.array([cx + L * np.cos(angs[i]), cy + L * np.sin(angs[i])])
        poly, mid = leaf_polygon((cx, cy), tip, rng.uniform(300, 380), rng.normal(0, 0.05), rng.normal(0, 0.08))
        shapes.append(dict(poly=poly, mid=mid, w=340, bevel=90, inner=110))
    return dict(shapes=shapes, light=(-0.45, -0.80, 0.55), swing=(0.30, 0.15))


def geo_fern(seed=23):
    def curl(cx, cy, a, b, th0, th1, w0, w1, rot):
        th = np.linspace(th0, th1, 700)
        r = a * np.exp(b * th)
        c, si = np.cos(rot), np.sin(rot)
        x, y = r * np.cos(th), r * np.sin(th)
        mid = np.stack([cx + x * c - y * si, cy + x * si + y * c], 1)
        tg = np.gradient(mid, axis=0)
        tg /= np.linalg.norm(tg, axis=1, keepdims=True)
        nm = np.stack([-tg[:, 1], tg[:, 0]], 1)
        w = np.linspace(w0, w1, len(th))[:, None]
        tipc = mid[0] + np.stack([np.cos(np.linspace(0, TAU, 60)), np.sin(np.linspace(0, TAU, 60))], 1) * w0
        return np.concatenate([mid + nm * w, (mid - nm * w)[::-1]]), tipc
    shapes = []
    for (cx, cy, a, rot, s) in ((2700, 980, 60, 0.4, 1.0), (1200, 1650, 34, 2.6, 0.62)):
        band, knob = curl(cx, cy, a * s, 0.20, 0.0, 4.6 * np.pi, 34 * s, 150 * s, rot)
        shapes.append(dict(poly=band, bevel=110 * s, inner=90))
        shapes.append(dict(poly=knob, bevel=60 * s, inner=60))
    return dict(shapes=shapes, light=(0.50, -0.75, 0.55), swing=(0.30, 0.20))


def geo_pebbles(seed=29):
    rng = np.random.default_rng(seed)
    spec = [(2500, 1550, 820, 560, -0.3), (3350, 950, 600, 430, 0.5), (1650, 2050, 700, 480, 0.2),
            (3500, 1950, 520, 380, -0.6), (2900, 2250, 560, 360, 0.1), (900, 2350, 520, 330, -0.2)]
    shapes = [dict(poly=blob(x, y, rx, ry, r, int(rng.integers(1 << 30))), bevel=min(rx, ry) * 0.9, inner=160)
              for x, y, rx, ry, r in spec]
    return dict(shapes=shapes, light=(0.45, -0.80, 0.55), swing=(0.35, 0.15))


def make_render(geo_fn, seed):
    def render(theme, W, H, t=0.0, geo=None, seed=seed, logo=True):
        T = {k: (lin(v) if isinstance(v, str) else v) for k, v in THEMES[theme].items()}
        T["logo_hex"] = THEMES[theme]["logo"]
        g = geo or geo_fn(seed)
        s = W / REF_W
        lx, ly, lz = g["light"]
        sw = g["swing"]
        light = (lx + sw[0] * np.cos(TAU * t) - sw[0], ly + sw[1] * np.sin(TAU * t), lz)
        key = (geo_fn.__name__, id(g), W, H)
        layers = _CACHE.get(key)
        if layers is None:
            layers = []
            n = len(g["shapes"])
            for i, sh in enumerate(g["shapes"]):
                m = polyline_mask(sh["line"], W, H, sh["width"]) if "line" in sh else poly_mask(sh["poly"], W, H)
                fold = None
                if "mid" in sh:
                    rib = polyline_mask(sh["mid"][4:-4], W, H, 3)
                    dmid = cv2.distanceTransform((rib < 0.5).astype(np.uint8), cv2.DIST_L2, cv2.DIST_MASK_PRECISE)
                    fold = np.clip(1 - dmid / (sh["w"] * 1.15 * s), 0, 1) * sh["w"] * 0.45 * s * m
                h, dist = height_field(m, sh["bevel"] * s, fold)
                mix = np.full((H, W), i / max(1, n - 1), np.float32)
                layers.append(dict(mask=m, h=h, dist=dist, rim=g.get("rim", 1.0) * (0.7 + 0.3 * i / max(1, n - 1)), inner=sh["inner"], mix=mix * 0.7))
            _CACHE.clear()
            _CACHE[key] = layers
        img = composite(layers, W, H, T, light, seed)
        if logo:
            a = logo_layer(W, H, T, 694, 1060, 120)
            img = img * (1 - a[..., None] * T["logo_op"]) + T["logo"] * (a[..., None] * T["logo_op"])
        return img
    return render


for _name, _fn, _sd in (("arcs", geo_arcs, 13), ("hills", geo_hills, 17), ("rosette", geo_rosette, 19),
                        ("fern", geo_fern, 23), ("pebbles", geo_pebbles, 29)):
    DESIGNS[_name] = (make_render(_fn, _sd), _fn, _sd)


def finish(img, theme, seed, W, H):
    rng = np.random.default_rng(seed + 77)
    return to_srgb8(img, rng, THEMES[theme]["grain"])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default=",".join(DESIGNS))
    ap.add_argument("--theme", default="dark,light")
    ap.add_argument("--preview", action="store_true")
    ap.add_argument("--animated", action="store_true")
    ap.add_argument("--fps", type=int, default=30)
    ap.add_argument("--seconds", type=int, default=20)
    ap.add_argument("--video-size", default="2560x1440")
    out = os.path.dirname(os.path.abspath(__file__))
    a = ap.parse_args()
    only = [d for d in a.only.split(",") if d in DESIGNS]
    themes = a.theme.split(",")
    if a.animated:
        W, H = map(int, a.video_size.split("x"))
        os.makedirs(f"{out}/animated3d", exist_ok=True)
        for d in only:
            fn, geom, sd = DESIGNS[d]
            geo = geom(sd)
            for th in themes:
                path = f"{out}/animated3d/selvara-{d}-{th}.mp4"
                p = subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
                                      "-s", f"{W}x{H}", "-r", str(a.fps), "-i", "-", "-c:v", "libx264",
                                      "-preset", "slow", "-crf", "18", "-pix_fmt", "yuv420p",
                                      "-movflags", "+faststart", path], stdin=subprocess.PIPE)
                t0 = time.time()
                nfr = a.fps * a.seconds
                for i in range(nfr):
                    p.stdin.write(finish(fn(th, W, H, i / nfr, geo), th, sd, W, H).tobytes())
                p.stdin.close()
                p.wait()
                print(f"animated {d}-{th}: {time.time() - t0:.0f}s", flush=True)
        return
    W, H = (1920, 1080) if a.preview else (REF_W, REF_H)
    sub = "preview3d" if a.preview else "static3d"
    os.makedirs(f"{out}/{sub}", exist_ok=True)
    tiles = []
    for d in only:
        fn, geom, sd = DESIGNS[d]
        for th in themes:
            t0 = time.time()
            im = finish(fn(th, W, H), th, sd, W, H)
            ext = "jpg" if a.preview else "png"
            path = f"{out}/{sub}/selvara-{d}-{th}.{ext}"
            Image.fromarray(im).save(path, quality=92) if a.preview else Image.fromarray(im).save(path, optimize=True)
            tiles.append(im)
            print(f"{sub} {d}-{th}: {time.time() - t0:.1f}s", flush=True)
    if a.preview:
        cols = len(themes)
        sheet = np.zeros((540 * len(only), 960 * cols, 3), np.uint8)
        for i, im in enumerate(tiles):
            r, c = divmod(i, cols)
            sheet[r * 540:(r + 1) * 540, c * 960:(c + 1) * 960] = cv2.resize(im, (960, 540), interpolation=cv2.INTER_AREA)
        Image.fromarray(sheet).save(f"{out}/{sub}/contact-sheet.jpg", quality=90)


if __name__ == "__main__":
    main()
