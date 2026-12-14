/**
 * Sends uncaught errors to the client_errors table (log_client_error RPC, rate-limited in the
 * database). At most 5 distinct errors per page load; off in development. Admins see them on
 * /admin/health.
 */
import type { App } from 'vue'
import type { Router } from 'vue-router'
import { supabase } from './supabase'

const MAX_PER_PAGE = 5
const seen = new Set<string>()

/** Noise that isn't a site bug. */
const IGNORED = [/ResizeObserver loop/i, /^Script error\.?$/i, /Non-Error promise rejection captured/i]

function sessionId(): string {
  try {
    let id = sessionStorage.getItem('hal:session-id')
    if (!id) {
      id = Math.random().toString(36).slice(2) + Date.now().toString(36)
      sessionStorage.setItem('hal:session-id', id)
    }
    return id
  } catch {
    return 'no-storage'
  }
}

export function describeError(err: unknown): { message: string; stack: string | null } {
  if (err instanceof Error) return { message: `${err.name}: ${err.message}`, stack: err.stack ?? null }
  if (typeof err === 'string') return { message: err, stack: null }
  try {
    return { message: JSON.stringify(err), stack: null }
  } catch {
    return { message: String(err), stack: null }
  }
}

export function reportError(err: unknown, context?: string): void {
  const { message, stack } = describeError(err)
  if (!message || IGNORED.some((re) => re.test(message))) return
  const key = message.slice(0, 200)
  if (seen.has(key) || seen.size >= MAX_PER_PAGE) return
  seen.add(key)
  void supabase
    .rpc('log_client_error', {
      p_message: context ? `${message} [${context}]` : message,
      p_stack: stack ?? undefined,
      p_url: location.href.slice(0, 500),
      p_user_agent: navigator.userAgent.slice(0, 300),
      p_session_id: sessionId(),
      p_release: __APP_RELEASE__,
    })
    .then(
      () => undefined,
      () => undefined, // reporting must never throw
    )
}

/**
 * A deploy replaced the page code this tab expected. Every browser words it differently: Chrome and
 * Edge, Safari (two ways: Netlify answers a missing file with index.html, hence "text/html"), Firefox,
 * and Vite for a page's styles.
 */
export function isStaleChunk(err: unknown): boolean {
  const { message } = describeError(err)
  return /Failed to fetch dynamically imported module|Importing a module script failed|is not a valid JavaScript MIME type|error loading dynamically imported module|Unable to preload CSS/i.test(message)
}

const RELOADED_KEY = 'hal:reloaded-for-deploy'

/**
 * True when reloading can help: once per site version, so every deploy gets its reload but a page that
 * is really broken never reloads in a loop. False when storage is blocked (nothing to stop a loop).
 */
export function claimReload(release: string): boolean {
  try {
    if (sessionStorage.getItem(RELOADED_KEY) === release) return false
    sessionStorage.setItem(RELOADED_KEY, release)
    return true
  } catch {
    return false
  }
}

/** Open a page with a full load. Assigning the address we're already on (or only a new #hash) wouldn't reload. */
function loadFresh(fullPath: string): void {
  const url = new URL(fullPath, location.origin)
  const samePage = url.pathname === location.pathname && url.search === location.search
  if (!samePage) return location.assign(url)
  history.replaceState(history.state, '', url)
  location.reload()
}

export function installErrorReporter(app: App, router: Router): void {
  router.onError((err, to) => {
    if (isStaleChunk(err) && claimReload(__APP_RELEASE__)) return loadFresh(to.fullPath)
    reportError(err, 'router')
  })

  if (import.meta.env.DEV || import.meta.env.MODE === 'test') return

  app.config.errorHandler = (err, _instance, info) => {
    console.error(err)
    reportError(err, info)
  }
  window.addEventListener('error', (e) => reportError(e.error ?? e.message))
  window.addEventListener('unhandledrejection', (e) => reportError(e.reason, 'promise'))
}
