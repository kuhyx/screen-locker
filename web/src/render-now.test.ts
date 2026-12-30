import { within } from '@testing-library/dom'
import { describe, expect, it } from 'vitest'
import { renderNow } from './render'
import { makeSlot } from './test/dom'
import { makeStatus } from './test/factories'
import type { StatusPayload } from './types'

function show(status: StatusPayload) {
  const slot = makeSlot()
  renderNow(slot, status)
  return within(slot)
}

function withLock(over: Partial<StatusPayload['snapshot']['lock_explanation']>) {
  const base = makeStatus()
  return {
    ...base,
    snapshot: {
      ...base.snapshot,
      lock_explanation: { ...base.snapshot.lock_explanation, ...over },
    },
  }
}

describe('renderNow', () => {
  it('shows the cut budget when no workout was logged', () => {
    const view = show(makeStatus())
    expect(view.getByText('🔓 Open')).toBeInTheDocument()
    expect(view.getByText('Scheduled')).toBeInTheDocument()
    expect(view.getByText('6h')).toHaveClass('is-danger')
  })

  it('shows the earned budget once a workout is logged', () => {
    const view = show(
      makeStatus({
        gaming: {
          workout_today: true,
          credits_today: 1,
          reason: '1 counted workout(s) logged today',
        },
      }),
    )
    expect(view.getByText('8h')).toHaveClass('is-success')
  })

  it('says the lock would fire when it would', () => {
    const view = show({
      ...withLock({
        fired: true,
        stage: 'would_lock',
        reason: 'No skip condition applies.',
      }),
      compliance_state: 'lock',
    })
    expect(view.getByText('🔒 Locking')).toHaveClass('state-lock')
    expect(view.getByText('Due')).toBeInTheDocument()
  })

  it('shows the week against its minimum', () => {
    expect(show(makeStatus()).getByText('3/5')).toBeInTheDocument()
  })

  it('flags degraded sources and names them', () => {
    const view = show(
      withLock({
        sources_degraded: true,
        reason: 'Due. Could not read: firebase (timeout) — a workout there.',
      }),
    )
    expect(view.getByText('⚠ Unread')).toBeInTheDocument()
    expect(view.getByText('firebase (timeout)')).toBeInTheDocument()
  })

  it('still flags degraded sources when the reason names none', () => {
    const view = show(withLock({ sources_degraded: true }))
    expect(view.getByText('⚠ Unread')).toBeInTheDocument()
  })

  it('renders markup-looking text as text, never as HTML', () => {
    const view = show(withLock({ stage: '<img src=x onerror=alert(1)>' }))
    expect(view.getByText('<img src=x onerror=alert(1)>')).toBeInTheDocument()
    expect(document.querySelector('img')).toBeNull()
  })

  /**
   * "Locking" is a statement about the decision, not about whether
   * anything is enforcing it. On 2026-08-30 the page said exactly that while
   * the machine had just rebooted and no locker process existed.
   */
  const firing = (over: Partial<StatusPayload> = {}): StatusPayload => ({
    ...withLock({ fired: true }),
    ...over,
  })

  it('says when a decided lock is queued behind another holder', () => {
    const view = show(
      firing({
        queue_wait: {
          blocked_by: ['wake_alarm'],
          elapsed_seconds: 10716,
          updated: '2026-08-30T09:01:05+00:00',
        },
        locker_running: true,
      }),
    )
    expect(view.getByText('⏳ Queued: wake_alarm · 179 min')).toBeInTheDocument()
  })

  it('says when nothing is enforcing a lock it says would fire', () => {
    const view = show(firing({ locker_running: false }))
    expect(
      view.getByText(/Unenforced/),
    ).toBeInTheDocument()
  })

  it('stays quiet when a run is up and unblocked', () => {
    const view = show(firing({ locker_running: true }))
    expect(view.queryByText(/Unenforced/)).toBeNull()
    expect(view.queryByText(/Queued/)).toBeNull()
  })

  it('says nothing about enforcement when no lock is due', () => {
    const view = show(makeStatus({ locker_running: false }))
    expect(view.queryByText(/Unenforced/)).toBeNull()
  })

  it('replaces the previous render instead of appending', () => {
    const slot = makeSlot()
    renderNow(slot, makeStatus())
    renderNow(slot, makeStatus())
    expect(within(slot).getAllByText('🔓 Open')).toHaveLength(1)
  })
})
