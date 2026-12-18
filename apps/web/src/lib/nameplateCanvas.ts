import emblemUrl from '@/assets/brand/emblem.png'
import { fitText, PLATE, type Measure, type NameplateTeam, type OverlaySize } from '@/lib/casterOverlay'

/** Canvas pixels per CSS pixel, so the plate stays sharp when it's scaled up in OBS. */
const SCALE = 2
const LABEL = 'HSL CASTER'
const DISPLAY = '"Big Shoulders Display", "Arial Narrow", sans-serif'
const BODY = '"Manrope Variable", Manrope, sans-serif'

const images = new Map<string, Promise<HTMLImageElement | null>>()
/** Loaded with CORS so the canvas can still be saved as a PNG. A failed load is tried again next time. */
function loadImage(url: string): Promise<HTMLImageElement | null> {
  const known = images.get(url)
  if (known) return known
  const loading = new Promise<HTMLImageElement | null>((resolve) => {
    const img = new Image()
    img.crossOrigin = 'anonymous'
    img.onload = () => resolve(img)
    img.onerror = () => {
      images.delete(url)
      resolve(null)
    }
    img.src = url
  })
  images.set(url, loading)
  return loading
}

const token = (name: string) => getComputedStyle(document.documentElement).getPropertyValue(`--color-${name}`).trim()

/** Draw the nameplate on a new transparent canvas cut to its size. */
export async function renderNameplate(o: { name: string; team: NameplateTeam | null; size: OverlaySize }): Promise<HTMLCanvasElement> {
  const p = PLATE[o.size]
  const name = o.name.toUpperCase()
  const [emblem, logo] = await Promise.all([
    loadImage(emblemUrl),
    // The extra query keeps it apart from a copy the browser cached without CORS.
    o.team?.logoUrl ? loadImage(`${o.team.logoUrl}${o.team.logoUrl.includes('?') ? '&' : '?'}overlay=1`) : null,
    document.fonts.load(`800 ${p.name}px ${DISPLAY}`, `${name}${o.team?.name.toUpperCase() ?? ''}…`).catch(() => []),
    document.fonts.load(`700 ${p.label}px ${BODY}`, LABEL).catch(() => []),
  ])

  const canvas = document.createElement('canvas')
  const ctx = canvas.getContext('2d')
  if (!ctx) throw new Error('This browser can’t draw the overlay.')
  const measure: Measure = (text, px) => {
    ctx.font = `800 ${px}px ${DISPLAY}`
    return ctx.measureText(text).width
  }

  // Layout
  const nameFit = fitText(name, p.name, p.nameMin, p.nameMax, measure)
  const labelSpacing = p.label * 0.16
  ctx.font = `700 ${p.label}px ${BODY}`
  const labelWidth = [...LABEL].reduce((w, c) => w + ctx.measureText(c).width + labelSpacing, 0)
  const teamFit = o.team
    ? fitText((o.size === 'full' ? o.team.name : o.team.tag).toUpperCase(), p.teamText, p.teamMin, p.teamMax, measure)
    : null
  const teamX = Math.ceil(p.emblem + p.pad * 2 + Math.max(nameFit.width, labelWidth))
  // Without a logo the tile holds the tag, so the small plate doesn't write it again beside it.
  const showTeamText = o.size === 'full' || Boolean(logo)
  const teamWidth = teamFit && showTeamText ? p.pad * 0.6 + teamFit.width : 0
  const width = Math.ceil(teamFit ? teamX + p.pad * 2 + p.logo + teamWidth : teamX + p.cut / 2)
  const h = p.height
  canvas.width = width * SCALE
  canvas.height = h * SCALE
  ctx.scale(SCALE, SCALE)

  // Plate, one corner cut
  ctx.beginPath()
  ctx.moveTo(0, 0)
  ctx.lineTo(width - p.cut, 0)
  ctx.lineTo(width, p.cut)
  ctx.lineTo(width, h)
  ctx.lineTo(0, h)
  ctx.closePath()
  ctx.save()
  ctx.clip()
  ctx.fillStyle = token('surface')
  ctx.fillRect(0, 0, width, h)
  ctx.fillStyle = token('bg')
  ctx.fillRect(0, 0, p.emblem, h)
  if (teamFit) {
    ctx.fillStyle = token('surface-3')
    ctx.fillRect(teamX, 0, width - teamX, h)
  }

  if (emblem) drawContained(ctx, emblem, p.emblem * 0.1, h * 0.1, p.emblem * 0.8, h * 0.8)
  ctx.fillStyle = token('accent')
  ctx.fillRect(p.emblem - 2, 0, 3, h)

  // Label and name
  const x = p.emblem + p.pad
  ctx.textBaseline = 'alphabetic'
  ctx.fillStyle = token('accent')
  ctx.font = `700 ${p.label}px ${BODY}`
  let lx = x
  for (const c of LABEL) {
    ctx.fillText(c, lx, h * 0.31)
    lx += ctx.measureText(c).width + labelSpacing
  }
  ctx.fillStyle = token('text')
  ctx.font = `800 ${nameFit.px}px ${DISPLAY}`
  // Centered in the room under the label, so a shrunken long name doesn't sit low.
  ctx.fillText(nameFit.text, x, h * 0.62 + nameFit.px * 0.37)

  // Team
  if (o.team && teamFit) {
    const tx = teamX + p.pad
    const ty = (h - p.logo) / 2
    ctx.fillStyle = token('bg')
    ctx.fillRect(tx, ty, p.logo, p.logo)
    if (logo) drawContained(ctx, logo, tx, ty, p.logo, p.logo)
    else {
      const tag = fitText(o.team.tag, p.logo * 0.4, 8, p.logo * 0.84, measure)
      ctx.fillStyle = token('text')
      ctx.font = `800 ${tag.px}px ${DISPLAY}`
      ctx.fillText(tag.text, tx + (p.logo - tag.width) / 2, h / 2 + tag.px * 0.36)
    }
    if (showTeamText) {
      ctx.fillStyle = token('text')
      ctx.font = `800 ${teamFit.px}px ${DISPLAY}`
      ctx.fillText(teamFit.text, tx + p.logo + p.pad * 0.6, h / 2 + teamFit.px * 0.36)
    }
  }
  ctx.restore()
  return canvas
}

function drawContained(ctx: CanvasRenderingContext2D, img: HTMLImageElement, x: number, y: number, w: number, h: number) {
  const k = Math.min(w / img.naturalWidth, h / img.naturalHeight)
  const dw = img.naturalWidth * k
  const dh = img.naturalHeight * k
  ctx.imageSmoothingQuality = 'high'
  ctx.drawImage(img, x + (w - dw) / 2, y + (h - dh) / 2, dw, dh)
}
