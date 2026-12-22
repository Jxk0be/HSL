"""
Builds every logo file the site uses from the HSL artwork.

  python scripts/render-brand.py [path/to/source-art]

The artwork is a white, cracked-stone face on black. With a path (PNG/WebP/JPG on black, e.g.
import/logo.webp), the source is converted first: its luminance becomes the alpha channel (the art
is white on black) and it is saved, tinted bone, as the transparent master logo.png. Without a path
the existing master is reused. Needs Pillow; the OG card's text uses the Big Shoulders Display font
from apps/web/node_modules (run `pnpm install` first).

Writes:
  apps/web/src/assets/brand/logo.png          master: the art on transparent, trimmed, lossless
  apps/web/src/assets/brand/logo-960.webp     the art, 960px tall (BrandLogo full, big sizes)
  apps/web/src/assets/brand/logo-480.webp     the art, 480px tall (BrandLogo full, small sizes)
  apps/web/src/assets/brand/emblem.png        square crop of the art (icons, large emblem)
  apps/web/src/assets/brand/emblem-192.webp   192px square (header lockup, menus, emblem)
  apps/web/public/favicon-32.png, apple-touch-icon.png, icon-192.png, icon-512.png (art on ink)
  apps/web/public/og.png                      1200x630: emblem left, league name right, gold rule
  supabase/functions/discord-sync/champion_icon.ts   the art in gold foil, the Discord champion role's icon
"""
import base64
import io
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
BRAND = ROOT / 'apps/web/src/assets/brand'
PUBLIC = ROOT / 'apps/web/public'
FONTS = ROOT / 'apps/web/node_modules/@fontsource/big-shoulders-display/files'

INK = (10, 10, 11, 255)  # --color-bg
BONE = (236, 231, 222)  # --color-text
ASH = (162, 157, 149)  # --color-muted
GOLD = (213, 169, 69)  # --color-accent
NAME = ('HELL SENT', 'LEAGUE')


def from_source(path: str) -> Image.Image:
    """White-on-black art -> bone art with luminance as alpha, trimmed to the art."""
    gray = Image.open(path).convert('L')
    # Lift the near-black background to fully transparent and keep the white strokes solid.
    alpha = gray.point(lambda v: 0 if v < 14 else min(255, round((v - 14) * 255 / 226)))
    art = Image.new('RGBA', gray.size, BONE + (0,))
    art.putalpha(alpha)
    return trim(art)


def trim(img: Image.Image, pad: float = 0.02) -> Image.Image:
    box = img.getchannel('A').point(lambda v: 255 if v > 24 else 0).getbbox()
    if not box:
        return img
    p = round(max(img.size) * pad)
    l, t, r, b = box
    return img.crop((max(0, l - p), max(0, t - p), min(img.width, r + p), min(img.height, b + p)))


def fit_height(img: Image.Image, height: int) -> Image.Image:
    return img.resize((round(img.width * height / img.height), height), Image.LANCZOS)


def square(img: Image.Image) -> Image.Image:
    side = max(img.size)
    sq = Image.new('RGBA', (side, side), (0, 0, 0, 0))
    sq.alpha_composite(img, ((side - img.width) // 2, (side - img.height) // 2))
    return sq


def on_ink(img: Image.Image, size: int, inset: float) -> Image.Image:
    """The art centered on ink with `inset` padding (fraction of the side)."""
    canvas = Image.new('RGBA', (size, size), INK)
    inner = round(size * (1 - 2 * inset))
    art = img.copy()
    art.thumbnail((inner, inner), Image.LANCZOS)
    canvas.alpha_composite(art, ((size - art.width) // 2, (size - art.height) // 2))
    return canvas.convert('RGB')


def og_card(emblem: Image.Image) -> Image.Image:
    W, H = 1200, 630
    card = Image.new('RGBA', (W, H), INK)
    draw = ImageDraw.Draw(card)
    # Bone hairline frame with one cut corner (top right), like the site's cards.
    m, cut = 36, 40
    frame = [(m, m), (W - m - cut, m), (W - m, m + cut), (W - m, H - m), (m, H - m), (m, m)]
    draw.line(frame, fill=(58, 58, 64, 255), width=2)

    art = emblem.copy()
    art.thumbnail((430, 430), Image.LANCZOS)
    card.alpha_composite(art, (120, (H - art.height) // 2))

    x = 610
    big = ImageFont.truetype(str(FONTS / 'big-shoulders-display-latin-800-normal.woff'), 132)
    small = ImageFont.truetype(str(FONTS / 'big-shoulders-display-latin-700-normal.woff'), 46)
    y = 196
    draw.text((x, y), NAME[0], font=big, fill=BONE + (255,))
    # Gold rule under the name.
    rule_y = y + 150
    draw.rectangle((x, rule_y, x + 96, rule_y + 5), fill=GOLD + (255,))
    # Tracked second line.
    tx, ty = x, rule_y + 26
    for ch in NAME[1]:
        draw.text((tx, ty), ch, font=small, fill=ASH + (255,))
        tx += draw.textlength(ch, font=small) + 14
    return card.convert('RGB')


def gold_icon(art: Image.Image, size: int = 128) -> Image.Image:
    """The art in gold, light at the top to deep at the bottom (Discord draws role icons at about 20px)."""
    alpha = square(trim(art, 0)).getchannel('A').resize((size, size), Image.LANCZOS)
    # Lift the thin strokes so the face still reads that small.
    alpha = alpha.point(lambda v: min(255, round(v * 1.5)))
    top, bottom = (255, 232, 158), (196, 138, 32)
    foil = Image.new('RGBA', (1, size))
    for y in range(size):
        t = y / (size - 1)
        foil.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)) + (255,))
    foil = foil.resize((size, size))
    foil.putalpha(alpha)
    return foil


def write_role_icon(art: Image.Image):
    buf = io.BytesIO()
    gold_icon(art).save(buf, 'PNG', optimize=True)
    data = base64.b64encode(buf.getvalue()).decode()
    (ROOT / 'supabase/functions/discord-sync/champion_icon.ts').write_text(
        '/** The gold HSL emblem for champion roles. Made by scripts/render-brand.py; do not edit. */\n'
        f"export const CHAMPION_ICON = 'data:image/png;base64,{data}'\n", encoding='utf-8', newline='\n')


def main():
    master_path = BRAND / 'logo.png'
    if len(sys.argv) > 1:
        art = from_source(sys.argv[1])
        art.save(master_path, optimize=True)
    art = trim(Image.open(master_path).convert('RGBA'))

    fit_height(art, 960).save(BRAND / 'logo-960.webp', quality=90, method=6)
    fit_height(art, 480).save(BRAND / 'logo-480.webp', quality=90, method=6)

    emblem = square(art)
    emblem.save(BRAND / 'emblem.png', optimize=True)
    emblem.resize((192, 192), Image.LANCZOS).save(BRAND / 'emblem-192.webp', quality=92, method=6)

    # Icons: the art on ink. Tiny sizes run nearly edge to edge so the face still reads.
    for name, size, inset in (
        ('favicon-32.png', 32, 0.02),
        ('apple-touch-icon.png', 180, 0.1),
        ('icon-192.png', 192, 0.1),
        ('icon-512.png', 512, 0.1),
    ):
        on_ink(emblem, size, inset).save(PUBLIC / name, optimize=True)

    write_role_icon(art)
    og_card(emblem).save(PUBLIC / 'og.png', optimize=True)
    print(f'brand files written (art {art.width}x{art.height})')


if __name__ == '__main__':
    main()
