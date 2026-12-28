/** A team's Discord role color (teams.role_color): '#rrggbb' in lower case, or null if it never picked one. */

/** What a role looks like until the team picks a color. Mirrors TEAM_ROLE_COLOR in discord-sync/plan.ts. */
export const DEFAULT_ROLE_COLOR = '#c99400'

/** The ready-made choices. Teams can also pick any other color roleColorProblem() allows. */
export const ROLE_COLORS = [
  { name: 'Gold', value: DEFAULT_ROLE_COLOR },
  { name: 'Orange', value: '#f28c28' },
  { name: 'Coral', value: '#ff7f6a' },
  { name: 'Rose', value: '#e8567a' },
  { name: 'Pink', value: '#ff6fb5' },
  { name: 'Purple', value: '#a970ff' },
  { name: 'Indigo', value: '#7b83ff' },
  { name: 'Blue', value: '#4d9dff' },
  { name: 'Sky', value: '#5cc8ff' },
  { name: 'Cyan', value: '#2ed3d3' },
  { name: 'Teal', value: '#1fb598' },
  { name: 'Green', value: '#43c463' },
  { name: 'Lime', value: '#a5d93a' },
  { name: 'Yellow', value: '#f5e14b' },
  { name: 'Silver', value: '#c3c9d1' },
  { name: 'White', value: '#f2f2f2' },
] as const

const STAFF_COLORS = ['#d5a945', '#d91f2b'] // HSL Admin, HSL Staff
const MIN_DISTANCE = 45
const MIN_BRIGHTNESS = 100

const rgb = (hex: string) => [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16)) as [number, number, number]

/** Why a color can't be used, or null. Mirrors team_role_color_ok() in the database: change both. */
export function roleColorProblem(color: string | null): string | null {
  if (color === null) return null
  if (!/^#[0-9a-f]{6}$/.test(color)) return 'Pick a color.'
  const [r, g, b] = rgb(color)
  if (299 * r + 587 * g + 114 * b < MIN_BRIGHTNESS * 1000) return "That's too dark to read in Discord. Pick a lighter color."
  const near = STAFF_COLORS.some((s) => {
    const [sr, sg, sb] = rgb(s)
    return (r - sr) ** 2 + (g - sg) ** 2 + (b - sb) ** 2 < MIN_DISTANCE ** 2
  })
  return near ? "That's too close to the Staff role colors. Pick another one." : null
}
