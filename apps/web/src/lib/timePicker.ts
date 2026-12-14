/**
 * Pure rules behind UiDateTimePicker: a week of days, then an hour, the minutes and AM/PM. Dates
 * are calendar days (YYYY-MM-DD) in the picker's own time zone `tz`; results are UTC instants.
 */
import { addDays, mondayOf, toZoned, tzOffsetMinutes, zonedToUtc } from './time'

export type HalfDay = 'AM' | 'PM'
export interface PickedTime {
  date: string
  /** 1 to 12. */
  hour: number
  minute: number
  half: HalfDay
}

export const HOURS = [12, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11] as const
export const MINUTES = [0, 15, 30, 45] as const
const MINUTE = 60_000

/** The instant of a picked time in `tz`. */
export function pickedInstant(p: PickedTime, tz: string): Date {
  const h = (p.hour % 12) + (p.half === 'PM' ? 12 : 0)
  return zonedToUtc(p.date, `${String(h).padStart(2, '0')}:${String(p.minute).padStart(2, '0')}`, tz)
}

/** An instant split into the picker's parts. */
export function partsOf(at: Date, tz: string): PickedTime {
  const { date, time } = toZoned(at.toISOString(), tz)
  const [h, m] = time.split(':').map(Number) as [number, number]
  return { date, hour: h % 12 || 12, minute: m, half: h < 12 ? 'AM' : 'PM' }
}

export interface Range {
  min?: Date | null
  max?: Date | null
}
const within = (start: number, end: number, r: Range) => (!r.min || end >= r.min.getTime()) && (!r.max || start <= r.max.getTime())

/** The seven days (Monday first) of the week starting `monday`, with the ones out of range disabled. */
export function weekDays(monday: string, tz: string, range: Range): { date: string; disabled: boolean }[] {
  return Array.from({ length: 7 }, (_, i) => {
    const date = addDays(monday, i)
    const start = zonedToUtc(date, '00:00', tz).getTime()
    const last = zonedToUtc(date, '23:45', tz).getTime()
    return { date, disabled: !within(start, last, range) }
  })
}

/** Whether a week has any day in range (for the previous / next week buttons). */
export function weekInRange(monday: string, tz: string, range: Range): boolean {
  return weekDays(monday, tz, range).some((d) => !d.disabled)
}

export function minuteAllowed(p: PickedTime, tz: string, range: Range): boolean {
  const at = pickedInstant(p, tz).getTime()
  return within(at, at, range)
}

/** Whether any quarter hour of `p.hour` is in range. */
export function hourAllowed(p: PickedTime, tz: string, range: Range): boolean {
  const start = pickedInstant({ ...p, minute: 0 }, tz).getTime()
  return within(start, start + 45 * MINUTE, range)
}

/** `p` with its minutes moved to the nearest quarter hour in range, or unchanged when none is. */
export function snapMinute(p: PickedTime, tz: string, range: Range): PickedTime {
  if (minuteAllowed(p, tz, range)) return p
  const best = MINUTES.filter((m) => minuteAllowed({ ...p, minute: m }, tz, range)).sort(
    (a, b) => Math.abs(a - p.minute) - Math.abs(b - p.minute),
  )[0]
  return best === undefined ? p : { ...p, minute: best }
}

/** Monday of the week to open on: the picked day's, else the first week in range. */
export function openingWeek(picked: string | null, tz: string, range: Range, now = new Date()): string {
  return mondayOf(picked ?? toZoned((range.min ?? now).toISOString(), tz).date)
}

/** Whether two time zones show the same clock at `at`. */
export function sameClock(at: Date, a: string, b: string): boolean {
  return tzOffsetMinutes(at, a) === tzOffsetMinutes(at, b)
}

/** "Central Time" for America/Chicago. */
export function timeZoneName(tz: string, at = new Date()): string {
  try {
    const parts = new Intl.DateTimeFormat('en-US', { timeZone: tz, timeZoneName: 'longGeneric' }).formatToParts(at)
    return parts.find((p) => p.type === 'timeZoneName')?.value ?? tz
  } catch {
    return tz
  }
}

/** "Sat, Dec 19 · 8:30 PM" in `tz`. */
export function formatIn(at: Date, tz: string): string {
  const day = new Intl.DateTimeFormat('en-US', { timeZone: tz, weekday: 'short', month: 'short', day: 'numeric' }).format(at)
  const time = new Intl.DateTimeFormat('en-US', { timeZone: tz, hour: 'numeric', minute: '2-digit' }).format(at)
  return `${day} · ${time}`
}
