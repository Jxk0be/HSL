import type { Component } from 'vue'
import {
  ArrowLeftRight,
  Award,
  BookOpen,
  Dices,
  CirclePlay,
  Compass,
  ClipboardList,
  ListOrdered,
  Repeat2,
  Handshake,
  House,
  Map,
  Network,
  Medal,
  Radio,
  ScrollText,
  Shield,
  Swords,
  Target,
  Trophy,
  Tv,
  UserSearch,
  Users,
} from 'lucide-vue-next'
import type { NavIcon, NavItem } from '@/config/site'

/** Icon component for each nav item. */
export const navIcons: Record<NavIcon, Component> = {
  home: House,
  season: Trophy,
  matches: Swords,
  teams: Shield,
  leaderboard: ClipboardList,
  watch: Tv,
  casters: Radio,
  'free-agents': UserSearch,
  players: Users,
  maps: Map,
  rules: BookOpen,
  guides: CirclePlay,
  start: Compass,
  audit: ScrollText,
  standings: ListOrdered,
  eights: Dices,
  pickem: Target,
  compare: ArrowLeftRight,
  records: Award,
  awards: Medal,
  transactions: Repeat2,
  tournaments: Network,
  scrims: Handshake,
}

export function isNavActive(to: string, path: string): boolean {
  return to === '/' ? path === '/' : path === to || path.startsWith(`${to}/`)
}

/** A grouped page is active on its own path and on any path listed in `also`, but not on those in `except`. */
export function isItemActive(item: NavItem, path: string): boolean {
  if (item.except?.includes(path)) return false
  return [item.to, ...(item.also ?? [])].some((to) => isNavActive(to, path))
}
