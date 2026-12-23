/** Draws the made-up pictures the videos use: two team logos, a rank screenshot and two scoreboards. */
import sharp from 'sharp'
import { art } from './backend.mjs'

const save = (name, svg) => sharp(Buffer.from(svg)).png().toFile(art(name))

await save('logo.png', `<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512"><rect width="512" height="512" fill="#0a0a0b"/><path d="M256 40 440 130v130c0 110-80 180-184 214C152 440 72 370 72 260V130z" fill="#3f7f86"/><path d="M256 84 400 154v106c0 86-60 140-144 170-84-30-144-84-144-170V154z" fill="#0d1a1d"/><path d="M300 150a110 110 0 1 0 50 176 92 92 0 1 1-50-176z" fill="#bfeee9"/><path d="m330 190 12 28 30 3-23 20 7 30-26-16-26 16 7-30-23-20 30-3z" fill="#bfeee9"/></svg>`)
await save('logo2.png', `<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512"><rect width="512" height="512" fill="#0a0a0b"/><path d="M256 46 440 152v208L256 466 72 360V152z" fill="#c9662f"/><path d="M256 92 400 175v162l-144 83-144-83V175z" fill="#1c100a"/><g fill="none" stroke="#ffd2b0" stroke-width="22" stroke-linecap="round"><path d="M256 300v76"/><path d="M206 262a70 70 0 0 1 100 0"/><path d="M170 222a122 122 0 0 1 172 0"/></g><circle cx="256" cy="298" r="20" fill="#ffd2b0"/></svg>`)
await save('rank.png', `<svg xmlns="http://www.w3.org/2000/svg" width="960" height="540"><rect width="960" height="540" fill="#17191f"/><rect x="60" y="60" width="840" height="420" fill="#20242c"/><path d="m480 110 90 60v110l-90 70-90-70V170z" fill="#b3273a"/><text x="480" y="430" font-family="Arial" font-weight="bold" font-size="54" fill="#fff" text-anchor="middle">CRIMSON I</text></svg>`)

const NAMES = ['Marrow', 'Vantage', 'Kestrel', 'Dusk', 'Sable', 'Nomad', 'Fenix', 'Quill']
const board = (name, title, home, away, kills, deaths) => {
  const rows = NAMES.map((n, i) => {
    const y = 160 + i * 62 + (i > 3 ? 30 : 0)
    return `<rect x="50" y="${y}" width="1180" height="54" fill="${i < 4 ? '#1c3a44' : '#4a2a1c'}"/><text x="76" y="${y + 38}" font-size="30">${n}</text><text x="1000" y="${y + 38}" font-size="30" text-anchor="end">${kills[i]}</text><text x="1180" y="${y + 38}" font-size="30" text-anchor="end">${deaths[i]}</text>`
  })
  return save(name, `<svg xmlns="http://www.w3.org/2000/svg" width="1280" height="720" font-family="Arial" fill="#e8e8e8"><rect width="1280" height="720" fill="#12151b"/><rect width="1280" height="120" fill="#1d2430"/><text x="50" y="78" font-size="46" font-weight="bold">${title}</text><text x="1230" y="84" font-size="64" font-weight="bold" text-anchor="end">${home} - ${away}</text>${rows.join('')}</svg>`)
}
await board('board1.png', 'HARDPOINT  ·  SENTRY', 250, 187, [31, 27, 25, 22, 26, 23, 21, 18], [21, 22, 22, 23, 27, 26, 26, 26])
await board('board2.png', 'SEARCH &amp; DESTROY  ·  LOTUS', 6, 3, [9, 8, 7, 6, 7, 5, 5, 4], [5, 5, 5, 6, 8, 7, 8, 7])
