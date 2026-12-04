import { describe, expect, it } from 'vitest'
import { roleLabel, sortRoles, topRoleLabel } from '../roles'

describe('roleLabel', () => {
  it('maps stored roles to HSL labels', () => {
    expect(roleLabel('owner')).toBe('Admin')
    expect(roleLabel('admin')).toBe('Staff')
    expect(roleLabel('caster')).toBe('Caster')
  })
  it('handles audit feed values', () => {
    expect(roleLabel('system')).toBe('HSL bot')
    expect(roleLabel(null)).toBe('Staff')
    expect(roleLabel('other')).toBe('Other')
  })
})

describe('sortRoles / topRoleLabel', () => {
  it('orders Admin, Staff, Caster', () => {
    expect(sortRoles(['caster', 'owner', 'admin'])).toEqual(['owner', 'admin', 'caster'])
    expect(topRoleLabel(['caster', 'admin'])).toBe('Staff')
    expect(topRoleLabel([])).toBeNull()
  })
})
