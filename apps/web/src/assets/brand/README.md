Hell Sent League logo: a white, cracked-stone tribal face with blade-like curves that spells HSL
(supplied artwork, `import/logo.webp`, white on black).

`python scripts/render-brand.py import/logo.webp` converts the artwork (luminance becomes alpha, tinted
bone #ECE7DE, trimmed) into the master `logo.png` and writes every derived file. Without an argument it
rebuilds from the existing master.

- `logo.png` is the master. Everything else is generated from it.
- `logo-960.webp` / `logo-480.webp`: the artwork for `BrandLogo variant="full"` (the name is set in
  text under it).
- `emblem.png` / `emblem-192.webp`: square crops for `lockup` (header, menus) and `emblem`.
- `apps/web/public` icons (favicon, apple-touch, 192, 512: art on ink) and `og.png` (1200×630: emblem
  left, name in Big Shoulders Display right, gold rule) come from the same master.

In the UI use the tokens from `main.css`, not hex values from the artwork.
