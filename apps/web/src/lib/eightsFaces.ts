/** Who's behind a name on the 8s page: the 8s state has names only, the player directory has the rest. */
export interface EightsFace {
  id: string
  avatarUrl: string | null
  callingCard: string | null
}
interface DirectoryRow extends EightsFace {
  discordUsername: string | null
  activisionId: string | null
}

const key = (name: string) => name.trim().toLowerCase()

/**
 * Players by Activision ID and Discord name, ignoring case (signed-in viewers get Discord names from
 * the 8s state, others Activision IDs). An Activision ID wins over somebody else's Discord name; a
 * Discord name two players share is left out, so nobody is shown as someone else.
 */
export function indexFaces(players: readonly DirectoryRow[]): Map<string, EightsFace> {
  const byDiscord = new Map<string, EightsFace | null>()
  const byActivision = new Map<string, EightsFace>()
  for (const p of players) {
    const face: EightsFace = { id: p.id, avatarUrl: p.avatarUrl, callingCard: p.callingCard }
    if (p.activisionId) byActivision.set(key(p.activisionId), face)
    if (p.discordUsername) byDiscord.set(key(p.discordUsername), byDiscord.has(key(p.discordUsername)) ? null : face)
  }
  const out = new Map<string, EightsFace>()
  for (const [k, f] of byDiscord) if (f) out.set(k, f)
  for (const [k, f] of byActivision) out.set(k, f)
  return out
}

export const findFace = (faces: ReadonlyMap<string, EightsFace>, name: string): EightsFace | null => faces.get(key(name)) ?? null
