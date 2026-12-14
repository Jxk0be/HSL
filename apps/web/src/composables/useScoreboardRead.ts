import { ref, watch, type Ref } from 'vue'
import { readScoreboard, searchStatPlayers } from '@/composables/useCaster'
import { isNewPlayer, type Sheet, type SheetMap, type Side, type StatLine } from '@/lib/casterStats'
import { aliasKey, bare, fillFromBoard, nameScore, scoreWarning, wrongMapWarning, type Aliases, type ReadItem, type ResultMap, type RosterName, type SideRoster } from '@/lib/scoreboard'

/** One map filled in from a screenshot: what to check, and the lines it replaced. */
export interface MapRead {
  items: (ReadItem & { filled: StatLine })[]
  warnings: string[]
  before: Pick<SheetMap, Side>
}

const ALIASES_KEY = 'hal:scoreboard-names'
function loadAliases(): Aliases {
  try {
    return (JSON.parse(localStorage.getItem(ALIASES_KEY) ?? '{}') as Aliases | null) ?? {}
  } catch {
    return {}
  }
}

/**
 * Fills a map of the stat sheet from a scoreboard screenshot. When the caster picks the player for a
 * name it didn't know ("sanity" is Wilt), that name is remembered on this device for next time.
 */
export function useScoreboardRead(opts: {
  matchId: Ref<string | null>
  form: Ref<Sheet | null>
  result: Ref<ResultMap[]>
  teams: () => Record<Side, SideRoster> | null
}) {
  const reading = ref<string | null>(null)
  const reads = ref<Record<number, MapRead>>({})

  const mapOf = (n: number) => opts.form.value?.maps.find((m) => m.number === n)

  /** The roster plus anyone already on this side on another map (a guest the caster added there). */
  function candidates(side: Side, number: number, roster: RosterName[]): RosterName[] {
    const all = new Map(roster.map((p) => [p.key, { key: p.key, name: p.name }]))
    for (const m of opts.form.value?.maps ?? []) {
      if (m.number === number) continue
      for (const l of m[side]) if (l.key && !all.has(l.key)) all.set(l.key, { key: l.key, name: l.name })
    }
    return [...all.values()]
  }

  async function read(number: number, path: string): Promise<{ ok: true } | { ok: false; message: string }> {
    const matchId = opts.matchId.value
    const teams = opts.teams()
    if (!matchId || !teams || reading.value) return { ok: false, message: 'Wait for the page to finish loading.' }
    reading.value = path
    try {
      const r = await readScoreboard(matchId, path)
      if (!r.ok) return r
      const fill = fillFromBoard(
        r.value,
        { ...teams.home, roster: candidates('home', number, teams.home.roster) },
        { ...teams.away, roster: candidates('away', number, teams.away.roster) },
        loadAliases(),
      )
      // Not on either roster: someone else on the site with exactly this name, if there's only one.
      const used = new Set([...fill.home, ...fill.away].map((l) => l.key).filter(Boolean))
      for (const item of fill.items.filter((i) => i.kind === 'pick')) {
        const name = bare(item.board).trim()
        if (name.length < 2) continue
        const exact = (await searchStatPlayers(matchId, name)).filter((p) => nameScore(name, p.name) === 100 && !used.has(p.key))
        if (exact.length !== 1) continue
        Object.assign(fill[item.side][item.index]!, { key: exact[0]!.key, name: exact[0]!.name })
        used.add(exact[0]!.key)
        item.kind = 'check'
      }

      const map = mapOf(number)
      if (opts.matchId.value !== matchId || !map) return { ok: false, message: 'That map isn’t open any more.' }
      const current = opts.result.value.find((m) => m.number === number)
      const wrongMap = wrongMapWarning(r.value, current, opts.result.value)
      const score = wrongMap ? null : scoreWarning(fill.scores, current, { home: teams.home.tag, away: teams.away.tag })
      const next: MapRead = {
        items: fill.items.map((i) => ({ ...i, filled: { ...fill[i.side][i.index]! } })),
        warnings: [wrongMap, score, ...fill.warnings].filter((w): w is string => w !== null),
        before: { home: map.home, away: map.away },
      }
      map.home = fill.home
      map.away = fill.away
      reads.value = { ...reads.value, [number]: next }
      return { ok: true }
    } finally {
      reading.value = null
    }
  }

  function remember(board: string, player: RosterName) {
    const key = aliasKey(board)
    if (!key || isNewPlayer(player.key)) return
    try {
      localStorage.setItem(ALIASES_KEY, JSON.stringify({ ...loadAliases(), [key]: { key: player.key, name: player.name } }))
    } catch {
      /* storage unavailable: the name is asked about again next time */
    }
  }

  // Once the caster picks (or changes) a row's player it's settled, and the name is remembered.
  watch(
    opts.form,
    () => {
      for (const [n, r] of Object.entries(reads.value)) {
        const map = mapOf(Number(n))
        if (!map) continue
        const open = r.items.filter((i) => {
          const line = map[i.side][i.index]
          if (line && line.key === i.filled.key) return true
          // Same numbers: the same row, not one that moved up after a row was removed.
          if (line?.key && line.kills === i.filled.kills && line.deaths === i.filled.deaths) remember(i.board, line)
          return line?.key === ''
        })
        if (open.length !== r.items.length) r.items = open
      }
    },
    { deep: true },
  )

  function dismiss(number: number) {
    reads.value = Object.fromEntries(Object.entries(reads.value).filter(([n]) => Number(n) !== number))
  }
  function undo(number: number) {
    const map = mapOf(number)
    const r = reads.value[number]
    dismiss(number)
    if (map && r) Object.assign(map, r.before)
  }
  const clear = () => (reads.value = {})
  watch(opts.matchId, clear)

  return { reading, reads, read, undo, dismiss, clear }
}
