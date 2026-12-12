import { describe, expect, it } from 'vitest'
import { ariaSort, kdValue, nextSort, sortRows } from '../tableSort'

const rows = [
  { name: 'bravo', kd: 1.2 },
  { name: 'Alpha', kd: null },
  { name: 'charlie', kd: 1.2 },
  { name: 'delta', kd: 2 },
]
const getters = { name: (r: (typeof rows)[number]) => r.name, kd: (r: (typeof rows)[number]) => r.kd }

describe('tableSort', () => {
  it('starts numbers high first and text A to Z, then flips', () => {
    expect(nextSort(null, 'kd', true)).toEqual({ key: 'kd', dir: 'desc' })
    expect(nextSort(null, 'name', false)).toEqual({ key: 'name', dir: 'asc' })
    expect(nextSort({ key: 'kd', dir: 'desc' }, 'kd', true)).toEqual({ key: 'kd', dir: 'asc' })
    expect(nextSort({ key: 'kd', dir: 'asc' }, 'name', false)).toEqual({ key: 'name', dir: 'asc' })
  })

  it('sorts numbers, keeps ties in order and puts empty values last both ways', () => {
    expect(sortRows(rows, { key: 'kd', dir: 'desc' }, getters).map((r) => r.name)).toEqual(['delta', 'bravo', 'charlie', 'Alpha'])
    expect(sortRows(rows, { key: 'kd', dir: 'asc' }, getters).map((r) => r.name)).toEqual(['bravo', 'charlie', 'delta', 'Alpha'])
  })

  it('sorts text ignoring case and leaves the input alone', () => {
    expect(sortRows(rows, { key: 'name', dir: 'asc' }, getters).map((r) => r.name)).toEqual(['Alpha', 'bravo', 'charlie', 'delta'])
    expect(rows[0]!.name).toBe('bravo')
    expect(sortRows(rows, null, getters)).toEqual(rows)
  })

  it('aria-sort and K/D', () => {
    expect(ariaSort({ key: 'kd', dir: 'asc' }, 'kd')).toBe('ascending')
    expect(ariaSort({ key: 'kd', dir: 'asc' }, 'name')).toBe('none')
    expect(kdValue(5, 0)).toBe(5)
    expect(kdValue(6, 4)).toBe(1.5)
  })
})
