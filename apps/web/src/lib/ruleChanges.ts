/**
 * The rulebook's "Recent changes" as plain data for the bot. The build writes it to
 * /rule-changes.json (vite.config.ts) and the scheduler posts entries it hasn't seen in
 * #announcements with @everyone (supabase/functions/_shared/rule_updates.ts).
 * The file also carries the #rules summary (rules/discord-summary.md), which the bot keeps posted.
 * No imports: vite.config.ts runs this in Node, where lib/rulebook.ts can't (it needs a DOM).
 */
export interface RuleChange {
  /**
   * Date plus the rule numbers, so rewording an announced entry doesn't ping everyone again.
   * An entry with no rule numbers uses its text instead.
   */
  id: string
  date: string
  text: string
}

const ENTRY_RE = /^- \*\*(.+?)\*\*\s*[·:—-]?\s*(.+)$/
const RULE_RE = /(?<![\w.#/[])\d{1,2}\.\d{1,2}(?!\w|\.\d|\])/g

/** Everything from the first section on: the rules themselves, without the intro and the change list. */
export function ruleText(source: string): string {
  const src = source.replace(/\r\n/g, '\n')
  const at = src.search(/^## /m)
  return at === -1 ? '' : src.slice(at).replace(/<!--[\s\S]*?-->/g, '').replace(/\s+/g, ' ').trim()
}

/** Newest first, as in the file. */
export function ruleChanges(source: string): RuleChange[] {
  const head = source.replace(/\r\n/g, '\n').split(/^## /m)[0]!
  const list = head.split(/^Recent changes:?[ \t]*$/im)[1] ?? ''
  const out: RuleChange[] = []
  // A wrapped entry continues on indented lines.
  for (const line of list.replace(/\n[ \t]+(?=\S)/g, ' ').split('\n')) {
    const m = ENTRY_RE.exec(line.trim())
    if (!m) continue
    const text = m[2]!
      .replace(/\[([^\]]+)\]\([^)]*\)/g, '$1')
      .replace(/\*\*|`/g, '')
      .trim()
    const rules = [...new Set(text.match(RULE_RE) ?? [])].sort()
    out.push({ id: `${m[1]!.trim()}|${rules.length ? rules.join(',') : text.slice(0, 80)}`, date: m[1]!.trim(), text })
  }
  return out
}

/** The #rules summary: one Discord message per "# " heading. */
export function rulesSummary(source: string): { title: string; body: string }[] {
  const text = source.replace(/\r\n/g, '\n').replace(/<!--[\s\S]*?-->/g, '')
  return text
    .split(/^# /m)
    .slice(1)
    .map((s) => {
      const end = s.indexOf('\n')
      return { title: s.slice(0, end).trim(), body: s.slice(end).trim() }
    })
}
