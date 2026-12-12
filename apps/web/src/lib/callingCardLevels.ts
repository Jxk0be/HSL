/** Calling card levels: what's unlocked, in what order, and what comes next. The database re-checks every equip. */
export const MAX_LEVEL = 50

interface LeveledCard {
  name: string
  minLevel: number
  /** Null for the built-in designs, which go after uploaded cards of the same level. */
  createdAt: string | null
}

/** Lowest level first, then newest. */
export const byLevel = (a: LeveledCard, b: LeveledCard) =>
  a.minLevel - b.minLevel || (b.createdAt ?? '').localeCompare(a.createdAt ?? '')

/** A level that couldn't be read (null) locks nothing: the database still refuses, with the reason. */
export const isLocked = (card: LeveledCard, level: number | null) => level !== null && card.minLevel > level

/** The next level with cards to unlock, and their names; null when the player has them all. */
export function nextUnlock(cards: readonly LeveledCard[], level: number): { level: number; names: string[] } | null {
  const ahead = cards.filter((c) => c.minLevel > level).sort(byLevel)
  const next = ahead[0]?.minLevel
  return next === undefined ? null : { level: next, names: ahead.filter((c) => c.minLevel === next).map((c) => c.name) }
}

/** "A", "A and B", "A, B and 3 more" */
export function nameList(names: readonly string[], show = 2): string {
  const rest = names.length - show
  if (rest > 0) return `${names.slice(0, show).join(', ')} and ${rest} more`
  return names.length < 2 ? (names[0] ?? '') : `${names.slice(0, -1).join(', ')} and ${names.at(-1)}`
}

/** A typed level as a number, or null when it isn't a whole number from 1 to 50. */
export function parseLevel(raw: string): number | null {
  const text = raw.trim()
  const n = Number(text)
  return /^\d+$/.test(text) && n >= 1 && n <= MAX_LEVEL ? n : null
}
