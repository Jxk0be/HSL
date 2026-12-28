import { assertEquals } from 'jsr:@std/assert@1'
import { desiredRoles, divisionRolePlan, FIXED_ROLE_SPECS, oldestRoleNamed, roleDiff, teamChannelName, teamChannelOverwrites, teamRolePlacement, teamRoleColor, teamRolePatch, teamVoiceChannelName, teamVoiceOverwrites, type FixedRoles, championRoleName, championRolePlacement } from './plan.ts'

// Matches the real server: bot 7, admin 6, caster 5, captain 4, player 3, free agent 2, new team role 1.
const guildRoles = [
  { id: '100', position: 0 }, // @everyone
  { id: '107', position: 7 },
  { id: '106', position: 6 },
  { id: '105', position: 5 },
  { id: '104', position: 4 },
  { id: '103', position: 3 },
  { id: '102', position: 2 },
  { id: '101', position: 1 },
]

Deno.test('a new team role moves directly above Player', () => {
  assertEquals(teamRolePlacement(guildRoles, '101', '103', '104'), [
    { id: '102', position: 1 },
    { id: '103', position: 2 },
    { id: '101', position: 3 },
  ])
})

Deno.test('a team role already between Player and Captain stays put', () => {
  const placed = guildRoles.map((r) => ({ ...r, position: { '101': 3, '102': 1, '103': 2 }[r.id] ?? r.position }))
  assertEquals(teamRolePlacement(placed, '101', '103', '104'), [])
})

Deno.test('a team role above Captain is moved down', () => {
  const high = guildRoles.map((r) => (r.id === '101' ? { ...r, position: 5 } : r.id === '105' ? { ...r, position: 1 } : r))
  // order by position: 105(1),102(2),103(3),104(4),101(5),106,107 -> 105,102,103,101,104,106,107
  assertEquals(teamRolePlacement(high, '101', '103', '104'), [{ id: '101', position: 4 }, { id: '104', position: 5 }])
})

const fixed: FixedRoles = { captain: 'cap', free_agent: 'fa', admin: 'adm', staff: 'stf', caster: 'cst', integrity: 'int', player: 'ply' }
const base = { teamRoleId: null, isCaptain: false, isFreeAgent: false, profileComplete: true, banned: false, staffRoles: [] }

Deno.test('rostered captain gets team, player and captain roles', () => {
  assertEquals([...desiredRoles({ ...base, teamRoleId: 't1', isCaptain: true }, fixed)].sort(), ['cap', 'ply', 't1'])
})

Deno.test('free agents need a complete profile and no ban', () => {
  assertEquals([...desiredRoles({ ...base, isFreeAgent: true }, fixed)], ['fa'])
  assertEquals([...desiredRoles({ ...base, isFreeAgent: true, profileComplete: false }, fixed)], [])
  assertEquals([...desiredRoles({ ...base, isFreeAgent: true, banned: true }, fixed)], [])
})

Deno.test('staff roles: Admin (owner) gets HSL Admin + HSL Staff, Staff (admin) only HSL Staff', () => {
  assertEquals([...desiredRoles({ ...base, staffRoles: ['owner'] }, fixed)], ['adm', 'stf'])
  assertEquals([...desiredRoles({ ...base, staffRoles: ['admin'] }, fixed)], ['stf'])
  assertEquals([...desiredRoles({ ...base, staffRoles: ['caster'] }, fixed)], ['cst'])
  assertEquals([...desiredRoles({ ...base, staffRoles: ['admin', 'caster'] }, fixed)], ['stf', 'cst'])
})

Deno.test('Integrity Director gets only its own role (not HSL Staff)', () => {
  assertEquals([...desiredRoles({ ...base, staffRoles: ['integrity'] }, fixed)], ['int'])
  assertEquals([...desiredRoles({ ...base, staffRoles: ['admin', 'integrity'] }, fixed)], ['stf', 'int'])
  assertEquals(FIXED_ROLE_SPECS.integrity.name, 'Integrity Director')
})

