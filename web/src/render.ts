import {
  budgetHours,
  describeReason,
  describeStage,
  formatAge,
  formatStamp,
} from './format'
import type {
  Decision,
  DecisionsPayload,
  HealthPayload,
  StatusPayload,
} from './types'

type Child = Node | string

/** Build an element; strings become text nodes, never markup. */
function el<K extends keyof HTMLElementTagNameMap>(
  tag: K,
  classes: string | null,
  ...children: Child[]
): HTMLElementTagNameMap[K] {
  const node = document.createElement(tag)
  if (classes !== null) node.className = classes
  node.append(...children)
  return node
}

function row(label: string, ...value: Child[]): HTMLDivElement {
  return el('div', 'row', el('span', null, label), el('span', null, ...value))
}

function styledRow(
  label: string,
  classes: string,
  text: string,
): HTMLDivElement {
  return row(label, el('span', classes, text))
}

/** The decision as it stands right now: one word per fact. */
export function renderNow(slot: HTMLElement, status: StatusPayload): void {
  const {
    snapshot,
    gaming,
    compliance_state: state,
    queue_wait: queued,
    locker_running: running,
  } = status
  const { week, lock_explanation: lock } = snapshot
  const nodes: Node[] = [
    el(
      'p',
      `headline state-${state}`,
      lock.fired ? '🔒 Locking' : '🔓 Open',
    ),
    el('p', 'muted', describeStage(lock.stage)),
  ]
  if (lock.fired && queued !== null) {
    const holders = queued.blocked_by.join(', ')
    const minutes = String(Math.round(queued.elapsed_seconds / 60))
    nodes.push(
      el('p', 'state-lock', `⏳ Queued: ${holders} · ${minutes} min`),
    )
  }
  if (lock.fired && queued === null && running === false) {
    nodes.push(el('p', 'state-lock', '⚠ Unenforced'))
  }
  nodes.push(
    row('🏋 Week', `${String(week.counted_count)}/${String(week.minimum)}`),
    row(
      '🎮 Gaming',
      el(
        'span',
        gaming.workout_today ? 'pill is-success' : 'pill is-danger',
        `${String(budgetHours(gaming.workout_today))}h`,
      ),
    ),
  )
  if (lock.sources_degraded) {
    // The reason names each dark source; show that list, not the sentence.
    const named = /Could not read: (.*?) —/.exec(lock.reason)?.[1]
    nodes.push(el('p', 'state-warn', '⚠ Unread'))
    if (named !== undefined) nodes.push(el('p', 'state-warn', named))
  }
  slot.replaceChildren(...nodes)
}

/**
 * Whether the locker could actually fire.
 *
 * Every row here is something that once went wrong silently: a timer systemd
 * deleted to break an ordering cycle, a disarm marker nobody removed, a log
 * that stopped being written. Absences are rendered as values so they cannot
 * be mistaken for good news.
 */
export function renderHealth(slot: HTMLElement, health: HealthPayload): void {
  const nodes: Node[] = []
  if (!health.timers_checked) {
    nodes.push(el('p', 'state-warn', '⚠ Unchecked'))
  }
  nodes.push(
    el(
      'p',
      health.armed ? 'state-ok' : 'state-lock',
      health.armed ? '🛡 Armed' : '⚠ Disarmed',
    ),
  )
  if (health.disarmed) {
    nodes.push(styledRow('⛔ Marker', 'state-lock', health.disarm_marker))
  }
  for (const timer of health.timers) {
    let state = '✓'
    if (!timer.armed) state = timer.enabled ? 'Unscheduled' : 'Disabled'
    nodes.push(
      styledRow(timer.name, timer.armed ? 'state-ok' : 'state-lock', state),
    )
  }
  nodes.push(
    styledRow('📝 Log', 'muted', formatAge(health.log_age_seconds)),
    styledRow(
      '⚖ Decision',
      'muted',
      formatAge(health.last_decision_age_seconds),
    ),
  )
  slot.replaceChildren(...nodes)
}

function decisionRow(decision: Decision): HTMLTableRowElement {
  const when = el('td', null, decision.local_time ?? formatStamp(decision.timestamp))
  if (decision.repeat_count !== undefined && decision.repeat_count > 1) {
    const last =
      decision.local_last_time ??
      formatStamp(decision.last_timestamp ?? decision.timestamp)
    when.append(el('div', 'muted', `×${String(decision.repeat_count)} · ${last}`))
  }
  let outcome = decision.locked ? 'locked' : 'open'
  if (decision.locked === null) outcome = '—'
  const why = el('td', null, describeReason(decision.reason))
  if (decision.also !== undefined && decision.also !== '') {
    why.append(el('div', 'muted', `+ ${describeReason(decision.also)}`))
  }
  const week =
    decision.weekly_count === undefined
      ? ''
      : `${String(decision.weekly_count)}/${String(decision.weekly_required ?? 0)}`
  return el(
    'tr',
    null,
    when,
    el('td', decision.locked === true ? 'state-lock' : 'muted', outcome),
    why,
    el('td', 'muted', week),
  )
}

/**
 * The decision history.
 *
 * This is the view that would have surfaced the 2026-08-29 bug without anyone
 * reading the journal: every half-hourly tick recorded
 * `weekly_minimum_met 5/5` while the real total was three.
 */
export function renderWhy(slot: HTMLElement, decisions: DecisionsPayload): void {
  const header = el('tr', null)
  for (const title of ['When', 'Outcome', 'Reason', 'Week']) {
    const th = el('th', null, title)
    th.scope = 'col'
    header.append(th)
  }
  const shown = `${String(decisions.returned)}/${String(decisions.total)}`
  slot.replaceChildren(
    el('p', 'muted', shown),
    el(
      'table',
      null,
      el('thead', null, header),
      el('tbody', null, ...decisions.decisions.map(decisionRow)),
    ),
  )
}

/**
 * Shown rather than swallowed: a UI that silently keeps rendering stale data
 * is the same failure the locker itself had.
 */
export function renderErrors(
  slot: HTMLElement,
  messages: readonly string[],
): void {
  slot.replaceChildren(
    ...[...new Set(messages)].map((message) => {
      const row = el('div', 'list-row is-danger')
      row.append(el('span', 'error-sign', '⚠'), el('span', null, message))
      return row
    }),
  )
  slot.hidden = messages.length === 0
}
