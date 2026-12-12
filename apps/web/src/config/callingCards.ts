/**
 * Calling cards: wide 15:4 banners in the league look, drawn as SVG in
 * components/cards/CallingCard.vue (one design per id). For now players can browse them on
 * /calling-cards and equip one (profiles.calling_card, shown on their player page). Keep the ids
 * in step with the profiles_calling_card_check constraint in the database. Only three built-ins
 * remain; the other seven were retired on Dec 8, 2026 (migration retire_builtin_calling_cards).
 */
export type CallingCardRarity = 'common' | 'rare' | 'epic' | 'legendary'

export type CallingCardId = 'the-order' | 'zeroed-in' | 'contour'

/** Staff edit these details in the Control center (table builtin_calling_cards); the list below is the fallback until it loads. */
export interface CallingCardDef {
  id: CallingCardId
  name: string
  rarity: CallingCardRarity
  description: string
}

export const callingCards: CallingCardDef[] = [
  { id: 'the-order', name: 'The Order', rarity: 'common', description: 'The hood, the glow, the crown. Reserved for the ones who run the league.' },
  { id: 'zeroed-in', name: 'Zeroed In', rarity: 'common', description: 'Range rings and a steady reticle. Every shot counted.' },
  { id: 'contour', name: 'Contour', rarity: 'common', description: 'Topographic lines from a map you know by heart.' },
]

export function isCallingCardId(v: unknown): v is CallingCardId {
  return typeof v === 'string' && callingCards.some((c) => c.id === v)
}

export function callingCardById(v: unknown): CallingCardDef | null {
  return callingCards.find((c) => c.id === v) ?? null
}

export const rarityLabel: Record<CallingCardRarity, string> = {
  common: 'Common',
  rare: 'Rare',
  epic: 'Epic',
  legendary: 'Legendary',
}
