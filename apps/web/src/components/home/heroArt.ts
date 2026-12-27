import duelFull from '@/assets/home/duel-2464.avif'
import duelWide from '@/assets/home/duel-1400.avif'
import duelTall from '@/assets/home/duel-tall.avif'
import duel from '@/assets/home/duel.webp'
import scoutFull from '@/assets/home/scout-2464.avif'
import scoutWide from '@/assets/home/scout-1400.avif'
import scoutTall from '@/assets/home/scout-tall.avif'
import scout from '@/assets/home/scout.webp'
import smokeFull from '@/assets/home/smoke-2464.avif'
import smokeWide from '@/assets/home/smoke-1400.avif'
import smokeTall from '@/assets/home/smoke-tall.avif'
import smoke from '@/assets/home/smoke.webp'
import squadFull from '@/assets/home/squad-2464.avif'
import squadWide from '@/assets/home/squad-1400.avif'
import squadTall from '@/assets/home/squad-tall.avif'
import squad from '@/assets/home/squad.webp'
import type { HeroArt } from '@/lib/homeSlides'

/**
 * Our own renders: operators in league kit, one wearing the logo as a mask. `tall` is the phone crop, `fallback`
 * is for browsers without AVIF. The renderer is only in import/home-hero-source/ (gitignored).
 */
export const heroArt: Record<HeroArt, { full: string; wide: string; tall: string; fallback: string }> = {
  squad: { full: squadFull, wide: squadWide, tall: squadTall, fallback: squad },
  scout: { full: scoutFull, wide: scoutWide, tall: scoutTall, fallback: scout },
  smoke: { full: smokeFull, wide: smokeWide, tall: smokeTall, fallback: smoke },
  duel: { full: duelFull, wide: duelWide, tall: duelTall, fallback: duel },
}
