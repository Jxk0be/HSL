import nightVision from '@/assets/home/scout-1400.avif'

/**
 * Our own soldier renders for page headers and panels, one pose per page: four in a line for My Team, four
 * against four for 8s, and so on. The renderer is only in import/home-hero-source/ (gitignored).
 */
export type SceneName =
  | 'backs' | 'booth' | 'brief' | 'command' | 'crowd' | 'eights' | 'faceoff' | 'final' | 'formation' | 'gap' | 'gate' | 'heads'
  | 'interview' | 'judges' | 'ladder' | 'leader' | 'lineup' | 'lone' | 'lookout' | 'mic' | 'nightVision' | 'podium' | 'recon' | 'record'
  | 'recruit' | 'scrim' | 'spotlight' | 'squads' | 'trade' | 'twins' | 'witness'

const files = import.meta.glob<string>('../../assets/scenes/*.avif', { eager: true, query: '?url', import: 'default' })

/** Width / height of the renders that aren't the usual header strip. */
const RATIOS: Partial<Record<SceneName, number>> = { gate: 1100 / 1400, leader: 1840 / 640, nightVision: 2464 / 1000 }

export function scene(name: SceneName): { src: string; ratio: number } {
  const src = name === 'nightVision' ? nightVision : (files[`../../assets/scenes/${name}.avif`] ?? '')
  return { src, ratio: RATIOS[name] ?? 1840 / 520 }
}
