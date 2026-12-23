/**
 * The camera: opens the built site (or the Discord look-alike) in a headless browser, steps its clock one
 * frame at a time, draws a cursor and a caption band, and pipes the frames to ffmpeg.
 */
import { spawn } from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'
import sharp from 'sharp'
import { DIST, open, S, sessionScript, SITE } from './backend.mjs'
import { render } from './discord.mjs'

sharp.concurrency(2)
export const FPS = 30
const PACE = 1.3
const W = 1920
const H = 1080
const BAND = 168 // caption height
const VW = 1280
const VH = 608

const asset = (r) => path.join(DIST, 'assets', fs.readdirSync(path.join(DIST, 'assets')).find((f) => r.test(f)))
const b64 = (f) => fs.readFileSync(f).toString('base64')
const raw = (img) => sharp(img).removeAlpha().raw().toBuffer()
const ease = (t) => (t < 0.5 ? 4 * t * t * t : 1 - (-2 * t + 2) ** 3 / 2)
const lerp = (a, b, t) => a + (b - a) * t
const TICK = '<svg width="62" height="62" viewBox="0 0 24 24" fill="none" stroke="#0a0a0b" stroke-width="4"><path d="m4 12 6 6L20 6"/></svg>'

/** One per scene: each starts with a fresh browser and clock. */
export async function createRecorder() {
  const { browser, ctx, page } = await open()
  const cdpArt = await browser.newPage({ viewport: { width: W, height: H } })
  const face = (f, family, weight) => `@font-face{font-family:${family};font-weight:${weight};src:url(data:font/woff2;base64,${b64(f)})}`
  const FONTS = face(asset(/^big-shoulders-display-latin-800.*woff2$/), 'BS', 800) + face(asset(/^manrope-latin-wght.*woff2$/), 'MR', '200 800')
  const LOGO = `data:image/webp;base64,${b64(asset(/^logo-960.*webp$/))}`
  const draw = async (html, h = H) => {
    await cdpArt.setContent(`<style>${FONTS}*{margin:0;box-sizing:border-box}body{background:#0a0a0b;color:#ece7de;font-family:MR;width:${W}px;height:${h}px;overflow:hidden}</style>${html}`)
    await cdpArt.evaluate(() => document.fonts.ready)
    return cdpArt.screenshot({ clip: { x: 0, y: 0, width: W, height: h } })
  }
  const band = (n, title, sub, where) =>
    draw(
      `<div style="height:${BAND}px;display:flex;align-items:center;gap:36px;padding:0 44px;border-bottom:3px solid #2a2a2f;background:#121214"><div style="width:104px;height:104px;flex:none;background:#d5a945;color:#0a0a0b;font:800 78px BS;display:grid;place-items:center;clip-path:polygon(0 0,calc(100% - 20px) 0,100% 20px,100% 100%,0 100%)">${n}</div><div style="flex:1;min-width:0"><div style="font:800 66px/1 BS;text-transform:uppercase;white-space:nowrap">${title}</div><div style="font:600 35px/1.2 MR;color:#c4beb4;margin-top:8px;white-space:nowrap">${sub}</div></div>${where ? `<div style="flex:none;font:800 40px/1 BS;text-transform:uppercase;padding:20px 30px;${where === 'd' ? 'background:#5865f2;color:#fff' : 'background:#ece7de;color:#0a0a0b'}">${where === 'd' ? 'In Discord' : 'On the website'}</div>` : ''}</div>`,
      BAND,
    )

  // ---- Output ----------------------------------------------------------------------------------
  let ff, queue, jobs, total, last, old, blend, cap
  const begin = (file) => {
    ff = spawn('ffmpeg', ['-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', `${W}x${H}`, '-r', FPS, '-i', '-', '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '12', '-pix_fmt', 'yuv420p', file], { stdio: ['pipe', 'inherit', 'inherit'] })
    queue = Promise.resolve()
    jobs = []
    total = 0
    last = old = null
    blend = 0
  }
  const finish = async () => {
    await queue
    ff.stdin.end()
    await new Promise((r) => ff.on('close', r))
    return total / FPS
  }
  const emit = (p) => {
    total++
    queue = queue.then(async () => {
      if (!ff.stdin.write(await p)) await new Promise((r) => ff.stdin.once('drain', r))
    })
    jobs.push(p)
    return jobs.length > 6 ? jobs.shift() : undefined
  }

  // ---- Frames ----------------------------------------------------------------------------------
  const cam = { x: 640, y: 304, z: 1 }
  const cur = { x: 900, y: 420, ring: 0 }
  /** Moves the page's animations on by `ms` and puts the cursor in place. */
  const step = (ms) =>
    page.evaluate(
      ([x, y, r, ms]) => {
        const seen = (window.__s ??= new WeakMap())
        for (const a of document.getAnimations()) {
          if (!seen.has(a)) {
            seen.set(a, +(a.currentTime ?? 0))
            a.pause()
          }
          const t = seen.get(a) + ms
          seen.set(a, t)
          const end = a.effect?.getComputedTiming().endTime ?? 0
          if (Number.isFinite(end) && t >= end) {
            try {
              a.finish()
            } catch {
              // An animation with no end can't be finished: it just stays where it is.
            }
          } else a.currentTime = t
        }
        let c = document.getElementById('__c')
        const host = [...document.querySelectorAll('dialog[open]')].pop() ?? document.documentElement
        if (!c || c.parentElement !== host) {
          c?.remove()
          c = document.createElement('div')
          c.id = '__c'
          c.style.cssText = 'position:fixed;left:0;top:0;width:0;height:0;z-index:2147483647;pointer-events:none'
          c.popover = 'manual'
          c.style.overflow = 'visible'
          c.style.border = c.style.padding = c.style.margin = '0'
          c.innerHTML =
            '<i style="position:absolute;width:44px;height:44px;left:-22px;top:-22px;border-radius:50%;border:3px solid #d5a945;opacity:0"></i><svg width="26" height="32" viewBox="0 0 26 32" style="position:absolute;left:-3px;top:-2px;filter:drop-shadow(0 2px 3px #000)"><path d="M3 2v23l6-5.500 4 9 4.500-2-4-8.500h8z" fill="#fff" stroke="#111" stroke-width="1.800"/></svg>'
          host.append(c)
          // The top layer keeps the cursor above dialogs, whatever they clip or transform.
          c.showPopover()
        }
        c.style.transform = `translate(${x}px,${y}px)`
        c.firstChild.style.opacity = r > 0 ? 1 - r : 0
        c.firstChild.style.transform = `scale(${0.3 + r})`
      },
      [cur.x, cur.y, cur.ring, ms],
    )
  async function frame() {
    S.t += 33
    await page.clock.runFor(33)
    await step(33.3)
    const shot = await page.screenshot({ type: 'jpeg', quality: 94, scale: 'device', caret: 'initial', animations: 'allow' })
    const w = Math.round((VW * 2) / cam.z)
    const h = Math.round((VH * 2) / cam.z)
    const left = Math.max(0, Math.min(VW * 2 - w, Math.round(cam.x * 2 - w / 2)))
    const top = Math.max(0, Math.min(VH * 2 - h, Math.round(cam.y * 2 - h / 2)))
    const caption = cap
    const from = blend > 0 ? old : null
    const amount = blend / 7
    if (blend > 0) blend--
    const ui = sharp(shot).extract({ left, top, width: w, height: h }).resize(W, H - BAND, { kernel: 'lanczos3' }).removeAlpha().raw().toBuffer()
    last = ui
    await emit(
      (async () => {
        let b = await ui
        if (from) {
          const o = await from
          b = Buffer.from(b)
          for (let i = 0; i < b.length; i++) b[i] = b[i] + (o[i] - b[i]) * amount
        }
        return Buffer.concat([await caption, b])
      })(),
    )
  }
  /** Stands still; PACE leaves time to read the caption. */
  const hold = async (s) => {
    for (let i = 0; i < s * PACE * FPS; i++) await frame()
  }

  // ---- What scenes use ---------------------------------------------------------------------------
  /** Caption: step number (or 'done'), title, one line, and 'w' (website), 'd' (Discord) or nothing. */
  const caption = (n, title, sub, where) => {
    cap = band(n === 'done' ? TICK : n, title, sub, where).then(raw)
  }
  const scrollY = () => page.evaluate(() => window.scrollY)
  const scrollTo = async (y) => {
    await page.evaluate((y) => window.scrollTo({ top: y, behavior: 'instant' }), y)
    await settle(200)
  }
  const view = (x, y, z) => Object.assign(cam, { x, y, z })
  /** Where the camera and the page have to be to show `target` at zoom `z` (its top when it's tall or `top`). */
  async function aim(target, { z = 1.35, top = false, dx = 0, dy = 0 } = {}) {
    const b = await target.boundingBox()
    const inDialog = await target.evaluate((e) => Boolean(e.closest('dialog')))
    const vh = VH / z
    const tall = top || b.height > vh - 40
    let y = tall ? b.y - 18 + vh / 2 : b.y + b.height / 2
    let scroll
    if (!inDialog) {
      const now = await scrollY()
      const max = await page.evaluate(() => document.documentElement.scrollHeight - window.innerHeight)
      const want = tall ? 60 + vh / 2 : 334
      scroll = Math.max(0, Math.min(max, Math.round(now + y - want)))
      y -= scroll - now
    }
    return { cam: [b.x + b.width / 2 + dx, Math.max(vh / 2, Math.min(VH - vh / 2, y + dy)), z], scroll }
  }
  /** Cuts straight to an element. */
  async function focus(target, o) {
    const a = await aim(target, o)
    if (a.scroll !== undefined) await scrollTo(a.scroll)
    view(...a.cam)
  }
  /** Moves the cursor, the camera and the page together. `show` = [target, aim options]. A target outside the picture is brought into it. */
  async function go(s, { to, cam: c, scroll, show } = {}) {
    if (show) ({ cam: c, scroll } = await aim(...show))
    const y0 = await scrollY()
    let dy = scroll === undefined ? 0 : scroll - y0
    let p = null
    if (to) {
      if (Array.isArray(to)) p = to
      else {
        const b = await to.boundingBox()
        p = [b.x + Math.min(b.width / 2, 220), b.y + b.height / 2 - dy]
        const [, cy, z] = c ?? [cam.x, cam.y, cam.z]
        const half = VH / z / 2
        const off = p[1] - Math.max(half, Math.min(VH - half, cy))
        if (Math.abs(off) > half - 36) {
          if (await to.evaluate((e) => Boolean(e.closest('dialog')))) c = [c?.[0] ?? cam.x, p[1], z]
          else {
            const max = await page.evaluate(() => document.documentElement.scrollHeight - window.innerHeight)
            const more = Math.max(-(y0 + dy), Math.min(max - y0 - dy, Math.round(off)))
            dy += more
            p[1] -= more
            if (p[1] > VH - 36 || Math.abs(off - more) > 1) c = [c?.[0] ?? cam.x, p[1], z]
          }
        }
      }
    }
    const a = { ...cur }
    const k = { ...cam }
    const n = Math.round(s * FPS)
    for (let i = 1; i <= n; i++) {
      const t = ease(i / n)
      if (p) Object.assign(cur, { x: lerp(a.x, p[0], t), y: lerp(a.y, p[1], t) })
      if (c) view(lerp(k.x, c[0], t), lerp(k.y, c[1], t), lerp(k.z, c[2], t))
      if (dy) await page.evaluate((y) => window.scrollTo({ top: y, behavior: 'instant' }), y0 + dy * t)
      await page.mouse.move(cur.x, cur.y)
      await frame()
    }
  }
  /** `release: false` shows the press but leaves the button down, to let go after the scene's last frame here. */
  async function click(release = true) {
    await page.mouse.down()
    cur.ring = 0.15
    await frame()
    if (release) await page.mouse.up()
    for (const r of [0.3, 0.5, 0.7, 0.85]) {
      cur.ring = r
      await frame()
    }
    cur.ring = 0
  }
  /** Shows a press without touching the page (file and dropdown pickers would open for real). */
  async function tap() {
    for (const r of [0.15, 0.3, 0.5, 0.7, 0.85]) {
      cur.ring = r
      await frame()
    }
    cur.ring = 0
  }
  const type = async (text, frames = 2) => {
    for (const ch of text) {
      await page.keyboard.type(ch)
      for (let i = 0; i < frames; i++) await frame()
    }
  }
  /** Lets the page load or react without recording. */
  async function settle(ms) {
    for (let i = 0; i < ms / 50; i++) {
      S.t += 50
      await page.clock.runFor(50)
      await step(50)
      await page.waitForTimeout(12)
    }
  }
  /** The next frames fade over from the last one. */
  const cut = () => {
    old = last
    blend = 7
  }
  /** Clicks something that opens another page: the press is shown, the loading isn't. */
  async function follow(target, { wait = 2500, s = 0.6 } = {}) {
    await go(s, { to: target })
    await hold(0.2)
    await click(false)
    await page.mouse.up()
    await settle(wait)
    cut()
  }
  let clock = false
  /** Starts a scene at a moment, as one of the made-up players. */
  async function start(iso, me = 1) {
    S.t = Date.parse(iso)
    S.me = me
    await ctx.addInitScript((s) => {
      try {
        localStorage.setItem('sb-mockhsl-auth-token', s)
      } catch {
        // about:blank has no storage.
      }
    }, sessionScript())
    if (!clock) await page.clock.install({ time: S.t - 1000 })
    clock = true
    // Only ever forward: a scene that starts again has to start later.
    await page.clock.pauseAt(S.t)
  }
  const visit = async (url) => {
    await page.goto(SITE + url)
    await settle(3000)
  }
  /** A drawn card (title, end), fading in. */
  async function still(html, s) {
    const b = await raw(await draw(html))
    for (let i = 0; i < s * FPS; i++) {
      const a = Math.min(1, (i + 1) / 8)
      await emit(Promise.resolve(a < 1 ? Buffer.from(b.map((v) => 10 + (v - 10) * a)) : b))
    }
  }
  const title = (lines, sub, s = 2) =>
    still(
      `<div style="height:100%;display:flex;align-items:center;justify-content:center;gap:90px"><img src="${LOGO}" style="height:620px"><div><div style="font:800 60px/1 BS;color:#d5a945;text-transform:uppercase">HSL guide</div><div style="font:800 ${Math.max(...lines.map((l) => l.length)) > 10 ? 150 : 190}px/.92 BS;text-transform:uppercase;margin-top:18px">${lines.join('<br>')}</div><div style="font:600 36px/1.3 MR;color:#c4beb4;margin-top:34px">${sub}</div></div></div>`,
      s,
    )
  const end = (head, sub, s = 3) =>
    still(
      `<div style="height:100%;display:flex;flex-direction:column;align-items:center;justify-content:center;text-align:center"><img src="${LOGO}" style="height:330px"><div style="font:800 130px/1 BS;text-transform:uppercase;margin-top:44px">${head}</div><div style="font:700 44px/1.2 MR;color:#d5a945;margin-top:26px">thehellsentleague.netlify.app/guides</div><div style="font:600 38px/1.4 MR;color:#c4beb4;margin-top:34px;max-width:1500px">${sub}</div></div>`,
      s,
    )

  // ---- Discord -----------------------------------------------------------------------------------
  const D = {}
  const paint = async (change = {}) => {
    Object.assign(D, change)
    await page.evaluate((h) => {
      document.getElementById('__c')?.remove()
      document.body.innerHTML = h
    }, render(D, S.t))
  }
  /** Opens a channel. Later changes go through paint(). */
  async function discord(state) {
    for (const k of Object.keys(D)) delete D[k]
    Object.assign(D, { msgs: [], input: null, modal: null, dm: false }, state)
    await page.goto(`${SITE}/__discord`)
    await paint()
    await page.waitForTimeout(150)
  }
  /** Looks at the bottom of the channel, where messages arrive. */
  const chat = (z = 1.4) => view(296 + VW / 2 / z, VH, z)

  const btn = (name) => page.getByRole('button', { name })
  return { page, cam, cur, D, begin, finish, caption, view, focus, aim, go, click, tap, type, hold, settle, cut, follow, start, visit, scrollTo, scrollY, title, end, discord, paint, chat, btn, close: () => browser.close() }
}
