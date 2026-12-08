import 'vue-router'

export {}

declare module 'vue-router' {
  interface RouteMeta {
    /** Page title (document title and placeholder heading). */
    title?: string
    /** Small caps label above the placeholder heading. */
    eyebrow?: string
    /** One-line description for placeholder pages. */
    description?: string
    /** Which guide step builds this page (placeholder pages show it). */
    buildStep?: number
    requiresAuth?: boolean
    /** Player/captain feature: needs a finished profile and no active ban. */
    player?: boolean
    /**
     * Staff access: 'any' staff role (Admin, Staff, Caster), 'admin' (Admin or Staff), or 'owner'
     * (Admins only; Staff see an "Admins only" notice, nav links hide it from them).
     */
    /** 'caster' = Caster, Admin or Staff (the Caster section). 'integrity' = Integrity Director or Admin (Player Integrity). */
    staff?: 'any' | 'caster' | 'integrity' | 'admin' | 'owner'
    /** Page chrome: the app shell (rail + top bar, default) or the slim public header. */
    layout?: 'app' | 'public'
    /** Tabs are kept in the URL hash: don't scroll on hash-only changes. */
    tabHash?: boolean
  }
}