Deno.test('FIXED_ROLE_SPECS names the HSL Admin, Staff and Caster roles', () => {
  assertEquals(FIXED_ROLE_SPECS.admin.name, 'HSL Admin')
  assertEquals(FIXED_ROLE_SPECS.staff.name, 'HSL Staff')
  assertEquals(FIXED_ROLE_SPECS.caster.name, 'HSL Caster')
})

Deno.test('roleDiff only removes roles HSL manages', () => {
  const managed = new Set(['cap', 'fa', 'adm', 'stf', 'cst', 'ply', 't1', 't2'])
  const diff = roleDiff(['booster', 'fa', 't2'], new Set(['t1', 'ply']), managed)
  assertEquals(diff, { add: ['t1', 'ply'], remove: ['fa', 't2'] })
  assertEquals(roleDiff(['t1', 'ply'], new Set(['t1', 'ply']), managed), { add: [], remove: [] })
})

Deno.test('team channel names', () => {
  // Matches what Discord stored when tested on the real server.
  assertEquals(teamChannelName('tV', 'Team Vectorize'), '【𝘁𝗩】𝗧𝗲𝗮𝗺-𝗩𝗲𝗰𝘁𝗼𝗿𝗶𝘇𝗲')
  assertEquals(teamChannelName('ÉLT', 'Élite 2!'), '【𝗘𝗟𝗧】𝗘𝗹𝗶𝘁𝗲-𝟮')
  assertEquals(teamChannelName('??', '!!'), 'team')
  assertEquals(teamChannelName('AB', 'x'.repeat(60)).length <= 100, true)
})

Deno.test('team channel is hidden from everyone but the team, staff and the bot', () => {
  const o = teamChannelOverwrites({ guildId: 'g', teamRoleId: 't', staffRoleId: 'a', botUserId: 'b' })
  assertEquals(o[0], { id: 'g', type: 0, deny: '1024' })
  assertEquals(o.map((x) => x.id), ['g', 't', 'a', 'b'])
  assertEquals(o[3]?.type, 1)
})

Deno.test('team voice channel name keeps spaces and capitals', () => {
  assertEquals(teamVoiceChannelName('tV', 'Team Vectorize'), '🔊 【tV】 Team Vectorize')
  assertEquals(teamVoiceChannelName('', ''), '🔊 Team')
  assertEquals(teamVoiceChannelName('AB', 'x'.repeat(200)).length <= 100, true)
})

Deno.test('team voice channel is private: hidden and no connect for everyone else', () => {
  const o = teamVoiceOverwrites({ guildId: 'g', teamRoleId: 't', staffRoleId: 'a', botUserId: 'b' })
  assertEquals(o[0], { id: 'g', type: 0, deny: String((1n << 10n) | (1n << 20n)) })
  assertEquals(o.map((x) => x.id), ['g', 't', 'a', 'b'])
  const team = BigInt(o[1]!.allow!)
  for (const bit of [10n, 20n, 21n, 9n, 25n]) assertEquals((team & (1n << bit)) !== 0n, true)
  // View Channel + Connect: without Connect, Discord refuses every later edit (50001).
  assertEquals(o[3], { id: 'b', type: 1, allow: String((1n << 10n) | (1n << 20n)) })
})

Deno.test('oldestRoleNamed picks the oldest same-name role, ignoring case', () => {
  const roles = [
    { id: '1579936605022457988', name: 'Integrity Director' },
    { id: '1579936604821127209', name: 'integrity director' },
    { id: '1579936604900818985', name: 'Integrity Director' },
    { id: '1', name: 'Captain' },
  ]
  assertEquals(oldestRoleNamed(roles, 'Integrity Director')?.id, '1579936604821127209')
  assertEquals(oldestRoleNamed(roles, 'HSL Admin'), undefined)
})

Deno.test('a rostered player gets the division role with the team role, never without one', () => {
  assertEquals([...desiredRoles({ ...base, teamRoleId: 't1', divisionRoleId: 'd1' }, fixed)].sort(), ['d1', 'ply', 't1'])
  assertEquals([...desiredRoles({ ...base, isFreeAgent: true, divisionRoleId: 'd1' }, fixed)], ['fa'])
})

