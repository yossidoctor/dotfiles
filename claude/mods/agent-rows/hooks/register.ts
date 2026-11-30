// agent-rows — sets each agent-panel row's `body` (everything after the bullet) to
//   <name>  <live activity>      <model> · <effort>  <ctx%>  <elapsed>
// with every column padded to its widest cell across the panel's rows, so the
// rows line up. Field meanings: the AgentRow and AgentInfo types in
// .claude-plugin/types/claude-code/index.d.ts, which Claude Code writes on load.
// Model and effort are what the agent's last request sent (`lastRequest`), else
// what it was spawned with; ctx% is `tokenCount / contextWindowSize`, and a row
// with no window shows its token count there instead.

// Colors and thresholds: a cache of claude/statusline-lib.sh (c_muted, c_err,
// ctx_warm_default, ctx_bold_default).
const MUTED = '\x1b[38;2;108;112;134m'
const WARM = '\x1b[38;2;243;139;168m'
const BOLD = '\x1b[1m'
const OFF = '\x1b[0m'
const CTX_WARM = 25
const CTX_BOLD = 40

const EFFORT: Record<string, string> = { low: 'Low', medium: 'Mid', high: 'High', xhigh: 'XHi', max: 'Max' }

function prettyModel(m: unknown): string {
  if (typeof m !== 'string' || m === '') return ''
  if (!m.startsWith('claude-')) return m
  const parts = m.slice(7).split('-').filter((p) => !/^\d{8}$/.test(p))
  const family = parts[0] ?? ''
  const ver = parts.slice(1).join('.')
  return family.charAt(0).toUpperCase() + family.slice(1) + (ver ? ' ' + ver : '')
}

function effortLabel(e: unknown): string {
  if (typeof e === 'number') return String(Math.floor(e))
  return typeof e === 'string' ? EFFORT[e] ?? e : ''
}

function fmtTokens(t: number): string {
  if (t >= 1e6) return (Math.floor(t / 1e5) / 10).toFixed(1) + 'M'
  if (t >= 1e3) return (Math.floor(t / 1e2) / 10).toFixed(1) + 'k'
  return String(t)
}

function fmtElapsed(startMs: number, now: number): string {
  if (!(startMs > 0)) return ''
  const s = Math.max(0, Math.floor((now - startMs) / 1000))
  const pad = (n: number) => String(n).padStart(2, '0')
  return s >= 3600 ? `${Math.floor(s / 3600)}h${pad(Math.floor((s % 3600) / 60))}m` : `${Math.floor(s / 60)}m${pad(s % 60)}s`
}

type Cells = { id: string; name: string; label: string; model: string; effort: string; ctx: string; pct: number; elapsed: string }

function cellsOf(a: any, now: number): Cells {
  const tokens = Math.floor(a.tokenCount ?? 0)
  const win = a.contextWindowSize ?? 0
  const pct = win > 0 ? Math.floor((tokens * 100) / win) : -1
  return {
    id: a.id,
    name: a.name ?? a.type ?? '',
    label: String(a.label ?? '').replace(/\s*\n\s*/g, ' '),
    model: prettyModel(a.lastRequest?.model ?? a.model),
    effort: effortLabel(a.lastRequest?.effort ?? a.effort),
    ctx: pct >= 0 ? `${pct}%` : `↓${fmtTokens(tokens)}`,
    pct,
    elapsed: fmtElapsed(a.startTime, now),
  }
}

export function register(on: any) {
  on('ui.render', { component: 'AgentRow' }, async ($: any, e: any, next: any) => {
    const p = e.props
    const now = Date.now()

    // Widths come from every agent that has a row, so all rows line up.
    const list: any[] = await $.agent.list().catch(() => [])
    const byId = new Map(list.map((a) => [a.id, a]))
    const peers = list.filter((a) => a.hasRow && a.id !== p.id).map((a) => cellsOf(a, now))
    const me = cellsOf(p, now)
    peers.push(me)
    const w = (k: keyof Cells) => Math.max(0, ...peers.map((c) => String(c[k]).length))

    // A nested row's connector takes two columns a level.
    let depth = 0
    for (let a = byId.get(p.parentId); a; a = byId.get(a.parentId)) depth++
    const columns = (p.columns ?? 100) - 2 * depth

    const name = me.name.padEnd(w('name'))
    let mdl = me.model.padEnd(w('model'))
    if (w('effort') > 0) mdl += (me.effort && me.model ? ' · ' : '   ') + me.effort.padEnd(w('effort'))
    const ctx = me.ctx.padStart(w('ctx'))
    const elapsed = me.elapsed.padStart(w('elapsed'))
    const rightLen = mdl.length + 2 + ctx.length + 2 + elapsed.length

    const room = columns - name.length - 2 - rightLen - 2
    let label = me.label
    if (label.length > room) label = room > 1 ? label.slice(0, room - 1) + '…' : ''
    const gap = ' '.repeat(Math.max(2, columns - name.length - 2 - label.length - rightLen))

    const ctxStyle = me.pct >= CTX_BOLD ? WARM + BOLD : me.pct >= CTX_WARM ? WARM : MUTED
    const body =
      `${name}  ${MUTED}${label}${gap}${mdl}  ${OFF}` +
      `${ctxStyle}${ctx}${OFF}${MUTED}  ${elapsed}${OFF}`
    return next({ ...e, props: { ...p, body } })
  })
}
