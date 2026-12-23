/**
 * node record.mjs                       every guide
 * node record.mjs report-scores         one guide
 * node record.mjs report-scores lone    one scene of it again (or a,b,c), then joins the guide from the scenes in out/
 *
 * Finished videos and posters go to apps/web/public/guides/.
 */
import { spawn, spawnSync } from 'node:child_process'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { DIST, missed, reset } from './backend.mjs'
import { guides } from './guides.mjs'
import { createRecorder } from './recorder.mjs'
import { scenes } from './scenes.mjs'

const HERE = import.meta.dirname
const OUT = path.join(HERE, 'out')
const PUBLIC = path.join(HERE, '../../apps/web/public/guides')
if (!fs.existsSync(path.join(DIST, 'index.html'))) throw new Error('Build the site first: npm run build-site')
fs.mkdirSync(OUT, { recursive: true })
fs.mkdirSync(PUBLIC, { recursive: true })

const [only, scene, child] = process.argv.slice(2)
const names = only ? [only] : Object.keys(guides)
for (const n of names) if (!guides[n]) throw new Error(`No guide called ${n}. There are: ${Object.keys(guides).join(', ')}`)
const partsOf = (name) => [['title'], ...guides[name].scenes, ['end']]
const file = (name, s) => path.join(OUT, `${name}.${s}.mp4`)

/** One scene, in this process. */
async function record(name, s) {
  const g = guides[name]
  const n = partsOf(name).find((p) => p[0] === s)[1]
  reset()
  const R = await createRecorder()
  R.begin(file(name, s))
  let failed = false
  const t0 = Date.now()
  try {
    if (s === 'title') await R.title(...g.title)
    else if (s === 'end') await R.end(...g.end)
    else await scenes[s](R, n, g.fixed)
  } catch (e) {
    failed = true
    console.log(`FAILED ${name} / ${s}: ${e.message.split('\n').slice(0, 2).join(' ')}`)
    await R.page.screenshot({ path: path.join(OUT, `error.${name}.${s}.png`) })
  }
  const seconds = await R.finish()
  await R.close()
  if (failed) fs.rmSync(file(name, s), { force: true })
  else console.log(`${name} / ${s}: ${seconds.toFixed(1)}s of video in ${((Date.now() - t0) / 1000).toFixed(0)}s`)
  if (process.env.MISSED && missed.size) console.log('Not answered by the fake backend:', [...missed].join(', '))
  return !failed
}

const ffmpeg = (...args) => {
  const r = spawnSync('ffmpeg', ['-v', 'error', '-y', ...args], { stdio: 'inherit' })
  if (r.status) throw new Error('ffmpeg failed')
}
/** Joins a guide's scenes and takes its preview picture. */
function join(name) {
  const parts = partsOf(name).map(([s]) => s)
  const gone = parts.filter((s) => !fs.existsSync(file(name, s)))
  if (gone.length) return console.log(`${name}: not joined, missing ${gone.join(', ')}`)
  const list = path.join(OUT, `${name}.txt`)
  fs.writeFileSync(list, parts.map((s) => `file '${path.basename(file(name, s))}'`).join('\n'))
  const mp4 = path.join(PUBLIC, `${name}.mp4`)
  ffmpeg('-f', 'concat', '-safe', '0', '-i', list, '-c:v', 'libx264', '-preset', 'slow', '-crf', '23', '-maxrate', '1800k', '-bufsize', '3600k', '-pix_fmt', 'yuv420p', '-g', '60', '-movflags', '+faststart', '-an', mp4)
  ffmpeg('-sseof', '-0.2', '-i', file(name, guides[name].poster ?? parts[1]), '-frames:v', '1', '-vf', 'scale=960:-2', '-quality', '80', path.join(PUBLIC, `${name}.webp`))
  const length = spawnSync('ffprobe', ['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', mp4]).stdout.toString().trim()
  console.log(`${name}: ${Math.round(length)}s, ${(fs.statSync(mp4).size / 1e6).toFixed(1)} MB`)
}

if (child) process.exit((await record(only, scene)) ? 0 : 1)

// Each scene is its own process, a few at a time (JOBS to change it).
const todo = names.flatMap((name) => partsOf(name).filter(([s]) => !scene || scene.split(',').includes(s)).map(([s]) => [name, s]))
let failed = 0
const worker = async () => {
  for (let next = todo.shift(); next; next = todo.shift()) {
    const code = await new Promise((r) => spawn(process.execPath, [import.meta.filename, ...next, 'child'], { stdio: 'inherit', cwd: HERE }).on('close', r))
    if (code) failed++
  }
}
await Promise.all(Array.from({ length: Number(process.env.JOBS) || Math.max(1, Math.floor(os.availableParallelism() / 3)) }, worker))
names.forEach(join)
process.exit(failed ? 1 : 0)