Deno.test('division roles only in a running season with 2+ divisions', () => {
  const d = (id: string, season_id: string, role: string | null = null) => ({ id, season_id, name: id, tier: 1, discord_role_id: role })
  const ids = (p: ReturnType<typeof divisionRolePlan>) => [p.keep.map((x) => x.id), p.drop.map((x) => x.id)]
  assertEquals(ids(divisionRolePlan([d('a', 's1')], new Set(['s1']))), [[], []]) // Season 1
  assertEquals(ids(divisionRolePlan([d('a', 's2'), d('b', 's2', 'r')], new Set(['s2']))), [['a', 'b'], []])
  assertEquals(ids(divisionRolePlan([d('a', 's2', 'r1'), d('b', 's2')], new Set())), [[], ['a']]) // ended, or a draft
  assertEquals(ids(divisionRolePlan([d('a', 's2', 'r1')], new Set(['s2']))), [[], ['a']]) // the other one was deleted
})

Deno.test('a champion keeps the role on any team, as a free agent, and with none', () => {
  assertEquals([...desiredRoles({ ...base, championRoleIds: ['c1'] }, fixed)], ['c1'])
  assertEquals([...desiredRoles({ ...base, teamRoleId: 't1', championRoleIds: ['c1', 'c2'] }, fixed)].sort(), ['c1', 'c2', 'ply', 't1'])
  assertEquals([...desiredRoles({ ...base, banned: true, isFreeAgent: true, championRoleIds: ['c1'] }, fixed)], ['c1'])
})

Deno.test('champion role names leave the league name out', () => {
  assertEquals(championRoleName('Season 1', null), 'Season 1 Champ')
  assertEquals(championRoleName('HSL: Season 2', 'HSL Ascension'), 'Season 2 Ascension Champ')
  assertEquals(championRoleName('HSL: Season 2', 'Genesis'), 'Season 2 Genesis Champ')
})

Deno.test('a champion role goes right above Captain and older champions, and stays once above', () => {
  const list = (ids: string[]) => ids.map((id, i) => ({ id, position: i }))
  const order = (ids: string[], role: string, champs: string[]) => {
    const roles = list(ids)
    const moves = championRolePlacement(roles, role, '3', new Set(champs))
    return roles
      .map((r) => moves.find((m) => m.id === r.id) ?? r)
      .sort((a, b) => a.position - b.position)
      .map((r) => r.id)
  }
  // everyone, new role, player, captain, staff
  assertEquals(order(['0', '9', '2', '3', '5'], '9', ['9']), ['0', '2', '3', '9', '5'])
  assertEquals(order(['0', '10', '2', '3', '9', '5'], '10', ['9', '10']), ['0', '2', '3', '9', '10', '5'])
  assertEquals(championRolePlacement(list(['0', '2', '3', '5', '9']), '9', '3', new Set(['9'])), [])
  assertEquals(championRolePlacement(list(['0', '9']), '9', '3', new Set()), [])
  // Roles above the new spot (staff, the bot itself) never move.
  assertEquals(championRolePlacement(list(['0', '9', '2', '3', '5']), '9', '3', new Set()).some((m) => m.id === '5'), false)
})

Deno.test('a team role follows the color picked on the site, and is left alone without one', () => {
  assertEquals(teamRoleColor('#4d9dff'), 0x4d9dff)
  assertEquals(teamRoleColor(null), null)
  assertEquals(teamRoleColor('blue'), null)
  const role = { name: 'Seraphs', color: 0x123456 }
  assertEquals(teamRolePatch(role, { name: 'Seraphs', role_color: null }), null)
  assertEquals(teamRolePatch(role, { name: 'Seraphs', role_color: '#123456' }), null)
  assertEquals(teamRolePatch(role, { name: 'Seraphs', role_color: '#4d9dff' }), { color: 0x4d9dff })
  assertEquals(teamRolePatch(role, { name: 'Night Owls', role_color: '#4d9dff' }), { name: 'Night Owls', color: 0x4d9dff })
})
