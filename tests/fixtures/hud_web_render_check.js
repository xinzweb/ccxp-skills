// Fixture for tests/hud_web_render.bats: loads hud/web/page.js against a tiny fake DOM that throws on any HTML sink,
// renders hostile data, and checks every hostile string ended up in a text node, never as an element or an attribute-built tag.
const path = require('path')
const mod = require(path.resolve(process.argv[2]))

class Node {
  constructor(tag) { this.tag = tag; this.children = []; this.attrs = {}; this._text = ''; this.className = ''; this.style = {} }
  appendChild(c) { this.children.push(c); return c }
  append(...cs) { for (const c of cs) this.children.push(typeof c === 'string' ? new TextNode(c) : c) }
  replaceChildren(...cs) { this.children = []; this.append(...cs) }
  setAttribute(k, v) { this.attrs[k] = String(v) }
  set textContent(v) { this.children = []; this._text = String(v) }
  get textContent() { return this._text }
  set innerHTML(_v) { throw new Error('innerHTML used') }
  set outerHTML(_v) { throw new Error('outerHTML used') }
  insertAdjacentHTML() { throw new Error('insertAdjacentHTML used') }
}
class TextNode { constructor(t) { this.tag = '#text'; this._text = String(t); this.children = [] } get textContent() { return this._text } }
const doc = {
  createElement: tag => new Node(tag),
  createTextNode: t => new TextNode(t),
  write() { throw new Error('document.write used') },
}

const evil = ['<img src=x onerror=alert(1)>', '<script>alert(2)</script>', '"><svg onload=alert(3)>', "javascript:alert(4)", '&lt;b&gt;']
const data = {
  repo: evil[0], repo_slug: evil[1], branch: evil[2], dirty: 1, task_id: evil[3], task_title: evil[4],
  queue: { total: 3, ready: 1, blocked: 1, epic: 0, claimed: 1, apclaimed: 0, needs: 0 },
  ledger: { running: [{ job: evil[0], title: evil[1] }], parked: [{ id: evil[2] }], next_job: evil[3], md: evil[4] },
  ci: { state: evil[0], at: evil[1], repo: evil[2] },
  autopilot: { status: evil[0], elapsed_hr: 1, requested_hr: 2, stuck: 0, merged: 1, last_outcome: evil[1], last_task: evil[2], stats: { merged_24h: 1, cycles_24h: 2, avg_merged_24h: 1.5 } },
  ap_config: { max_dop: 3, reserved_slots: 1, source: evil[3] },
  usage_mode: { mode: evil[4], windows: [{ label: evil[0], known: true, used: 10, rate_pct_h: 1 }] },
  plugin: { installed: evil[1], latest: evil[2] },
  nightly: { red: 1, green: 2, strip: evil[3] },
  local: { up: true, model: evil[0], memory: 1073741824, pressure: 2, running: [{ job: 1, title: evil[1], minutes: 1 }], queued: [{ job: 2, title: evil[2], minutes: 2 }], done_today: 1, failed_today: 0, tokens_today: 5, failed_recent: false },
  session_alive: true, generated_at: 1,
}

const root = new Node('main')
mod.render(data, doc, root)

const texts = []
const walk = n => {
  if (n.tag === '#text') texts.push(n.textContent)
  else {
    if (n._text) texts.push(n._text)
    for (const [k, v] of Object.entries(n.attrs)) {
      if (/^on/i.test(k)) throw new Error('event handler attribute ' + k)
      if ((k === 'href' || k === 'src') && /javascript:/i.test(v)) throw new Error('javascript: url')
    }
    if (!['main', 'section', 'h2', 'div', 'span', 'ul', 'li', 'p', 'h3', 'code', 'b', 'table', 'tr', 'td', 'th', 'small'].includes(n.tag)) throw new Error('unexpected element ' + n.tag)
    n.children.forEach(walk)
  }
}
walk(root)
const all = texts.join('\n')
for (const e of evil) if (!all.includes(e)) throw new Error('hostile text not shown literally: ' + e)

for (const part of ['Ollama up', '1.0 GB in memory', 'memory pressure', 'running: r1 ', 'queued: r2 ', 'today 1 done, 0 failed, 5 tokens handled locally']) if (!all.includes(part)) throw new Error('local model section lacks: ' + part)

// renderAll: one column per session; hostile labels and data stay text
const all2root = new Node('main')
mod.renderAll({ registry: 'ok', sessions: [
  { id: 'a', label: evil[0], first: true, stale: false, data: { repo: evil[1], branch: evil[2] } },
  { id: 'b', label: evil[3], first: false, stale: true, data: { repo: evil[4] } },
] }, doc, all2root)
texts.length = 0
walk(all2root)
const all2 = texts.join('\n')
for (const e of evil) if (!all2.includes(e)) throw new Error('hostile text not shown literally in renderAll: ' + e)
const cols = all2root.children[0]
if (cols.className !== 'cols' || cols.children.length !== 2) throw new Error('expected two columns')
const empty = new Node('main')
mod.renderAll({ registry: 'unknown', sessions: [] }, doc, empty)
if (!/No live session/.test(empty.children[0].textContent)) throw new Error('empty state not shown')
console.log('ok', texts.length, 'text nodes')
