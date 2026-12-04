/**
 * Calling cards: wide 15:4 banners in the league look, drawn as SVG in
 * components/cards/CallingCard.vue (one design per id). For now players can browse them on
 * /calling-cards and equip one (profiles.calling_card, shown on their player page). Keep the ids
 * in step with the profiles_calling_card_check constraint in the database.
 */
export type CallingCardRarity = 'common' | 'rare' | 'epic' | 'legendary'

export type CallingCardId =
  | 'the-order'
  | 'redline'
  | 'grid-lock'
  | 'zeroed-in'
  | 'signal-lost'
  | 'ashfall'
  | 'backdoor'
  | 'contour'
  | 'hex-plate'
  | 'night-shift'

export interface CallingCardDef {
  id: CallingCardId
  name: string
  rarity: CallingCardRarity
  description: string
}

export const callingCards: CallingCardDef[] = [
  { id: 'the-order', name: 'The Order', rarity: 'legendary', description: 'The hood, the glow, the crown. Reserved for the ones who run the league.' },
  { id: 'night-shift', name: 'Night Shift', rarity: 'epic', description: 'A gold moon over the city and searchlights that never find you.' },
  { id: 'grid-lock', name: 'Grid Lock', rarity: 'epic', description: 'An endless grid rolling toward a banded gold sun.' },
  { id: 'ashfall', name: 'Ashfall', rarity: 'epic', description: 'Embers drifting up off a burnt ridge line.' },
  { id: 'redline', name: 'Redline', rarity: 'rare', description: 'Full sprint, no brakes. Speed streaks in league gold.' },
  { id: 'signal-lost', name: 'Signal Lost', rarity: 'rare', description: 'A corrupted broadcast that refuses to stay dead.' },
  { id: 'backdoor', name: 'Backdoor', rarity: 'rare', description: 'Circuit traces with a live signal running through them.' },
  { id: 'zeroed-in', name: 'Zeroed In', rarity: 'common', description: 'Range rings and a steady reticle. Every shot counted.' },
  { id: 'contour', name: 'Contour', rarity: 'common', description: 'Topographic lines from a map you know by heart.' },
  { id: 'hex-plate', name: 'Hex Plate', rarity: 'common', description: 'Armor plating with a light sweep across it.' },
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
