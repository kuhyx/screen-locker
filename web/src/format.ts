/** Pure formatting helpers, shared by the three views. */

const MINUTE = 60
const HOUR = 60 * MINUTE
const DAY = 24 * HOUR

/**
 * Render a duration in seconds as a short human age ("3m", "5h", "2d").
 *
 * Returns "unknown" for null so a missing timestamp can never be mistaken for
 * a fresh one — the whole point of the Health view is that silence is visible.
 */
export function formatAge(seconds: number | null): string {
  if (seconds === null) return 'unknown'
  if (seconds < 0) return 'future'
  if (seconds < MINUTE) return `${String(Math.floor(seconds))}s`
  if (seconds < HOUR) return `${String(Math.floor(seconds / MINUTE))}m`
  if (seconds < DAY) return `${String(Math.floor(seconds / HOUR))}h`
  return `${String(Math.floor(seconds / DAY))}d`
}

/** Render an ISO-8601 timestamp as a local "MMM DD HH:MM" stamp. */
export function formatStamp(iso: string): string {
  const when = new Date(iso)
  if (Number.isNaN(when.getTime())) return iso
  return when.toLocaleString(undefined, {
    month: 'short',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
  })
}

/**
 * One word for a decision reason slug.
 *
 * Falls back to the slug with underscores stripped, so a reason added to the
 * Python side later still reads sensibly here instead of rendering blank.
 */
export function describeReason(reason: string): string {
  const known: Record<string, string> = {
    enforced: 'Locked',
    weekly_minimum_met: 'Weekly',
    scheduled_skip_day: 'Scheduled',
    relaxed_day: 'Relaxed',
    relaxed_day_already_skipped: 'Dismissed',
    workout_logged_today: 'Trained',
    early_bird_window_active: 'Early',
    early_bird_banked: 'Banked',
    early_bird_auto_upgraded: 'Confirmed',
    sick_day: 'Sick',
    sick_day_marked: 'Sick',
    wake_alarm_skip: 'Alarm',
    heat_skip: 'Heat',
    mode_makes_no_decision: 'Sync',
  }
  return known[reason] ?? reason.replace(/_/g, ' ')
}

/** One word for the step of the lock chain that settled the decision. */
export function describeStage(stage: string): string {
  const known: Record<string, string> = {
    scheduled_skip: 'Scheduled',
    early_bird_pending_expired: 'Expired',
    early_bird_window_open: 'Early',
    sick_day: 'Sick',
    already_logged: 'Trained',
    wake_alarm_skip: 'Alarm',
    test_hold_active: 'Testing',
    relaxed_day_already_skipped: 'Dismissed',
    relaxed_day: 'Relaxed',
    weekly_minimum_met: 'Weekly',
    evening_lockdown_today: 'Evening',
    would_lock: 'Due',
  }
  return known[stage] ?? stage.replace(/_/g, ' ')
}

/** Budget hours the enforcer will apply, given whether today has a workout. */
export function budgetHours(workoutToday: boolean): number {
  return workoutToday ? 8 : 6
}
