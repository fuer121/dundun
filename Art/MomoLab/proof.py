import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

out = Path("docs/MomoLab")
codes = ["Old", "A", "B", "C"]
titles = ["原版", "软陶雕塑", "艺术潮玩", "电影角色"]
views = {
    "hero": "站姿",
    "face": "面部",
    "front": "正面",
    "turn": "45°",
    "side": "侧面",
    "low": "蹲底",
    "release": "完成",
    "clay": "灰模",
}


def studio(im, view):
    w, h = im.size
    u = np.linspace(-1, 1, w, dtype="f")[None, :]
    v = np.linspace(0, 1, h, dtype="f")[:, None]
    a = np.asarray(im.getchannel("A")) > 128
    light = (
        14 * np.exp(-1.7 * u * u - (v - 0.56) ** 2 * 3)
        + 13 * np.exp(-(((v - 0.85) / 0.27) ** 2))
        - 6 * v
    )
    if view != "face":
        light -= (40 if view == "low" else 32) * np.exp(
            -(((u - 0.04) / 0.52) ** 2) - ((v - 0.958) / 0.034) ** 2
        )
        for part in (
            [slice(0, w // 2), slice(w // 2, w)] if view != "side" else [slice(0, w)]
        ):
            y, x = np.nonzero(a[int(0.91 * h) :, part])
            y += int(0.91 * h)
            x += part.start
            end = y.max()
            cx = np.mean(x[y > end - 0.012 * h])
            light -= 87 * np.exp(
                -(((u - 2 * cx / w + 1) / 0.213) ** 2)
                - ((v - end / h + 0.003) / 0.011) ** 2
            )
    bg = Image.fromarray(
        np.uint8(np.clip(np.stack([light + 196, light + 207, light + 219], 2), 0, 255))
    )
    bg.paste(im, mask=im.getchannel("A"))
    return bg


def exports(code):
    for view in views:
        p = out / code / (view + ".png")
        im = Image.open(p)
        print(p, im.size, im.getbbox())
        assert im.getbbox()[2] < im.width
        studio(im, view).save(p.with_suffix(".jpg"), quality=95, subsampling=0)
        if view in ("hero", "low"):
            im.resize((360, 480), 1).save(p.with_name(view + "-phone.webp"), quality=89)
            im.resize((132, 176), 1).quantize(256).save(
                p.with_name(view + "-watch.png")
            )


def sheet(name, rows):
    w = 510
    h = 104 + sum(510 if view == "face" else 680 for view in rows)
    im = Image.new("RGB", (w * 4 + 30, h + 12), "#f7f9fb")
    d = ImageDraw.Draw(im)
    for i, c in enumerate(codes):
        x = 6 + (w + 6) * i
        d.text(
            (x + 16, 31),
            ["00", "A", "B", "C"][i],
            font=ImageFont.truetype(
                "/System/Library/Fonts/Avenir Next.ttc", 36, index=2
            ),
            fill="#027a73",
        )
        d.text(
            (x + 84, 33),
            titles[i],
            font=ImageFont.truetype(
                "/System/Library/Fonts/Hiragino Sans GB.ttc", 32, index=1
            ),
            fill="#182e3f",
        )
        y = 97
        for view in rows:
            a = Image.open(out / c / (view + ".jpg"))
            a = a.resize((510, 510 if view == "face" else 680), 1)
            im.paste(a, (x, y))
            y += a.height
    im.save(out / (name + ".jpg"), quality=94, subsampling=0)


def animation():
    frames = []
    for i in range(1, 73, 2):
        frame = Image.new("RGB", (720, 320))
        for j, c in enumerate("ABC"):
            a = Image.open(f".build/lab/{c}/{i:02d}.png")
            frame.paste(studio(a, "hero"), (240 * j, 0))
        frames.append(frame)
    frames[0].save(
        out / "Motion.webp",
        save_all=True,
        append_images=frames[1:],
        duration=[67, 66, 67] * 12,
        loop=0,
        quality=88,
    )


if __name__ == "__main__":
    for code in sys.argv[1:]:
        exports(code)
    if len(sys.argv) == 1:
        sheet("Lineup", ["hero", "face"])
        sheet("Sculpt", ["front", "turn", "side", "clay"])
        sheet("Acting", ["hero", "low", "release"])
        animation()
