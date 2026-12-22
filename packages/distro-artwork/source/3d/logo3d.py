# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""SelvaraOS logo as a 3D mesh: round tubes along the three arcs, hemispherical
end caps, sphere in the centre. Geometry matches the master SVG exactly.

Units: 1 unit = 1 SVG viewBox unit (logo is 150 units across). Y is up,
the logo faces +Z, its back sits on z = 0.
"""
import numpy as np
import trimesh

ARCS = [
    (70.0, -30.0, np.degrees(380.0 / 70.0)),
    (52.0, 60.0, np.degrees(280.0 / 52.0)),
    (34.0, 150.0, np.degrees(180.0 / 34.0)),
]
TUBE = 5.0
DOT = 12.0
SEG_ARC = 256
SEG_RING = 48


def svg_to_3d(x, y, z):
    # SVG: y down, centre (100,100) -> 3D: y up, centre at origin
    return np.stack([x, -y, z], -1)


def tube(r, start_deg, span_deg):
    th = np.radians(np.linspace(start_deg, start_deg + span_deg, SEG_ARC))
    ph = np.linspace(0, 2 * np.pi, SEG_RING, endpoint=False)
    T, P = np.meshgrid(th, ph, indexing="ij")
    rad = r + TUBE * np.cos(P)
    x = rad * np.cos(T)
    y = rad * np.sin(T)
    z = TUBE + TUBE * np.sin(P)
    v = svg_to_3d(x, y, z).reshape(-1, 3)
    faces = []
    n = SEG_RING
    for i in range(SEG_ARC - 1):
        for j in range(n):
            a = i * n + j
            b = i * n + (j + 1) % n
            c = (i + 1) * n + j
            d = (i + 1) * n + (j + 1) % n
            faces += [[a, c, b], [b, c, d]]
    body = trimesh.Trimesh(v, np.array(faces), process=True)
    caps = []
    for ang in (start_deg, start_deg + span_deg):
        a = np.radians(ang)
        s = trimesh.creation.icosphere(subdivisions=4, radius=TUBE)
        s.apply_translation(svg_to_3d(r * np.cos(a), r * np.sin(a), TUBE))
        caps.append(s)
    m = trimesh.util.concatenate([body] + caps)
    m.fix_normals()
    return m


def build():
    green = trimesh.visual.material.PBRMaterial(
        baseColorFactor=[47, 174, 133, 255], metallicFactor=0.0, roughnessFactor=0.25, name="SelvaraGreen")
    mint = trimesh.visual.material.PBRMaterial(
        baseColorFactor=[143, 214, 180, 255], metallicFactor=0.0, roughnessFactor=0.2, name="SelvaraMint")
    scene = trimesh.Scene()
    parts = []
    for i, (r, st, sp) in enumerate(ARCS):
        m = tube(r, st, sp)
        m.visual = trimesh.visual.TextureVisuals(material=green)
        scene.add_geometry(m, node_name=f"ring_{i + 1}", geom_name=f"ring_{i + 1}")
        parts.append(m)
    dot = trimesh.creation.icosphere(subdivisions=5, radius=DOT)
    dot.apply_translation([0, 0, DOT])
    dot.visual = trimesh.visual.TextureVisuals(material=mint)
    scene.add_geometry(dot, node_name="dot", geom_name="dot")
    parts.append(dot)
    return scene, parts


if __name__ == "__main__":
    import os
    import sys
    # Output folder: the first argument, or logo3d/ next to this script.
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "logo3d")
    os.makedirs(out, exist_ok=True)
    scene, parts = build()
    scene.export(f"{out}/selvara-logo-3d.glb")
    scene.export(f"{out}/selvara-logo-3d.obj")
    trimesh.util.concatenate(parts).export(f"{out}/selvara-logo-3d.stl")
    b = trimesh.util.concatenate(parts).bounds
    print("bounds", b.round(2), "tris", sum(len(p.faces) for p in parts))
