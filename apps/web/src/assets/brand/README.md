Hell Sent League logo: a white, cracked-stone tribal face with blade-like curves, on black
(supplied artwork, 1254×1254).

These files are interim placeholders made from the supplied logo during the repo copy (the art with
luminance used as alpha, the whole square used as the emblem). Step 5 of the build guide replaces them
with `python scripts/render-brand.py` adapted to this logo.

- `logo.png` is the master. Everything else is generated from it.
- `logo-960.webp` / `logo-480.webp`: `BrandLogo variant="full"`.
- `emblem.png` / `emblem-192.webp`: the header lockup and icons.
- `apps/web/public` icons (favicon, apple-touch, 192, 512) and `og.png` come from the same master.

In the UI use the `accent` / `brand` tokens from `main.css`, not hex values from the artwork.
