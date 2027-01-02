// ccxp-hud web page (T20261219-717122). Every value from the server goes into the page through createElement and
// textContent, never as markup, so hostile text in a task title or a ledger row is shown literally.
// `render(data, doc, root)` draws one session; `renderAll(payload, doc, root)` draws one column per live session of the profile
// (T20261219-320805). Both are pure over a document-like object (tested with a fake DOM in tests/hud_web_render.bats).
(function (global) {
  'use strict'

  function el(doc, tag, cls, text) {
    var e = doc.createElement(tag)
    if (cls) e.className = cls
    if (text !== undefined && text !== null) e.textContent = String(text)
    return e
  }

  // the HUD's one pair of marks (OK_MARK, FAIL_MARK of hud/model.ts): a tick drawn green, a cross drawn red
  var OK = { mark: '✓', cls: 'ok' }
  var FAIL = { mark: '✗', cls: 'fail' }

  // text: a string, or a list of strings and marks
  function row(doc, parent, text, cls) {
    var li = el(doc, 'li', cls || '', Array.isArray(text) ? null : text)
    if (Array.isArray(text)) text.forEach(function (p) { li.appendChild(typeof p === 'string' ? el(doc, 'span', '', p) : el(doc, 'span', p.cls, p.mark)) })
    parent.appendChild(li)
    return li
  }

  function section(doc, root, title) {
    var s = el(doc, 'section', '')
    s.appendChild(el(doc, 'h2', '', title))
    root.appendChild(s)
    var ul = el(doc, 'ul', '')
    s.appendChild(ul)
    return ul
  }

  function has(o) { return o && typeof o === 'object' }
  function num(v) { return typeof v === 'number' && isFinite(v) ? v : 0 }

  function render(data, doc, root) {
    if (root.replaceChildren) root.replaceChildren()
    else root.textContent = ''
    var d = has(data) ? data : {}

    var clone = section(doc, root, 'Clone')
    var where = [d.repo_slug || d.repo || '(no repo)']
    if (d.branch) where.push('@ ' + d.branch)
    if (typeof d.dirty === 'number' && d.dirty > 0) where.push('* ' + d.dirty + ' changed')
    if (has(d.behind)) where.push('behind ' + num(d.behind.behind) + ' ahead ' + num(d.behind.ahead))
    row(doc, clone, where.join(' '))
    if (d.task_id) row(doc, clone, d.task_id + (d.task_title ? ' ' + d.task_title : ''))
    if (d.gh_account) row(doc, clone, 'gh account ' + d.gh_account, 'dim')
    if (d.active_repo) row(doc, clone, 'switched to ' + d.active_repo, 'dim')

    if (has(d.ci) || has(d.nightly)) {
      var ci = section(doc, root, 'CI')
      if (has(d.ci)) {
        var failing = /fail|red/i.test(String(d.ci.state))
        var sign = failing ? [FAIL, ' '] : d.ci.state === 'passing' ? [OK, ' '] : []
        row(doc, ci, [(d.ci.repo ? d.ci.repo + ' ' : '')].concat(sign, d.ci.state + (d.ci.at ? ' (' + d.ci.at + ')' : '') + (d.ci.eta ? ' eta ' + d.ci.eta : '')), failing ? 'bad' : '')
      }
      if (has(d.nightly)) row(doc, ci, ['nightly ' + (d.nightly.strip || '') + ' ', OK, ' ' + num(d.nightly.green)].concat(num(d.nightly.red) > 0 ? [' ', FAIL, ' ' + num(d.nightly.red)] : []))
    }

    if (has(d.queue)) {
      var q = section(doc, root, 'Queue')
      row(doc, q, d.queue.total + ' tasks: ' + num(d.queue.ready) + ' ready, ' + num(d.queue.blocked) + ' blocked, ' + num(d.queue.claimed) + ' claimed, ' + num(d.queue.needs) + ' need a human' + (d.queue.branch ? ' (@' + d.queue.branch + ')' : ''))
    }

    if (has(d.autopilot) || has(d.ap_config)) {
      var ap = section(doc, root, 'Autopilot')
      if (has(d.autopilot)) {
        var a = d.autopilot
        var line = 'AP ' + a.status
        if (a.requested_hr) line += ' ' + num(a.elapsed_hr) + '/' + num(a.requested_hr) + 'h'
        row(doc, ap, [line + ' ', OK, ' ' + num(a.merged) + ' merged'])
        if (has(a.stats)) row(doc, ap, ['last 24h: ', OK, ' ' + num(a.stats.merged_24h) + ' merged, ' + num(a.stats.cycles_24h) + ' loops, average ' + num(a.stats.avg_merged_24h) + '/day' + (a.stats.trend ? ' ' + a.stats.trend : '')])
        if (num(a.stuck) > 0) row(doc, ap, 'stalled: ' + num(a.stuck) + ' loops stuck' + (a.stuck_reason ? ' (' + a.stuck_reason + ')' : ''), 'bad')
        if (a.busy) row(doc, ap, 'working ' + num(a.busy_slots) + (a.current_task ? ' on ' + a.current_task : ''))
        if (a.last_task) row(doc, ap, 'last task ' + a.last_task + (a.last_outcome ? ': ' + a.last_outcome : ''), 'dim')
      }
      if (has(d.ap_config)) row(doc, ap, 'max_dop ' + num(d.ap_config.max_dop) + ' (reserved ' + num(d.ap_config.reserved_slots) + ', ' + (d.ap_config.source || 'default') + ')')
    }

    if (has(d.usage_mode) && Array.isArray(d.usage_mode.windows)) {
      var u = section(doc, root, 'Usage ' + d.usage_mode.mode)
      d.usage_mode.windows.forEach(function (w) {
        if (!has(w)) return
        row(doc, u, w.label + ' ' + (w.known ? num(w.used) + '% used' : w.unlimited === true ? 'unlimited' : '-- (no reading)') + (typeof w.rate_pct_h === 'number' ? ', ' + w.rate_pct_h + '%/h' : '') + (typeof w.runout_h === 'number' ? ', runs out in ' + w.runout_h + 'h' : ''))
      })
    }

    if (has(d.ledger)) {
      var l = section(doc, root, 'Ledger')
      var run = Array.isArray(d.ledger.running) ? d.ledger.running : []
      row(doc, l, run.length ? 'WORKING ' + run.length : 'READY', run.length ? 'warn' : '')
      run.forEach(function (j) { if (has(j)) row(doc, l, 'job ' + j.job + ': ' + j.title) })
      if (typeof d.ledger.queued === 'number' && d.ledger.queued > 0) row(doc, l, 'QUEUED \u23F3 ' + d.ledger.queued, 'warn')
      if (d.ledger.next_job) row(doc, l, 'Next: ' + d.ledger.next_job)
      var parked = Array.isArray(d.ledger.parked) ? d.ledger.parked : []
      if (parked.length) row(doc, l, 'Parked: ' + parked.map(function (p) { return has(p) ? p.id : '' }).join(', '), 'dim')
      if (d.ledger.md) row(doc, l, 'file: ' + d.ledger.md, 'dim')
    }

    if (has(d.local)) {
      var o = d.local
      var lo = section(doc, root, 'Local model')
      var head = o.up === true ? 'Ollama up' : o.up === false ? 'Ollama down' : 'Ollama not asked yet'
      if (o.model) head += ', ' + o.model + (typeof o.memory === 'number' ? ' (' + (o.memory / 1073741824).toFixed(1) + ' GB in memory)' : '')
      row(doc, lo, head, o.up === true ? '' : 'dim')
      if (num(o.pressure) > 1) row(doc, lo, 'memory pressure', 'bad')
      var jobs = function (list, word) {
        (Array.isArray(list) ? list : []).forEach(function (j) { if (has(j)) row(doc, lo, word + ': ' + (j.job ? 'r' + j.job + ' ' : '') + j.title + ' (' + num(j.minutes) + 'm)') })
      }
      jobs(o.running, 'running')
      jobs(o.queued, 'queued')
      var lost = num(o.failed_today) > 0 ? [' ', FAIL, ' ' + num(o.failed_today) + ' failed'] : []
      row(doc, lo, ['today ', OK, ' ' + num(o.done_today) + ' done'].concat(lost, ', ' + num(o.tokens_today) + ' tokens handled locally'), o.failed_recent ? 'bad' : 'dim')
    }

    if (has(d.plugin)) {
      var p = section(doc, root, 'Release')
      row(doc, p, 'ccxp ' + (d.plugin.installed || '?') + (d.plugin.latest ? ' (latest ' + d.plugin.latest + ')' : ''))
    }
  }

  function renderAll(payload, doc, root) {
    if (root.replaceChildren) root.replaceChildren()
    else root.textContent = ''
    var sessions = has(payload) && Array.isArray(payload.sessions) ? payload.sessions : []
    if (!sessions.length) {
      root.appendChild(el(doc, 'p', 'dim', 'No live session of this profile' + (has(payload) && payload.registry === 'unknown' ? ' (session registry unreadable)' : '') + '.'))
      return
    }
    var cols = el(doc, 'div', 'cols')
    root.appendChild(cols)
    sessions.forEach(function (s) {
      if (!has(s)) return
      var col = el(doc, 'div', 'col')
      cols.appendChild(col)
      col.appendChild(el(doc, 'h3', s.stale ? 'warn' : '', (s.label || s.id || 'session') + (s.first ? ' (first)' : '') + (s.stale ? ' (stale)' : '')))
      var body = el(doc, 'div', 'body')
      col.appendChild(body)
      render(s.data, doc, body)
    })
  }

  function status(doc, text, cls) {
    var s = doc.getElementById('status')
    if (!s) return
    s.className = cls || 'dim'
    s.textContent = text
  }

  function start(win) {
    var doc = win.document
    var root = doc.getElementById('hud')
    function tick() {
      win.fetch('/api/hud', { cache: 'no-store' })
        .then(function (r) { if (!r.ok) throw new Error('HTTP ' + r.status); return r.json() })
        .then(function (data) {
          renderAll(data, doc, root)
          var t = new Date().toLocaleTimeString()
          var n = Array.isArray(data.sessions) ? data.sessions.length : 0
          status(doc, 'updated ' + t + ' | ' + n + ' live session' + (n === 1 ? '' : 's') + (data.stale ? ' (helper stale)' : ''), data.stale ? 'warn' : 'dim')
        })
        .catch(function (e) { status(doc, 'server not reachable: ' + e.message + ' (closed with the last session or /hud web off?)', 'bad') })
    }
    tick()
    win.setInterval(tick, 2000)
  }

  if (typeof module !== 'undefined' && module.exports) module.exports = { render: render, renderAll: renderAll }
  else global.ccxpHud = { render: render, renderAll: renderAll, start: start }
  if (typeof document !== 'undefined' && global.document === document) start(global)
})(typeof window !== 'undefined' ? window : this)
