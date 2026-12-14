"""
Draws the placeholder art for the Season 1 pick'em prize card ("Season 1 Oracle"): a gold playoff
bracket closing in on the HSL face.

  python scripts/render-pickem-card.py <output folder>

Writes card-1.webp (1920x512) and card-1-sm.webp (960x256), the two files a calling card needs.
Once real art exists, Staff replace it on Control center -> Calling cards -> Edit -> Replace image.
"""
import math
import random
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
W, H, SS = 1920, 512, 2  # drawn at 2x, then scaled down
GOLD, PALE, INK = (213, 169, 69), (255, 226, 150), (10, 10, 11)
CX, CY = 1420, 256  # the face; the player's name sits bottom-left


def layer() -> Image.Image:
    return Image.new('RGBA', (W * SS, H * SS), (0, 0, 0, 0))


def line(d: ImageDraw.ImageDraw, pts, color, width):
    d.line([(x * SS, y * SS) for x, y in pts], fill=color, width=width * SS, joint='curve')


def main(out: Path):
    random.seed(19)
    out.mkdir(parents=True, exist_ok=True)

    # Ink with a warm glow behind the face.
    glow = Image.new('L', (W // 4, H // 4))
    px = glow.load()
    for y in range(glow.height):
        for x in range(glow.width):
            r = math.hypot((x * 4 - CX) / 780, (y * 4 - CY) / 420)
            px[x, y] = int(150 * max(0.0, 1 - r) ** 1.6)
    img = Image.composite(
        Image.new('RGB', (W, H), (176, 122, 34)), Image.new('RGB', (W, H), INK), glow.resize((W, H), Image.BICUBIC)
    ).resize((W * SS, H * SS)).convert('RGBA')

    # Thin rays.
    rays = layer()
    d = ImageDraw.Draw(rays)
    for i in range(72):
        a = i / 72 * math.tau + random.uniform(-0.02, 0.02)
        inner, outer = 235, random.uniform(420, 1500)
        line(d, [(CX + math.cos(a) * inner, CY + math.sin(a) * inner), (CX + math.cos(a) * outer, CY + math.sin(a) * outer)],
             (*GOLD, random.randint(14, 46)), random.choice((1, 1, 2)))
    img.alpha_composite(rays)

    # The bracket: 8 -> 4 -> 2 -> the face, mirrored on the right.
    art = layer()
    d = ImageDraw.Draw(art)
    for side in (-1, 1):
        xs = [CX + side * k for k in ((860, 650, 470, 330, 232) if side < 0 else (500, 440, 370, 300, 232))]
        ys = [CY + (i - 3.5) * 58 for i in range(8)]
        for step in range(3):
            nxt = []
            for a, b in zip(ys[::2], ys[1::2]):
                mid = (a + b) / 2
                alpha = 120 + step * 55
                line(d, [(xs[step], a), (xs[step + 1], a), (xs[step + 1], b), (xs[step], b)], (*GOLD, alpha), 3 + step)
                line(d, [(xs[step + 1], mid), (xs[step + 2], mid)], (*GOLD, alpha), 3 + step)
                nxt.append(mid)
            ys = nxt
        line(d, [(xs[3], CY), (xs[4], CY)], (*PALE, 255), 6)
    for r, w, a in ((218, 4, 255), (204, 1, 150), (232, 1, 110)):
        d.ellipse([(CX - r) * SS, (CY - r) * SS, (CX + r) * SS, (CY + r) * SS], outline=(*GOLD, a), width=w * SS)
    bloom = art.filter(ImageFilter.GaussianBlur(14 * SS))
    img.alpha_composite(bloom)
    img.alpha_composite(art)

    # The face on an ink disc.
    disc = layer()
    ImageDraw.Draw(disc).ellipse([(CX - 203) * SS, (CY - 203) * SS, (CX + 203) * SS, (CY + 203) * SS], fill=(*INK, 215))
    img.alpha_composite(disc)
    face = Image.open(ROOT / 'apps/web/src/assets/brand/emblem.png').convert('RGBA')
    face.thumbnail((330 * SS, 330 * SS), Image.LANCZOS)
    if face.height < 330 * SS:
        face = face.resize((330 * SS, round(330 * SS * face.height / face.width)), Image.LANCZOS)
    gold = Image.new('RGBA', face.size)
    g = ImageDraw.Draw(gold)
    for y in range(face.height):
        t = y / face.height
        g.line([(0, y), (face.width, y)], fill=tuple(round(p + (q - p) * t) for p, q in zip(PALE, (178, 128, 40))) + (255,))
    gold.putalpha(face.getchannel('A'))
    img.alpha_composite(gold, (CX * SS - face.width // 2, CY * SS - face.height // 2))

    # Embers and a gold hairline top and bottom.
    top = layer()
    d = ImageDraw.Draw(top)
    for _ in range(110):
        x, y, r = random.uniform(300, W), random.uniform(0, H), random.uniform(0.8, 2.6)
        d.ellipse([(x - r) * SS, (y - r) * SS, (x + r) * SS, (y + r) * SS], fill=(*PALE, random.randint(50, 190)))
    d.rectangle([0, 0, W * SS, 5 * SS], fill=(*GOLD, 235))
    d.rectangle([0, (H - 5) * SS, W * SS, H * SS], fill=(*GOLD, 235))
    img.alpha_composite(top)

    final = img.convert('RGB').resize((W, H), Image.LANCZOS)
    final.save(out / 'card-1.webp', quality=86, method=6)
    final.resize((960, 256), Image.LANCZOS).save(out / 'card-1-sm.webp', quality=84, method=6)


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(Path(sys.argv[1]))
