import os
import sys
from math import cos, pi, radians, sin, sqrt
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector as V

root = Path(__file__).resolve().parent
sys.path.insert(0, str(root.parent))
import studio as st
from studio import band, cord, egg, loft, node

T = pi * 2


def rgb(h):
    return np.array([((i / 255 + 0.055) / 1.055) ** 2.4 for i in bytes.fromhex(h)])


def mat(name, h, r=0.6, kind="", scale=0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    n = m.node_tree.nodes
    link = m.node_tree.links.new
    b = n["Principled BSDF"]
    b.inputs[0].default_value = (*rgb(h), 1)
    b.inputs["Roughness"].default_value = r
    if kind == "metal":
        b.inputs["Metallic"].default_value = 0.74
    if kind in ("knit", "nap"):
        b.inputs["Sheen Weight"].default_value = (
            0.19 if kind == "knit" else [0.065, 0.015, 0.15][k]
        )
    if kind in ("skin", "nap"):
        b.inputs["Subsurface Weight"].default_value = [0.085, 0.018, 0.11][k]
        b.inputs["Subsurface Scale"].default_value = 0.033
    if scale:
        uv = n.new("ShaderNodeTexCoord")
        tex = n.new("ShaderNodeTexNoise")
        tex.inputs["Scale"].default_value = scale
        tex.inputs["Detail"].default_value = 2
        link(uv.outputs["Object"], tex.inputs[0])
        height = tex.outputs[0]
        if kind == "knit":
            w = n.new("ShaderNodeTexWave")
            w.inputs["Scale"].default_value = scale * 0.17
            w.inputs["Distortion"].default_value = 1.6
            link(uv.outputs["Object"], w.inputs[0])
            mix = n.new("ShaderNodeMath")
            mix.operation = "MULTIPLY"
            link(height, mix.inputs[0])
            link(w.outputs[0], mix.inputs[1])
            height = mix.outputs[0]
        bump = n.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = 0.23
        bump.inputs["Distance"].default_value = (
            0.005 if kind == "knit" else [0.004, 0.001, 0.002][k]
        )
        link(height, bump.inputs["Height"])
        link(bump.outputs[0], b.inputs["Normal"])
    return m


def grid(name, parent, P, m, loop=False, sub=0):
    rows, n = P.shape[:2]
    idx = np.arange((rows - 1) * n).reshape(rows - 1, n)
    j = idx if loop else idx[:, :-1]
    u = j + 1 - (j % n == n - 1) * n
    data = bpy.data.meshes.new(name)
    data.from_pydata(
        P.reshape(-1, 3).tolist(),
        [],
        np.stack([j, u, u + n, j + n], -1).reshape(-1, 4).tolist(),
    )
    data.polygons.foreach_set("use_smooth", np.ones(len(data.polygons), bool))
    data.update()
    o = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(o)
    o.parent = parent
    data.materials.append(m)
    if sub:
        mod = o.modifiers.new("Fair surface", "SUBSURF")
        mod.levels = mod.render_levels = sub
    return o


def key(o, label, P, track):
    if not o.data.shape_keys:
        o.shape_key_add(name="Rest")
    sh = o.shape_key_add(name=label, from_mix=False)
    sh.data.foreach_set("co", np.asarray(P, np.float32).ravel())
    for f, v in track:
        sh.value = v
        sh.keyframe_insert(data_path="value", frame=f)


press = [(1, 0), (9, 0.06), (27, 0.95), (34, 1), (50, 0), (72, 0)]
relief = [(1, 0), (44, 0), (55, 1), (62, 0.91), (72, 0)]
blink = [(1, 0), (5, 0), (7, 1), (9, 0), (49, 0), (52, 1), (55, 0), (72, 0)]


def stack(x, y, z):
    return np.stack(np.broadcast_arrays(x, y, z), -1)


def smooth(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)


def paint(o, colors):
    a = o.data.color_attributes.new(name="Pigment", type="FLOAT_COLOR", domain="POINT")
    a.data.foreach_set(
        "color",
        np.column_stack([colors.reshape(-1, 3), np.ones(colors.size // 3)])
        .astype("f")
        .ravel(),
    )
    m = o.data.materials[0]
    n = m.node_tree.nodes
    v = n.new("ShaderNodeVertexColor")
    v.layer_name = "Pigment"
    m.node_tree.links.new(v.outputs[0], n["Principled BSDF"].inputs[0])


def tint(c, h, t):
    return c + (rgb(h) - c) * np.asarray(t)[..., None]


def mouth(x, p=0, q=0):
    w = [0.215, 0.19, 0.283][k] - 0.09 * p + 0.035 * q
    t = x / w
    return t, -0.455 + [0.032, 0.018, 0.057][k] * t * t * (1 - p) + (
        [0.024, 0.048, 0.041][k] + q * 0.032
    ) * t * (1 - p) + q * 0.021 - 0.012 * p


def width(z):
    h = z / H
    return (
        W
        * np.maximum(0.00001, 1 - abs(h) ** [2.22, 2.66, 2.05][k])
        ** [0.47, 0.39, 0.51][k]
        * (
            1
            + [0.08, 0.012, 0.135][k] * h
            + 0.055 * np.exp(-(((h + 0.38) / 0.28) ** 2))
        )
    )


def depth(x, z, p=0, q=0):
    a = abs(x)
    h = z / H
    u = x / width(z)

    def g(cx, cz, w, l):
        return np.exp(-(((a - cx) / w) ** 2) - ((z - cz) / l) ** 2)

    base = (
        -D
        * np.sqrt(np.maximum(0.00001, 1 - h * h))
        * np.maximum(0, 1 - abs(u) ** [2.1, 2.6, 2.18][k]) ** 0.5
    )
    t, line = mouth(x, p, q)
    d = z - line
    form = (
        0.091 * g(X, E, 0.173, 0.132)
        - 0.055 * g(X, E + 0.149, 0.235, 0.1)
        - [0.22, 0.17, 0.31][k] * g(0, -0.392, 0.48, 0.32)
        - (0.103 + 0.024 * p + 0.033 * q) * g(0.41, -0.245 + 0.03 * q, 0.22, 0.186)
        - 0.07 * g(0, -0.123, 0.097, 0.16)
        - 0.074 * g(0, -0.59, 0.32, 0.19)
    )
    lip = np.exp(-(t**8))
    form += lip * (
        0.036 * np.exp(-((d / 0.026) ** 2))
        - 0.029 * np.exp(-(((d + 0.058) / 0.042) ** 2))
        - 0.021 * np.exp(-(((d - 0.048) / 0.034) ** 2))
    ) + 0.041 * np.exp(-(((abs(t) - 1) / 0.16) ** 2) - (d / 0.048) ** 2)
    return base + form * smooth((1 - abs(u)) / 0.21) * smooth((1 - abs(h)) / 0.17)


def skull():
    a, z = np.meshgrid(
        np.linspace(-pi, pi, 384, endpoint=False),
        np.linspace(-H + 0.00001, H - 0.00001, 221),
    )
    x = width(z) * np.sin(a)
    front = np.cos(a) > 0

    def shell(p=0, q=0):
        return stack(
            x,
            np.where(
                front,
                depth(x, z, p, q),
                -0.96 * D * np.sqrt(1 - (z / H) ** 2) * np.cos(a),
            ),
            z,
        )

    o = grid(
        "01 • Cranial vault / cheek / muzzle",
        head,
        shell(),
        mat("Hand burnished slip", furHex, 0.63, "nap", [37, 110, 87][k]),
        True,
    )
    key(o, "Masseter • compression", shell(1), press)
    key(o, "Zygomatic lift", shell(0, 1), relief)
    top = [0.364, 0.29, 0.365][k] - 0.119 * np.exp(-((x / 0.157) ** 2)) + 0.023 * x
    side = (
        [0.709, 0.686, 0.61][k]
        - 0.175 * ((z + 0.07) / 0.52) ** 2
        - 0.09 * np.exp(-(((z + 0.25) / 0.107) ** 2))
    )
    dist = np.minimum(top - z, side - abs(x))
    dist = np.maximum(
        dist,
        0.46 * (1 - (x / [0.557, 0.588, 0.481][k]) ** 2 - ((z + 0.401) / 0.345) ** 2),
    )
    mask = smooth(0.5 + dist / [0.065, 0.032, 0.048][k]) * front
    col = tint(rgb(furHex), skinHex, mask)
    col = tint(
        col,
        "D05F44",
        0.48
        * mask
        * np.exp(-(((abs(x) - 0.49) / 0.154) ** 2) - ((z + 0.23) / 0.114) ** 2),
    )
    col = tint(
        col,
        "8B402F",
        0.57 * mask * np.exp(-(((abs(x) - X) / 0.188) ** 2) - ((z - E) / 0.131) ** 2),
    )
    paint(o, col)

    def slit(p=0, q=0):
        t, v = np.meshgrid(np.linspace(-1, 1, 73), np.linspace(-1, 1, 9))
        x = t * ([0.215, 0.19, 0.283][k] - 0.09 * p + 0.035 * q)
        z = mouth(x, p, q)[1] + v * (0.014 + 0.008 * p + 0.022 * q) * np.sqrt(1 - t * t)
        return stack(x, depth(x, z, p, q) - 0.003, z)

    o = grid("Recessed lip aperture", head, slit(), ink)
    key(o, "Purse", slit(1), press)
    key(o, "Exhale", slit(0, 1), relief)


def eyes(s):
    w = [0.133, 0.125, 0.152][k]
    cx = s * X
    ez = E + s * 0.007

    def socket(lid=0, p=0, q=0, b=0):
        u, v = np.meshgrid(
            np.linspace(-1, 1, 111), np.linspace(0, 1, 13 if lid else 65)
        )
        x = cx + w * u
        f = np.sqrt(1 - u * u)
        mid = ez + u * s * ([-0.01, 0.002, 0.013][k] + 0.02 * p)
        hi = (
            [0.057, 0.029, 0.076][k]
            + s * 0.009
            - [0.044, 0.019, 0.046][k] * p
            - 0.008 * q
        ) * f
        lo = (-[0.082, 0.068, 0.095][k] + 0.014 * p + 0.018 * q) * f
        if lid:
            edge = (hi if lid == 1 else lo) * (1 - b) - 0.029 * f * b
            z = mid + edge + lid * v * (0.057 + 0.072 * b) * f
            y = (
                depth(x, z, p, q)
                - (0.114 * (1 - v) ** 2 + 0.028 * np.sin(pi * v)) * f**1.5
                + 0.009 * v
            )
        else:
            z = mid + ((lo * (1 - v) + hi * v) * (1 - b) - 0.029 * f * b)
            y = (
                depth(x, z, p, q)
                - (0.106 + 0.011 * np.sin(pi * v) * (1 - b)) * f**1.5
                + 0.012 * b
            )
        return stack(x, y, z)

    for lid in [0, 1, -1]:
        m = (
            mat("Optical enamel", "FFF0CD", 0.225)
            if not lid
            else mat("Lid • inner rim", "D18959", 0.61, "skin")
        )
        P = socket(lid)
        o = grid(["Cornea", "Upper fold", "Lower shelf"][lid], head, P, m)
        key(o, "Squint", socket(lid, 1), press)
        key(o, "Satisfied", socket(lid, 0, 1), relief)
        key(o, "Blink", socket(lid, b=1), blink)
        if lid:
            v = np.linspace(0, 1, len(P))[:, None]
            paint(
                o,
                np.broadcast_to(
                    tint(
                        rgb("53281F" if lid == 1 else "99503D"),
                        skinHex,
                        smooth(v * 1.8),
                    ),
                    P.shape,
                ),
            )
        else:
            n = m.node_tree.nodes
            l = m.node_tree.links.new
            uv = n.new("ShaderNodeTexCoord")
            dist = n.new("ShaderNodeVectorMath")
            dist.operation = "DISTANCE"
            flat = n.new("ShaderNodeVectorMath")
            flat.operation = "MULTIPLY"
            flat.inputs[1].default_value = (1, 0, 1)
            l(uv.outputs["Object"], flat.inputs[0])
            l(flat.outputs[0], dist.inputs[0])
            r = [0.078, 0.071, 0.091][k]
            for i, dx, dz in [
                (1, 0.016, -0.005),
                (22, 0.012, 0.004),
                (38, 0.012, 0.004),
                (56, -0.005, 0.01),
                (72, 0.016, -0.005),
            ]:
                d = dist.inputs[1]
                d.default_value = (cx - 0.009 * s + dx, 0, ez - 0.011 + dz)
                d.keyframe_insert("default_value", frame=i)
            ramp = n.new("ShaderNodeValToRGB")
            l(dist.outputs[1], ramp.inputs[0])
            cr = ramp.color_ramp
            cr.elements.remove(cr.elements[1])
            cr.interpolation = "EASE"
            for j, (t, h) in enumerate(
                [
                    (0, "180F17"),
                    (0.65, "160E13"),
                    (0.71, "79432A"),
                    (0.9, "392022"),
                    (0.99, "22171B"),
                    (1.04, "FFEDCE"),
                ]
            ):
                el = cr.elements.new(t * r) if j else cr.elements[0]
                el.color = (*rgb(h), 1)
            l(ramp.outputs[0], n["Principled BSDF"].inputs[0])
            n["Principled BSDF"].inputs["Coat Weight"].default_value = 0.27

    def brow(p=0, q=0):
        u, a = np.meshgrid(
            np.linspace(-1, 1, 35), np.linspace(0, T, 14, endpoint=False), indexing="ij"
        )
        x = s * (X + u * [0.128, 0.147, 0.159][k])
        z = (
            ez
            + [0.174, 0.149, 0.202][k]
            + s * (0.038 + 0.024 * q) * (1 - p)
            - p * 0.054
            + (0.034 - 0.015 * k) * (1 - u * u)
            + u * (-0.014 + 0.076 * p + 0.022 * s)
            + np.sqrt(1 - u * u) * np.sin(a) * [0.032, 0.042, 0.029][k]
        )
        return stack(x, depth(x, z) - 0.006 - 0.031 * np.cos(a) * np.sqrt(1 - u * u), z)

    o = grid("Brow • arch", head, brow(), ink, True, 1)
    key(o, "Draw together", brow(1), press)
    key(o, "Cock", brow(0, 1), relief)


def details():
    tip = mat("Satin cinnamon", ["A45237", "562F29", "8E4535"][k], 0.405, "skin")
    z0 = [-0.223, -0.195, -0.247][k]
    w = [0.121, 0.109, 0.136][k]
    u, v = np.meshgrid(
        np.linspace(-pi, pi, 96, endpoint=False), np.linspace(-pi / 2, pi / 2, 53)
    )
    x = w * np.sin(u) * np.cos(v)
    z = z0 + 0.072 * np.sin(v) - 0.012 * np.cos(u) * np.cos(v) + 0.018 * (x / w) ** 2
    y = (
        depth(x, z)
        + 0.012
        - 0.103 * np.cos(u) * np.cos(v)
        + 0.027
        * np.exp(-(((abs(x) - 0.054) / 0.021) ** 2) - ((z - z0 + 0.033) / 0.016) ** 2)
    )
    grid("Alar wings", head, stack(x, y, z), tip, True)
    for s in [-1, 1]:
        x = 0.052 * s
        z = z0 - 0.033
        egg(
            "Naris",
            head,
            (x, depth(x, z) - 0.063, z),
            (0.021, 0.009, 0.013),
            ink,
            (0, -22 * s, 0),
        )
        eyes(s)
        ear = node(
            "Pinna",
            head,
            (s * (W - 0.019), -0.013, -0.12 + s * 0.024),
            (5, s * 12, s * 21),
        )
        a, v = np.meshgrid(np.linspace(0, T, 72, endpoint=False), np.arange(12))
        r = np.array(
            [0.001, 0.34, 0.54, 0.64, 0.76, 0.89, 0.96, 1, 0.96, 0.81, 0.5, 0.001]
        )[:, None]
        d = np.array(
            [
                -0.043,
                -0.064,
                -0.118,
                -0.187,
                -0.203,
                -0.181,
                -0.137,
                -0.05,
                0.037,
                0.097,
                0.13,
                0.134,
            ]
        )[:, None]
        x = r * np.cos(a) * [0.324, 0.29, 0.344][k] * (1 + 0.12 * np.sin(a))
        z = r * np.sin(a) * [0.324, 0.287, 0.36][k]
        o = grid(
            "Helix / concha",
            ear,
            stack(x, d, z),
            mat("Fired coral", furHex, 0.66, "skin"),
            True,
            2,
        )
        paint(
            o,
            np.broadcast_to(
                np.array(
                    [
                        rgb(h)
                        for h in [
                            "AE4733",
                            "D37555",
                            "E28D69",
                            skinHex,
                            skinHex,
                            "CD714F",
                            furHex,
                            furHex,
                            furHex,
                            furHex,
                            furHex,
                            furHex,
                        ]
                    ]
                )[:, None, :],
                stack(x, d, z).shape,
            ),
        )
        cord(
            "Antihelix",
            ear,
            [
                (s * x, y, z, r)
                for x, y, z, r in [
                    (-0.15, -0.119, -0.08, 0.3),
                    (-0.067, -0.105, -0.015, 1),
                    (-0.018, -0.088, 0.058, 0.93),
                    (0.067, -0.093, 0.049, 0.15),
                ]
            ],
            0.036,
            mat("Shell rose", "DA8360", 0.66, "skin"),
        )


def crown():
    bandmat = mat(
        "Elastic • lagoon", ["168A7F", "006D69", "14877D"][k], 0.78, "knit", 124
    )
    thread = mat("Seafoam thread", "9DECC5", 0.69, "knit", 87)
    cap = node("Sweatband", head, (0, 0, 0), (0, [-4, 2, -2][k], 0))
    a, t = np.meshgrid(np.linspace(-pi, pi, 160, endpoint=False), np.linspace(0, 1, 15))
    z = [0.329, 0.287, 0.357][k] + [0.238, 0.293, 0.204][k] * t + 0.02 * np.sin(a + 0.3)
    rad = 0.051 + 0.018 * np.sin(t * pi) - 0.028 * (np.abs(t * 2 - 1) ** 10)
    x = (width(z) + rad) * np.sin(a)
    y = -(D * np.sqrt(1 - (z / H) ** 2) + rad) * np.cos(a)
    P = stack(x, y, z)
    o = grid("Bias cut elastic", cap, P, bandmat, True, 1)
    o.modifiers.new("Backing", "SOLIDIFY").thickness = 0.083
    mod = o.modifiers.new("Rolled selvedge", "BEVEL")
    mod.width = 0.018
    mod.segments = 3
    for row in (2, 12):
        cord("Bound edge", cap, [tuple(pt) for pt in P[row, ::4]], 0.009, thread, True)
    for i in (-1, 1):
        pt = P[7, 92 + i]
        egg(
            "Two beats",
            cap,
            pt + V((0.006, -0.016, 0.013 * i)),
            (0.023, 0.018, 0.056 + 0.011 * i),
            thread,
            (0, 17, 29),
        )
    for j in range([2, 1, 3][k]):
        x = (j - 0.6) * 0.157
        cord(
            "Swept crown",
            head,
            [
                (x + 0.051, -0.082, 0.673, 1),
                (x, -0.102, H - 0.034, 1),
                (x - 0.09, -0.135, H + 0.063 - 0.035 * j, 0.64),
                (x - 0.22, -0.104, H + 0.093 - 0.053 * j, 0.03),
            ],
            0.13,
            fur,
        )


def build(code):
    global head, k, H, W, D, X, E, fur, ink, furHex, skinHex
    k = "ABC".index(code)
    st.init("momo", 2048, 32)
    sc = st.scene
    sc.frame_end = 72
    sc.render.fps = 30
    H, W, D, X, E = [
        (0.822, 0.862, 0.752, 0.286, -0.018),
        (0.776, 0.931, 0.735, 0.324, -0.062),
        (0.864, 0.812, 0.774, 0.265, 0.001),
    ][k]
    furHex = ["99492B", "542D27", "79381F"][k]
    skinHex = ["F4BA89", "F1AD70", "EFA46B"][k]
    fur = mat("Chestnut velvet", furHex, 0.64, "nap", 79)
    ink = mat("Cacao", "371B1B", 0.57)
    spine = node("Centre", None, (0, 0.02, 1.72))
    head = node("Atlas", spine, (0, -0.055, 1.915), (0, [-5, 4, -6][k], 0))
    skull()
    details()
    crown()
    if "body" in globals():
        body(spine)
    for n, pos, pow, size in [
        ("Softbox", (-3.7, -4.9, 7.45), [920, 860, 925][k], [5.4, 3.7, 4.2][k]),
        ("Sky", (4, -3.7, 4.2), [210, 155, 118][k], 4.5),
        ("Rim", (2, 3, 6.2), [610, 810, 1030][k], 3),
        ("Bounce", (0, -3, 0.42), 57, 3),
    ]:
        o = bpy.data.objects[n]
        o.location = pos
        o.rotation_euler = (
            (V((0, 0, 2.72)) - o.location).to_track_quat("-Z", "Y").to_euler()
        )
        o.data.energy = pow
        o.data.size = size
        o.data.shape = "RECTANGLE"
        o.data.size_y = size * 0.76
    sc.world.node_tree.nodes["Background"].inputs[1].default_value = [0.31, 0.25, 0.19][
        k
    ]
    sc.frame_set(1)
    if os.getenv("SAVE"):
        bpy.context.preferences.filepaths.save_version = 0
        bpy.ops.wm.save_as_mainfile(
            filepath=str(root / (code + ".blend")), compress=True
        )


def sneaker(s, trim):
    base = node("Runner • 02", None, (s * 0.466, 0, 0), (0, 0, s * 12))
    cream = st.cream

    def last(name, rows, m):
        a = np.linspace(0, T, 56, endpoint=False)
        x = np.sin(a)
        y = -np.cos(a)
        P = []
        for z, w, l, cy in rows:
            P.append(
                stack(
                    (x * (1 - 0.112 * y) + s * 0.068 * y * y) * w,
                    cy + y * l,
                    z + 0.046 * np.maximum(-y, 0) ** 5,
                )
            )
        grid(name, base, np.array(P), m, True, 2)

    for z, h, w, m, name in [
        (0, 0.071, 1, st.ink, "Carbon outsole"),
        (0.062, 0.114, 1.02, cream, "EVA rocker"),
    ]:
        last(
            name,
            [
                (z, 0.001, 0.001, -0.15),
                (z, 0.287 * w, 0.472, -0.15),
                (z + 0.008, 0.327 * w, 0.527, -0.15),
                (z + h * 0.77, 0.331 * w, 0.539, -0.15),
                (z + h, 0.31 * w, 0.516, -0.15),
                (z + h, 0.001, 0.001, -0.15),
            ],
            m,
        )
    last(
        "Kid leather quarter",
        [
            (0.13, 0.25, 0.44, -0.146),
            (0.169, 0.316, 0.516, -0.144),
            (0.249, 0.306, 0.497, -0.145),
            (0.305, 0.284, 0.467, -0.134),
            (0.363, 0.24, 0.347, -0.038),
            (0.478, 0.219, 0.281, 0.028),
            (0.481, 0.19, 0.24, 0.02),
            (0.435, 0.159, 0.18, 0.018),
        ],
        st.snow,
    )
    loft(
        "Tongue",
        base,
        [
            (0.284, 0.11, 0.046, 0, -0.452),
            (0.343, 0.15, 0.06, 0, -0.406),
            (0.504, 0.127, 0.048, 0, -0.263),
            (0.522, 0.079, 0.04, 0, -0.246),
        ],
        trim,
    )
    for i in range(3):
        y = -0.479 + i * 0.071
        z = 0.385 + i * 0.049
        cord(
            "Flat lace",
            base,
            [
                (x, y + 0.054 * abs(x / 0.164), z - 0.024 * (x / 0.164) ** 2)
                for x in [-0.164, -0.09, 0, 0.09, 0.164]
            ],
            0.017,
            st.cream,
        )
    for j in [-1, 1]:
        cord(
            "Heel counter",
            base,
            [
                (j * 0.29, -0.304, 0.204, 0.3),
                (j * 0.283, -0.186, 0.235),
                (j * 0.259, -0.09, 0.289),
                (j * 0.225, 0.095, 0.338, 0.42),
            ],
            0.027,
            trim,
        )
    band("Sock", base, (0, 0, 0.489), 0.18, 0.24, cream)


def sweep(points):
    # Parallel sections around a rounded joint, with radius controlled independently of length.
    P = np.array(points)
    d = np.gradient(P[:, :3], axis=0)
    d /= np.linalg.norm(d, axis=1)[:, None]
    a = np.empty_like(d)
    a[0] = np.cross([0, 1, 0], d[0])
    a[0] /= np.linalg.norm(a[0])
    for i in range(1, len(d)):
        a[i] = a[i - 1] - d[i] * np.dot(a[i - 1], d[i])
        a[i] /= np.linalg.norm(a[i])
    b = np.cross(d, a)
    u = np.linspace(0, T, 28, endpoint=False)[:, None]
    return P[:, None, :3] + P[:, None, 3:] * (
        a[:, None, :] * np.cos(u) + b[:, None, :] * np.sin(u)
    )


def body(spine):
    main = mat("Loopback cotton", ["CB5535", "194456", "1B516E"][k], 0.8, "knit", 102)
    trim = mat("Double rib", ["933722", "102F3F", "103653"][k], 0.81, "knit", 144)
    hand = mat("Palm", skinHex, 0.63, "skin", 56)
    pants = mat("Ponte", "233246", 0.76, "knit", 83)
    egg("Nape", spine, (0, 0, 1.038), (0.345, 0.336, 0.41), fur)
    egg("Seat", spine, (0, 0, -0.077), (0.619, 0.427, 0.335), pants)
    a, t = np.meshgrid(np.linspace(0, T, 96, endpoint=False), np.linspace(0, 1, 58))
    z = 1.192 * t - 0.14

    def shell(p):
        r = np.interp(
            t,
            [0, 0.06, 0.15, 0.35, 0.65, 0.8, 0.93, 1],
            [0.573, 0.669, 0.707, 0.663, 0.637, 0.598, 0.448, 0.273],
        )
        r += [0.044, 0.084, -0.028][k] * np.sin(pi * t)
        fold = z + 0.084 * np.sin(3 * a + 0.5) + 0.025 * np.sin(6 * a)
        r += (0.027 + 0.034 * p) * np.sin(29 * fold) * np.exp(
            -(((fold - 0.167) / 0.163) ** 2)
        ) + 0.017 * np.sin(5 * a + z * 4)
        return stack(
            r * np.sin(a),
            -r * 0.735 * np.cos(a) - 0.047 * np.sin(pi * t),
            z - 0.086 * p * t + 0.031 * np.sin(a) * t,
        )

    shirt = grid("Fleece • bias folds", spine, shell(0), main, True, 1)
    key(shirt, "Bunch at hem", shell(1), press)
    loft(
        "Rib waistband",
        spine,
        [
            (-0.194, 0.572, 0.417),
            (-0.18, 0.639, 0.463),
            (-0.056, 0.661, 0.483),
            (-0.043, 0.616, 0.431),
        ],
        trim,
    )
    for j in range(2):
        cord(
            "Folded cowl",
            spine,
            [
                (
                    0.53 * sin(a),
                    0.098 - 0.538 * cos(a) + 0.04 * j,
                    0.968 - 0.143 * cos(a) + j * 0.113 - 0.046 * cos(2 * a),
                    0.98 - 0.25 * cos(a),
                )
                for a in np.arange(20) * T / 20
            ],
            0.169 - 0.032 * j,
            main,
            True,
        )
    for s in (-1, 1):
        x = 0.187 * s
        band(
            "Eyelet",
            spine,
            (x, -0.561, 0.848),
            0.05,
            0.028,
            st.metal,
            (90, 0, 0),
            0.012,
        )
        z = 0.427 + s * 0.056
        cord(
            "Cotton tape",
            spine,
            [
                (x, -0.57, 0.848),
                (x, -0.611, 0.78),
                (x + s * 0.015, -0.599, 0.61),
                (x + s * 0.035, -0.62, z),
            ],
            0.019,
            st.cream,
        )
        band("Ferrule", spine, (x + s * 0.035, -0.62, z), 0.024, 0.082, st.metal)
        sneaker(s, trim)

        def leg(p, s=s):
            ankle = V((s * 0.466, 0, 0.385))
            hip = V((s * 0.318 + 0.061 * (1 - p), 0.02 + 0.621 * p, 1.72 - 0.776 * p))
            axis = hip - ankle
            front = V((s * 0.42, -1, 0))
            bend = (front - axis * front.dot(axis) / axis.length_squared).normalized()
            knee = (hip + ankle) / 2 + bend * sqrt(
                max(0, 0.694**2 - axis.length_squared / 4)
            )
            return sweep(
                [
                    (*(ankle.lerp(knee, t) if t <= 1 else knee.lerp(hip, t - 1)), r)
                    for t, r in [
                        (0.229, 0.156),
                        (0.231, 0.201),
                        (0.287, 0.208),
                        (0.32, 0.246),
                        (0.39, 0.224),
                        (0.644, 0.237),
                        (0.88, 0.231),
                        (1, 0.249),
                        (1.155, 0.259),
                        (1.59, 0.294),
                        (1.91, 0.304),
                        (2, 0.243),
                        (2.12, 0.045),
                    ]
                ]
            )

        o = grid("Jogger • continuous knee", None, leg(0), pants, True, 2)
        key(o, "Flex", leg(1), press)

        def arm(p, s=s):
            sh = V((s * 0.502, 0.014, 0.811 + s * 0.036))
            el = V(
                (
                    s * ([0.746, 0.837, 0.763][k] + 0.075 * p),
                    -0.196 - 0.19 * p,
                    [0.115, 0.207, 0.153][k] + 0.324 * p + s * 0.059,
                )
            )
            wr = V(
                (
                    s * ([0.469, 0.485, 0.387][k] - [0.173, 0.183, 0.102][k] * p),
                    -0.793 - 0.38 * p,
                    [0.253, 0.381, 0.436][k]
                    + [0.715, 0.59, 0.55][k] * p
                    + s * [0.091, 0.041, 0.071][k] * (1 - 0.5 * p),
                )
            )
            d = (wr - el).normalized()
            return (
                sweep(
                    [
                        (*(sh.lerp(el, t) if t <= 1 else el.lerp(wr, t - 1)), r)
                        for t, r in [
                            (-0.2, 0.045),
                            (-0.13, 0.205),
                            (0.044, 0.256),
                            (0.301, 0.264),
                            (0.598, 0.244),
                            (0.81, 0.261),
                            (1, 0.307),
                            (1.22, 0.266),
                            (1.39, 0.239),
                            (1.58, 0.254),
                            (1.72, 0.21),
                            (1.76, 0.165),
                        ]
                    ]
                ),
                wr,
                d,
            )

        o = grid("Raglan • continuous elbow", spine, arm(0)[0], main, True, 2)
        key(o, "Reach", arm(1)[0], press)
        wrist = node("Carpal", spine)
        wrist.rotation_mode = "QUATERNION"
        for f, v in press:
            _, wr, d = arm(v)
            wrist.location = wr
            wrist.rotation_quaternion = d.to_track_quat("Z", "Y") @ __import__(
                "mathutils"
            ).Quaternion((0, 0, 1), s * 1.89)
            st.key(wrist, f, ("location", "rotation_quaternion"))
        band("Cuff", wrist, (0, 0, -0.172), 0.196, 0.149, trim)
        band("Wrist", wrist, (0, 0, -0.037), 0.138, 0.216, hand)
        loft(
            "Palm",
            wrist,
            [
                (-0.022, 0.127, 0.12),
                (0.068, 0.178, 0.159),
                (0.16, 0.189, 0.153),
                (0.233, 0.17, 0.119),
                (0.267, 0.089, 0.081),
            ],
            hand,
        )
        for i in range(4):
            x = (i - 1.5) * 0.075
            egg(
                "Curl",
                wrist,
                (x, -0.063, 0.193 - 0.015 * i),
                (0.067, 0.101, 0.089),
                hand,
            )
        egg(
            "Thenar",
            wrist,
            (-s * 0.116, -0.081, 0.092),
            (0.078, 0.087, 0.139),
            hand,
            (22, -s * 26, 0),
        )
        if s == 1:
            band("Silicone", wrist, (0, 0, -0.034), 0.157, 0.118, st.ink)
            band("Case", wrist, (0, -0.151, -0.027), 0.112, 0.055, st.metal, (90, 0, 0))
            band(
                "OLED",
                wrist,
                (0, -0.184, -0.027),
                0.104,
                0.018,
                st.glass,
                (90, 0, 0),
                0.007,
            )
            cord(
                "Move",
                wrist,
                [
                    (0.064 * cos(t), -0.2, 0.064 * sin(t) - 0.027)
                    for t in np.linspace(0.2, 5, 14)
                ],
                0.01,
                st.mint,
            )
    tail = node("Spring", spine, (0, 0.31, -0.042))
    cord(
        "Whorl",
        tail,
        [
            (0, 0, 0),
            (0.59, 0.386, -0.284),
            (1.037, 0.494, -0.33),
            (1.256, 0.47, 0.031),
            (1.089, 0.273, 0.294),
            (0.941, 0.165, 0.177, 0.89),
            (0.994, 0.148, 0.095, 0.67),
        ],
        0.098,
        fur,
    )
    egg("Tuft", tail, (0.994, 0.148, 0.095), (0.068,) * 3, fur)
    for i, p in press:
        spine.location = (0.061 * (1 - p), 0.02 + 0.621 * p, 1.72 - 0.776 * p)
        spine.rotation_euler.x = radians(2 + 23 * p)
        st.key(spine, i)
    for i, v in [
        (1, 0),
        (10, -0.07),
        (31, 1),
        (36, 1),
        (53, -0.09),
        (60, 0.08),
        (72, 0),
    ]:
        head.rotation_euler.x = radians(-3 - 17 * v)
        head.rotation_euler.y = radians([-5, 4, -6][k] * (1 - v))
        st.key(head, i)
        tail.rotation_euler.x = radians(7 - 16 * v)
        tail.rotation_euler.z = radians(8 * v)
        st.key(tail, i)
