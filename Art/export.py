"""Package Cycles renders. Run from a development venv; nothing here ships."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / '.build' / 'poses'
NAMES = ('momo', 'bunny', 'capy', 'shiba', 'duck', 'panda', 'tabby', 'kai', 'sunny')
LANCZOS = Image.Resampling.LANCZOS


def poses(name):
    sources = [Image.open(OUT / name / f'{i}.png').convert('RGBA') for i in range(20 if name == 'momo' else 17)]
    assert len({im.size for im in sources}) == 1, f'Mixed render sizes for {name}'
    boxes = [im.getbbox() for im in sources]
    w, h = sources[0].size
    assert all(x > 0 and y > 0 and r < w and b < h for x, y, r, b in boxes), f'Clipped pose: {name}'
    assert max(b[3] for b in boxes) - min(b[3] for b in boxes) <= 1, f'Foot drift: {name}'
    assert boxes[16][1] - boxes[0][1] > h * .13, f'Missing depth: {name}'
    for platform in ('Phone', 'Watch'):
        folder = ROOT / platform / 'Poses' / name
        folder.mkdir(parents=True, exist_ok=True)
        for index, im in enumerate(sources if platform == 'Phone' else sources[:17]):
            if platform == 'Phone':
                # Extra bits for the still frame shown on the dashboard.
                im.resize((360,480), LANCZOS).save(folder / f'{index}.webp', quality=89 if index == 0 else 80, method=5)
            else:
                small = im.resize((132,176), LANCZOS)
                small.quantize(colors=256, method=Image.Quantize.FASTOCTREE).save(folder / f'{index}.png', optimize=True)
        print(platform, name, sum(p.stat().st_size for p in folder.iterdir()), 'bytes')
    # One high quality portrait also serves as the small avatar in the picker.
    portrait = Image.open(OUT / f'portrait-{name}.png').convert('RGBA')
    left, top, right, _ = portrait.getbbox()
    assert 0 < left < right < portrait.width and top > 0, f'Clipped portrait: {name}'
    portrait.save(ROOT/'Phone'/'Poses'/name/'portrait.webp', quality=92, method=5)


def preview():
    # Contact animation is for the design notes, not an app resource.
    frames = []
    sequence = list(range(17)) + list(range(15,-1,-1)) + [17,18,19]
    for frame in sequence:
        i = frame if frame < 17 else 0
        canvas = Image.new('RGB',(600,774),'#EBF6FA')
        for j,name in enumerate(NAMES):
            x, y = 100 + j%3*200, j//3*258+13
            shadow = Image.new('L', (144,28))
            draw=ImageDraw.Draw(shadow)
            draw.ellipse((16,5,124,17),fill=45)
            draw.ellipse((22,7,70,14),fill=100)
            draw.ellipse((67,11,108,18),fill=100)
            canvas.paste('#1B5263',(x-72,y+212,x+72,y+240),shadow.filter(ImageFilter.GaussianBlur(3)))
            pose = Image.open(ROOT/'Phone'/'Poses'/name/f'{frame if name == "momo" else i}.webp').convert('RGBA').resize((174,232),LANCZOS)
            canvas.paste(pose,(x-87,y),pose)
        frames.append(canvas)
    timing = [830,50,40,40,30,30,20,20,20,20,20,30,30,30,40,50,140]
    frames[0].save(ROOT/'docs'/'Squat.gif', save_all=True, append_images=frames[1:],
                   duration=timing+timing[-2:0:-1]+[60,50,80,50], loop=0, optimize=True)


if __name__ == '__main__':
    for name in NAMES: poses(name)
    preview()
