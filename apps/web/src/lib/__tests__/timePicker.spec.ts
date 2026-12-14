import { describe, expect, it } from 'vitest'
import { formatIn, hourAllowed, minuteAllowed, openingWeek, partsOf, pickedInstant, sameClock, snapMinute, timeZoneName, weekDays, weekInRange } from '../timePicker'

const ET = 'America/New_York'
const CT = 'America/Chicago'
// Playoff round 1: Monday Dec 14 to Saturday Dec 19, 10 PM ET.
const range = { min: new Date('2026-12-16T20:10:00Z'), max: new Date('2026-12-20T03:00:00Z') }
const sat = { date: '2026-12-19', hour: 10, minute: 0, half: 'PM' as const }

describe('time picker', () => {
  it('turns a picked time into an instant in the picker zone and back', () => {
    expect(pickedInstant({ date: '2026-12-19', hour: 8, minute: 30, half: 'PM' }, ET).toISOString()).toBe('2026-12-20T01:30:00.000Z')
    expect(pickedInstant({ date: '2026-12-19', hour: 7, minute: 30, half: 'PM' }, CT).toISOString()).toBe('2026-12-20T01:30:00.000Z')
    expect(partsOf(new Date('2026-12-20T01:30:00Z'), CT)).toEqual({ date: '2026-12-19', hour: 7, minute: 30, half: 'PM' })
  })

  it('handles noon and midnight', () => {
    for (const half of ['AM', 'PM'] as const) {
      const p = { date: '2026-12-19', hour: 12, minute: 15, half }
      const at = pickedInstant(p, ET)
      expect(at.toISOString()).toBe(half === 'AM' ? '2026-12-19T05:15:00.000Z' : '2026-12-19T17:15:00.000Z')
      expect(partsOf(at, ET)).toEqual(p)
    }
  })

  it('uses the right offset on both sides of daylight saving time', () => {
    const noon = (date: string) => pickedInstant({ date, hour: 12, minute: 0, half: 'PM' }, ET).toISOString()
    expect(noon('2027-03-13')).toBe('2027-03-13T17:00:00.000Z')
    expect(noon('2027-03-14')).toBe('2027-03-14T16:00:00.000Z')
  })

  it('only offers days in range', () => {
    expect(weekDays('2026-12-14', ET, range).map((d) => d.disabled)).toEqual([true, true, false, false, false, false, true])
    expect(weekInRange('2026-12-07', ET, range)).toBe(false)
    expect(weekInRange('2026-12-21', ET, range)).toBe(false)
    expect(weekInRange('2027-01-04', ET, { min: range.min })).toBe(true)
  })

  it('only offers times in range and moves the minutes when the hour needs it', () => {
    expect(hourAllowed(sat, ET, range)).toBe(true)
    expect(minuteAllowed({ ...sat, minute: 15 }, ET, range)).toBe(false)
    expect(hourAllowed({ ...sat, hour: 11 }, ET, range)).toBe(false)
    expect(snapMinute({ ...sat, minute: 30 }, ET, range).minute).toBe(0)
    // 3:10 PM is the earliest on Wednesday: 3 PM is offered, from 3:15.
    const wed = { date: '2026-12-16', hour: 3, minute: 0, half: 'PM' as const }
    expect(hourAllowed(wed, ET, range)).toBe(true)
    expect(snapMinute(wed, ET, range).minute).toBe(15)
  })

  it('opens on the picked week, else the first one in range', () => {
    expect(openingWeek('2027-01-06', ET, range)).toBe('2027-01-04')
    expect(openingWeek(null, ET, range)).toBe('2026-12-14')
  })

  it('names and compares time zones', () => {
    const at = new Date('2026-12-20T01:30:00Z')
    expect(timeZoneName(CT, at)).toBe('Central Time')
    expect(sameClock(at, ET, 'America/Detroit')).toBe(true)
    expect(sameClock(at, ET, CT)).toBe(false)
    expect(formatIn(at, CT)).toBe('Sat, Dec 19 · 7:30 PM')
  })
})
