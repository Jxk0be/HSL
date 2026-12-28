import { describe, expect, it } from 'vitest'
import { DEFAULT_ROLE_COLOR, ROLE_COLORS, roleColorProblem } from '../teamColors'

describe('team role colors', () => {
  it('allows every ready-made color, each once', () => {
    for (const c of ROLE_COLORS) expect(roleColorProblem(c.value), c.name).toBeNull()
    expect(new Set(ROLE_COLORS.map((c) => c.value)).size).toBe(ROLE_COLORS.length)
    expect(ROLE_COLORS[0].value).toBe(DEFAULT_ROLE_COLOR)
  })

  it('allows no choice', () => expect(roleColorProblem(null)).toBeNull())

  // The same lists as supabase/tests/team_role_color_test.sql.
  it('refuses dark colors, staff lookalikes and anything that is not #rrggbb', () => {
    for (const c of ['#000000', '#313338', '#0000ff']) expect(roleColorProblem(c), c).toMatch(/dark/)
    for (const c of ['#d5a945', '#d8ad4a', '#e03038']) expect(roleColorProblem(c), c).toMatch(/Staff/)
    for (const c of ['#d91f2b', '#FFFFFF', 'ffffff', '#fff', 'red', '']) expect(roleColorProblem(c), c).not.toBeNull()
  })
})
