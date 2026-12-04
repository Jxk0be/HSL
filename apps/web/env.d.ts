/// <reference types="vite/client" />

interface ImportMetaEnv {
  readonly VITE_SUPABASE_URL: string
  readonly VITE_SUPABASE_PUBLISHABLE_KEY: string
  readonly VITE_DISCORD_INVITE_URL: string
  /** Link to the #lf-8s channel (https://discord.com/channels/<guild>/<channel>); falls back to the invite. */
  readonly VITE_DISCORD_EIGHTS_URL?: string
  /** Public site URL, e.g. https://example.netlify.app (Open Graph tags, Discord links). */
  readonly VITE_SITE_URL?: string
  /** HSL Discord server id, for "Open in Discord" channel links (optional). */
  readonly VITE_DISCORD_GUILD_ID?: string
}
interface ImportMeta {
  readonly env: ImportMetaEnv
}

/** Last commit touching rules/rulebook.md at build time (see vite.config.ts). */
declare const __RULEBOOK_COMMIT__: { date: string } | null

/** Short commit hash of this build (Netlify COMMIT_REF or git), or "dev". */
declare const __APP_RELEASE__: string

/**
 * Fontsource weight entry points without the .css suffix (this package's exports map "./*" to
 * "./*.css", so "…/800.css" would resolve to "800.css.css").
 */
declare module '@fontsource/big-shoulders-display/*'
