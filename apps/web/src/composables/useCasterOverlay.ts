import { onScopeDispose, ref } from 'vue'
import { supabase } from '@/lib/supabase'
import { shortGamertag } from '@/lib/players'
import type { NameplateTeam } from '@/lib/casterOverlay'

export interface OverlayCaster {
  /** Activision ID without its number; null when they have none. Never the Discord name: the link is public. */
  name: string | null
  team: NameplateTeam | null
}

const REFRESH_MS = 60_000
const RETRY_MS = 10_000

/**
 * The caster behind an overlay link, read the way a signed-out visitor sees them (OBS has no
 * session). Null for someone who can't cast. Checks again every minute; a failed read keeps what's shown.
 */
export function useCasterOverlay(userId: string) {
  const caster = ref<OverlayCaster | null>(null)
  const loading = ref(true)
  let timer: ReturnType<typeof setTimeout> | undefined
  let stopped = false

  async function load() {
    let ok = false
    try {
      ok = await read()
    } catch {
      // Offline: tried again below.
    }
    if (!stopped) timer = setTimeout(load, ok ? REFRESH_MS : RETRY_MS)
  }

  async function read(): Promise<boolean> {
    const [profile, roles, spots] = await Promise.all([
      supabase.from('profiles').select('activision_id').eq('id', userId).maybeSingle(),
      supabase.from('staff_roles').select('role').eq('user_id', userId).in('role', ['owner', 'admin', 'caster']),
      supabase
        .from('team_members')
        .select('team:teams!inner(name, tag, logo_url, season:seasons!inner(status))')
        .eq('user_id', userId)
        .is('left_at', null)
        .eq('is_emergency', false)
        .eq('team.status', 'approved')
        .is('team.banned_at', null)
        .in('team.season.status', ['signups', 'regular', 'playoffs']),
    ])
    if (profile.error || roles.error || spots.error) return false
    const team = spots.data[0]?.team
    const next: OverlayCaster | null =
      profile.data && roles.data.length
        ? {
            name: profile.data.activision_id ? shortGamertag(profile.data.activision_id) : null,
            team: team ? { name: team.name, tag: team.tag, logoUrl: team.logo_url } : null,
          }
        : null
    // Unchanged = no redraw on stream.
    if (JSON.stringify(next) !== JSON.stringify(caster.value)) caster.value = next
    loading.value = false
    return true
  }

  void load()
  onScopeDispose(() => {
    stopped = true
    clearTimeout(timer)
  })
  return { caster, loading }
}
