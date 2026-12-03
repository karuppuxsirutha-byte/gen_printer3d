'use strict';
const DUI = document.body.dataset.mode === 'dui';      // true: this page is the touchscreen on the prop
const RES = new URLSearchParams(location.search).get('res') || (typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'gen_printer3d');
const $ = s => document.querySelector(s);

// ---------------------------------------------------------------- shell (same on the prop and in the window)
const ICON = {
  cube: 'M12 2.5 20.5 7v10L12 21.5 3.5 17V7zM3.5 7 12 11.5 20.5 7M12 11.5v10',
  clock: 'M12 4a8 8 0 1 0 0 16 8 8 0 0 0 0-16zM12 8v4.5l3 2',
  bolt: 'M13 2.5 5.5 13.5H11l-1 8 8.5-11.5H13z',
  spool: 'M12 4a8 8 0 1 0 0 16 8 8 0 0 0 0-16zM12 9a3 3 0 1 0 0 6 3 3 0 0 0 0-6zM12 4v5M12 15v5M4 12h5M15 12h5',
  gauge: 'M4 16a8 8 0 1 1 16 0M12 16l4-6',
  lock: 'M6.5 11h11v8.5h-11zM9 11V8a3 3 0 0 1 6 0v3',
  tag: 'M4 12V4h8l8 8-8 8zM8 8h.01',
  list: 'M8 6h12M8 12h12M8 18h12M4 6h.01M4 12h.01M4 18h.01',
  x: 'M6 6l12 12M18 6 6 18',
};
function svg(name, cls) {
  const ns = 'http://www.w3.org/2000/svg', s = document.createElementNS(ns, 'svg'), p = document.createElementNS(ns, 'path');
  s.setAttribute('viewBox', '0 0 24 24');
  s.setAttribute('class', cls || 'ico');
  p.setAttribute('d', ICON[name]);
  s.append(p);
  return s;
}
function el(tag, props, ...kids) {              // text only ever goes in as text, never as HTML
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(props || {})) {
    if (k === 'class') e.className = v;
    else if (k.startsWith('on')) e.addEventListener(k.slice(2), v);
    else if (k === 'style') e.style.cssText = v;
    else if (v !== undefined && v !== false && v !== null) e[k] = v;
  }
  for (const c of kids.flat(Infinity)) if (c !== null && c !== undefined && c !== false) e.append(c);
  return e;
}
const TABS = [['home', 'Dashboard'], ['print', 'Print'], ['prepare', 'Prepare'], ['settings', 'Settings']];
$('#device').replaceChildren(el('div', { id: 'screen' },
  el('div', { class: 'title' }, svg('cube'), el('span', {}, '3D Printer'), el('span', { class: 'grow' }), el('button', { id: 'close', ariaLabel: 'Close' }, svg('x'))),
  el('header', {},
    el('nav', {}, TABS.map(([id, label]) => { const b = el('button', {}, label); b.dataset.tab = id; return b; })),
    el('div', { class: 'who' }, el('b', { id: 'name' }, '3D Printer'),
      el('span', { class: 'chips' }, el('span', { class: 'chip gold', id: 'lockIcon', hidden: true }, 'Locked'), el('span', { class: 'chip', id: 'topBat' }, svg('bolt'), el('span', { id: 'topPct' }))))),
  el('main', { id: 'view' }),
  el('div', { id: 'toast', role: 'status' }),
  el('div', { id: 'modal', hidden: true }),
  el('div', { id: 'keys', hidden: true })));
const view = $('#view');
let S = null, D = null, C = {}, tab = 'home', cat = null, qty = 1, sig = '', busy = false;

// ---------------------------------------------------------------- helpers
const time = s => {
  s = Math.max(0, Math.round(s));
  const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), p = n => String(n).padStart(2, '0');
  return h ? `${h}:${p(m)}:${p(s % 60)}` : `${p(m)}:${p(s % 60)}`;
};
const ago = m => m < 1 ? 'Just now' : m < 60 ? `${m} min ago` : m < 1440 ? `${Math.floor(m / 60)} h ago` : `${Math.floor(m / 1440)} d ago`;
const post = (name, body) => fetch(`https://${RES}/${name}`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body || {}) }).then(r => r.json()).catch(() => ({ ok: false }));
let toastT;
function toast(msg, err) {
  const t = $('#toast');
  t.textContent = msg;
  t.className = 'show' + (err ? ' err' : '');
  clearTimeout(toastT);
  toastT = setTimeout(() => { t.className = ''; }, 2600);
}
async function act(action, arg) {
  if (busy) return { ok: false };
  busy = true;
  beep();
  const r = await post('act', { action, arg });
  busy = false;
  if (r.msg) toast(r.msg, !r.ok);
  return r;
}
let modalPaint = null;                          // repaints an open dialog when the numbers change
function closeModal() { $('#modal').hidden = true; $('#modal').replaceChildren(); modalPaint = null; }
function modal(title, body, foot) {
  $('#modal').replaceChildren(el('div', { class: 'dialog' },
    el('div', { class: 'dtitle' }, el('b', {}, title), el('button', { class: 'plain', ariaLabel: 'Close', onclick: closeModal }, svg('x'))),
    el('div', { class: 'dbody' }, body), el('div', { class: 'dfoot' }, el('button', { onclick: closeModal }, 'Cancel'), foot)));
  $('#modal').hidden = false;
}
function confirmBox(title, text, yes, fn) {
  modal(title, el('p', {}, text), el('button', { class: 'danger', onclick: () => { closeModal(); fn(); } }, yes));
}

// on-screen keyboard (a screen on a prop gets no key presses)
function keyboard(value, done) {
  const box = $('#keys'), max = 24;
  let v = value, up = true;
  const rows = ['1234567890', 'qwertyuiop', 'asdfghjkl', 'zxcvbnm-'];
  const paint = () => {
    const put = k => { if ([...v].length < max) v += up ? k.toUpperCase() : k; up = false; beep(); paint(); };
    box.replaceChildren(el('div', { class: 'kb' },
      el('output', {}, v || ' '),
      rows.map(r => el('div', { class: 'kr' }, [...r].map(k => el('button', { onclick: () => put(k) }, up ? k.toUpperCase() : k)))),
      el('div', { class: 'kr' },
        el('button', { class: up ? 'go' : '', onclick: () => { up = !up; paint(); } }, 'Shift'),
        el('button', { class: 'wide', onclick: () => put(' ') }, 'Space'),
        el('button', { onclick: () => { v = [...v].slice(0, -1).join(''); beep(); paint(); } }, 'Delete'),
        el('button', { onclick: () => { box.hidden = true; } }, 'Cancel'),
        el('button', { class: 'go', disabled: !v.trim(), onclick: () => { box.hidden = true; done(v); } }, 'Save'))));
  };
  paint();
  box.hidden = false;
}
function pic(item) {
  const i = el('img', { class: 'pic', alt: '', src: (C.images || '').replace('%s', encodeURIComponent(item)) });
  i.addEventListener('error', () => i.replaceWith(svg('cube', 'pic line')), { once: true });
  return i;
}

// ---------------------------------------------------------------- state -> text
const mats = () => (D && D.materials) || [];
const matOf = k => mats().find(m => m.key === k) || { key: k, label: k || 'Material', item: k, grams: 100, have: 0 };
const gramsOf = k => Math.round(((S && S.filament) || {})[k] || 0);
const gramsAll = () => Object.values((S && S.filament) || {}).reduce((a, g) => a + Math.round(g), 0);
const hasBat = () => S.battery !== null && S.battery !== undefined;
const pct = () => hasBat() ? Math.round(S.battery) : 0;
const low = () => hasBat() && pct() <= 20;
function statusText() {                         // [white part, coloured part, class]
  if (S.status === 'printing') return ['Now ', 'Printing', ''];
  if (S.status === 'paused') return ['Print ', S.reason === 'battery' ? 'Paused: Battery Empty' : S.reason === 'filament' ? 'Paused: No Material' : 'Paused', 'gold'];
  if (S.status === 'done') return ['Print ', 'Finished', 'green'];
  if (S.powered) return ['Ready to ', 'Print', ''];
  if (!hasBat()) return ['No ', 'Battery', 'gold'];
  if (S.battery <= 0 && !S.charging) return ['Battery ', 'Empty', 'gold'];
  return ['Ready to ', 'Print', ''];
}
function batteryText() {
  if (S.powered) return hasBat() ? (S.charging || C.mainsCharges ? 'Mains power, the battery is charging' : 'Mains power, battery kept as a spare') : 'Mains power, no battery needed';
  if (!hasBat()) return 'Not inserted';
  if (S.charging) return S.battery >= 100 ? 'Fully charged' : `Charging, full in ${S.chargeMinutes} min`;
  return `About ${S.minutes} min of printing left`;
}
const modeOf = id => C.modes.find(m => m.id === id) || { drain: 1 };
const need = r => r.grams * qty;

// ---------------------------------------------------------------- pieces
const stripes = (p, cls) => el('div', { class: 'stripes ' + (cls || '') }, el('i', { style: `width:${Math.max(0, Math.min(100, p))}%` }));
function segments(p, cls, n = 10) {
  return el('div', { class: 'segs ' + (cls || '') }, Array.from({ length: n }, (_, i) => el('i', { class: p > i * 100 / n + (i ? 0 : .4) ? 'on' : '' })));
}
function head(icon, a, b, sub, ...right) {
  return el('div', { class: 'head' }, el('span', { class: 'hex' }, svg(icon)),
    el('div', {}, el('h2', {}, a, el('em', {}, b)), sub ? el('small', {}, sub) : null), el('span', { class: 'grow' }), right);
}
const tile = (icon, a, b, sub, val, cls) => el('section', { class: 'card tile ' + (cls || '') }, head(icon, a, b, sub), el('div', { class: 'val num' }, val));
const stat = (l, v, cls) => el('div', { class: 'stat' }, el('small', {}, l), el('b', { class: 'num ' + (cls || '') }, v));

// ---------------------------------------------------------------- views
const V = {
  home() {
    const [wa, wb, cls] = statusText(), j = S.job;
    const hist = S.history || [];
    const recent = el('section', { class: 'card recent' }, head('list', 'Recent ', 'Prints', 'Latest jobs of this printer'),
      el('div', { class: 'rows' }, hist.length ? hist.map(h => el('div', { class: 'rowcard' },
        el('b', {}, h.label, h.stopped ? el('span', { class: 'tag' }, 'Stopped') : null), el('span', { class: 'between' }, el('span', {}, `${h.count}x`), el('small', {}, ago(h.ago))))) : el('p', { class: 'muted' }, 'Nothing printed yet.')));

    const buttons = j ? [
      S.status === 'printing' ? el('button', { onclick: () => act('pause') }, 'Pause') : el('button', { class: 'go', onclick: () => act('resume') }, 'Resume'),
      el('button', { class: 'danger', onclick: () => confirmBox('Stop Print', 'Stop this print? Finished pieces are kept, the rest is lost.', 'Stop print', () => act('stop')) }, 'Stop')]
      : S.status === 'done' ? [el('button', { class: 'gold', onclick: () => act('collect') }, S.block ? 'Take Block' : 'Take Print')]
        : [el('button', { class: 'go', onclick: () => go('print') }, '+ New Print')];
    const main = el('section', { class: 'card main ' + cls }, head('cube', wa, wb, j ? `${j.qty}x ${j.label}` : S.output ? S.block ? `${S.output.count}x ${S.output.label} inside the sand block` : `${S.output.count}x ${S.output.label} is on the bed` : 'Choose a design to start', buttons));
    if (j) main.append(stripes(j.percent, cls), el('div', { class: 'statrow' },
      stat('Progress', el('span', { id: 'pc' }, `${Math.floor(j.percent)}%`)), stat('Time left', el('span', { id: 'lf' }, time(j.left))), stat('Pieces', `${j.qty}`), stat('Material', matOf(j.material).label)));
    else main.append(el('div', { class: 'statrow' }, stat('Nozzle', S.status === 'done' ? 'Cooling' : '25 °C'), stat('Bed', '24 °C'), stat('Materials', `${Object.values(S.filament || {}).filter(g => g >= 1).length} loaded`), stat('Mode', S.modeLabel)));

    const bat = el('section', { class: 'card' + (low() ? ' gold' : '') }, el('div', { class: 'between' },
      el('div', {}, el('h3', {}, 'Battery ', el('em', {}, 'Status')), el('small', { id: 'bt' }, batteryText())), el('b', { class: 'huge num', id: 'bp' }, hasBat() ? `${pct()}%` : '--')),
      segments(pct(), low() ? 'gold' : ''));
    return [el('div', { class: 'dash' }, recent, el('div', { class: 'col' }, main, bat,
      el('div', { class: 'three' }, tile('spool', 'Print ', 'Material', 'All loaded', `${gramsAll()} g`, gramsAll() < 100 ? 'gold' : ''), tile('gauge', 'Power ', 'Mode', 'Speed and use', S.modeLabel),
        tile('lock', 'User ', 'Access', 'Who may print', S.locked ? 'Owner only' : 'Everyone'))))];
  },

  print() {
    const cats = [...new Set(D.recipes.map(r => r.category))];
    if (cat && !cats.includes(cat)) cat = null;
    const shown = D.recipes.filter(r => !cat || r.category === cat);
    const cards = shown.map(r => {
      const lack = r.needs.some(n => n.have < n.count), noFil = r.grams > gramsOf(r.material), off = S.status !== 'idle' || (!S.powered && (!hasBat() || (S.battery <= 0 && !S.charging)));
      const why = S.status === 'done' ? 'Take the finished print' : S.status !== 'idle' ? 'Printer is busy' : !S.powered && !hasBat() ? 'Insert a battery' : off ? 'Battery empty' : noFil ? `Not enough ${r.materialLabel.toLowerCase()}` : lack ? 'Missing items' : '';
      return el('section', { class: 'card job' + (why ? ' dim' : r.needs.length ? ' gold' : '') },
        el('div', { class: 'between top' }, el('div', { class: 'name' }, el('h3', {}, r.label), el('small', {}, r.category)), el('div', { class: 'clock' }, el('b', { class: 'num' }, time(r.time / S.speed)), el('small', {}, 'per print'))),
        el('div', { class: 'mid' }, pic(r.item), el('div', { class: 'statrow' }, stat(r.materialLabel, `${r.grams} g`, noFil ? 'bad' : ''), stat('Gives', `${r.count}x`),
          r.needs.length ? stat(r.needs[0].label || r.needs[0].item, `${r.needs[0].have} / ${r.needs[0].count}`, lack ? 'bad' : '') : stat('Extra', 'None'))),
        el('button', { class: why ? '' : r.needs.length ? 'gold' : 'go', disabled: !!why, onclick: () => startDialog(r) }, why || 'Print'));
    });
    return [head('cube', 'Print ', 'Designs', 'Pick a design and choose how many.',
      el('span', { class: 'pills' }, [null, ...cats].map(c => el('button', { class: cat === c ? 'on' : '', onclick: () => { cat = c; beep(); draw(true); } }, c || 'All')))),
    el('div', { class: 'grid' }, cards.length ? cards : el('p', { class: 'muted' }, 'No designs available.'))];
  },

  prepare() {
    const rows = mats().map(m => {
      const g = gramsOf(m.key), fits = g + m.grams <= S.capacity, lowM = g < 100;
      return el('div', { class: 'mat' + (lowM ? ' gold' : '') }, pic(m.item),
        el('div', { class: 'mbody' }, el('div', { class: 'between' }, el('b', {}, m.label), el('span', { class: 'num' }, `${g} / ${S.capacity} g`)),
          stripes(g / S.capacity * 100, lowM ? 'gold' : ''), el('small', {}, `${m.have}x ${m.itemLabel || m.item} with you · ${m.grams} g each`)),
        el('button', { class: 'go fit', disabled: !fits || m.have < 1, onclick: () => act('filament', m.key) }, !fits ? 'Full' : m.have < 1 ? 'None' : 'Load'));
    });
    return [head('spool', 'Prepare ', 'Printer', 'Materials and battery.'), el('div', { class: 'half' },
      el('section', { class: 'card mats' }, head('spool', 'Print ', 'Materials', `Items from your inventory, up to ${S.capacity} g each`), ...rows),
      el('section', { class: 'card' + (low() ? ' gold' : '') }, head('bolt', 'Battery ', 'Pack', batteryText()), el('b', { class: 'huge num' }, hasBat() ? `${pct()}%` : '--'), segments(pct(), low() ? 'gold' : ''),
        el('div', { class: 'statrow' }, stat('Batteries with you', `${D.batteries}`), stat('State', S.powered ? (hasBat() ? 'Mains + battery' : 'Mains power') : !hasBat() ? 'Removed' : S.charging ? 'Charging' : 'On battery')),
        el('div', { class: 'btns' },
          hasBat() ? el('button', { class: 'go', disabled: (S.status === 'printing' && !S.powered) || D.batteries < 1, onclick: () => act('batterySwap') }, 'Swap Battery')
            : el('button', { class: 'go', disabled: D.batteries < 1, onclick: () => act('batteryIn') }, D.batteries < 1 ? 'No battery with you' : 'Insert Battery'),
          hasBat() ? el('button', { disabled: S.status !== 'idle' && !S.powered, onclick: () => act('batteryOut') }, 'Remove') : null,
          hasBat() && C.charger && !S.powered ? el('button', { onclick: () => act('charger', !S.charging) }, S.charging ? 'Unplug' : 'Charge') : null)))];
  },

  settings() {
    const out = [head('gauge', 'Printer ', 'Settings', 'Power, name and access.'),
      el('section', { class: 'card' }, head('gauge', 'Power ', 'Mode', 'Faster printing drains the battery more.'),
        el('div', { class: 'three modes' }, C.modes.map(m => el('button', { class: m.id === S.mode ? 'gold on' : '', onclick: () => act('mode', m.id) }, el('b', {}, m.label),
          el('small', {}, `Speed ${Math.round(m.speed * 100)}%  ·  Battery ${Math.round(m.drain * 100)}%`)))))];
    if (D.manage) {
      const inp = el('input', { maxLength: 24, value: S.name, ariaLabel: 'Printer name', readOnly: DUI, onclick: () => DUI && keyboard(S.name, v => act('rename', v)) });
      out.push(el('div', { class: 'half' },
        el('section', { class: 'card' }, head('tag', 'Printer ', 'Name', 'Up to 24 characters'), el('div', { class: 'btns' }, inp, el('button', { class: 'go fit', onclick: () => DUI ? keyboard(S.name, v => act('rename', v)) : act('rename', inp.value) }, DUI ? 'Edit' : 'Save'))),
        el('section', { class: 'card' }, head('lock', 'User ', 'Access', S.locked ? 'Only you can use this printer.' : 'Everyone can use this printer.'),
          el('div', { class: 'btns' }, el('button', { class: S.locked ? 'gold' : '', onclick: () => act('lock', !S.locked) }, S.locked ? 'Unlock' : 'Lock'),
            C.pickup ? el('button', { class: 'danger', disabled: S.status !== 'idle', onclick: () => confirmBox('Pick Up Printer', 'Pick up the printer? Battery and materials stay inside.', 'Pick up', () => act('pickup')) }, 'Pick Up') : null))));
    } else out.push(el('p', { class: 'muted' }, 'Name and access can only be changed by the owner.'));
    return out;
  },
};

function startDialog(r) {
  beep();
  qty = 1;
  modalPaint = () => {
    const fresh = D.recipes.find(x => x.id === r.id);
    if (!fresh) return closeModal();
    r = fresh;
    const g = need(r), t = r.time * qty / S.speed, drain = S.charging || S.powered ? 0 : t / 60 * C.drain * modeOf(S.mode).drain;
    const why = S.status !== 'idle' ? 'Printer is busy' : g > gramsOf(r.material) ? `Not enough ${r.materialLabel.toLowerCase()}` : r.needs.some(n => n.have < n.count * qty) ? 'Missing items' : '';
    const steps = [...new Set([1, 2, 3, 5, C.maxQty])].filter(n => n <= C.maxQty);
    modal('Start Print', [
      el('div', { class: 'pick' }, pic(r.item), el('div', {}, el('h3', {}, r.label), el('small', {}, r.category))),
      el('small', { class: 'lab' }, 'Quantity'),
      el('div', { class: 'pills' }, steps.map(n => el('button', { class: qty === n ? 'on goldpill' : '', onclick: () => { qty = n; beep(); modalPaint(); } }, `${n}x`)),
        el('button', { disabled: qty <= 1, onclick: () => { qty--; beep(); modalPaint(); } }, '−'), el('button', { disabled: qty >= C.maxQty, onclick: () => { qty++; beep(); modalPaint(); } }, '+')),
      el('div', { class: 'note' }, el('div', {}, el('b', {}, `${r.label} x${qty * r.count}`), el('small', {}, r.needs.length ? r.needs.map(n => `${n.label || n.item} ${n.have} / ${n.count * qty}`).join(', ') : 'No extra items needed')), el('b', { class: 'huge num' }, time(t))),
      el('div', { class: 'statrow' }, stat(r.materialLabel, `${g} / ${gramsOf(r.material)} g`, g > gramsOf(r.material) ? 'bad' : ''), stat('Battery', S.powered ? 'Mains power' : S.charging ? 'On charger' : `-${Math.ceil(drain)}%`, hasBat() && drain > S.battery ? 'bad' : ''), stat('Mode', S.modeLabel)),
      hasBat() && drain > S.battery ? el('p', { class: 'bad' }, 'The battery will not last: the print will pause until you swap it.') : null],
    el('button', { class: 'go', disabled: !!why, onclick: async () => { const x = await act('print', { recipe: r.id, qty }); if (x.ok) { closeModal(); go('home'); } } }, why || `Print ${qty}x`));
  };
  modalPaint();
}

// redraw only when something other than the running numbers changed, so buttons and inputs are not replaced under the cursor
function signature() {
  const s = { ...S, minutes: 0, chargeMinutes: 0, battery: hasBat() ? Math.round(S.battery) : null, job: S.job && { l: S.job.label, q: S.job.qty }, filament: S.job && tab === 'home' ? Math.round(gramsAll() / 5) : S.filament };
  return JSON.stringify([tab, cat, s, D]);
}
function draw(force) {
  if (!S || (!D && tab !== 'home')) return;
  $('#name').textContent = S.name;
  $('#lockIcon').hidden = !S.locked;
  $('#topPct').textContent = S.powered ? 'Mains' : hasBat() ? `${pct()}%` : 'No battery';
  $('#topBat').className = 'chip' + (low() || !hasBat() ? ' gold' : '');
  const n = signature();
  if (!force && n === sig) {
    if (tab === 'home' && S.job && $('#pc')) {
      $('#pc').textContent = `${Math.floor(S.job.percent)}%`;
      $('#lf').textContent = time(S.job.left);
      view.querySelector('.stripes i').style.width = `${S.job.percent}%`;
    }
    return;
  }
  if (!force && tab === 'settings' && document.activeElement && document.activeElement.tagName === 'INPUT') return;
  sig = n;
  const list = view.querySelector('.grid'), top = list ? list.scrollTop : 0;
  view.className = tab;
  view.replaceChildren(...V[tab]());
  const again = view.querySelector('.grid');
  if (again) again.scrollTop = top;
  $('#device').querySelectorAll('nav button').forEach(b => b.classList.toggle('on', b.dataset.tab === tab));
  if (modalPaint) modalPaint();
}
function go(t) { tab = t; draw(true); }
$('#device').querySelectorAll('nav button').forEach(b => b.addEventListener('click', () => { beep(); closeModal(); go(b.dataset.tab); }));
const shut = () => post('close');
$('#close').addEventListener('click', shut);
addEventListener('keydown', e => {
  if (DUI || e.key !== 'Escape' || $('#device').hidden) return;
  if (!$('#modal').hidden) closeModal(); else shut();
});

// ---------------------------------------------------------------- sound (generated, no files)
let ac, hum;
function audio() {
  try { ac = ac || new AudioContext(); if (ac.state === 'suspended') ac.resume(); } catch (e) { ac = null; }
  return ac;
}
function beep() {
  const a = audio();
  if (!a) return;
  const o = a.createOscillator(), g = a.createGain();
  o.frequency.value = 1900;
  g.gain.setValueAtTime(.025, a.currentTime);
  g.gain.exponentialRampToValueAtTime(.0001, a.currentTime + .07);
  o.connect(g).connect(a.destination);
  o.start();
  o.stop(a.currentTime + .08);
}
function printing(vol) {
  if (vol > 0 && !hum) {
    const a = audio();
    if (!a) return;
    const out = a.createGain(), lp = a.createBiquadFilter(), step = a.createOscillator(), fan = a.createBufferSource(), fg = a.createGain(), sg = a.createGain();
    const buf = a.createBuffer(1, a.sampleRate * 2, a.sampleRate), d = buf.getChannelData(0);
    for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
    fan.buffer = buf; fan.loop = true; fg.gain.value = .12; lp.type = 'lowpass'; lp.frequency.value = 900;
    step.type = 'triangle'; step.frequency.value = 220; sg.gain.value = .10;
    fan.connect(lp).connect(fg).connect(out); step.connect(sg).connect(out); out.connect(a.destination);
    out.gain.value = 0;
    fan.start(); step.start();
    const t = setInterval(() => { step.frequency.setTargetAtTime([180, 220, 262, 294, 330, 392][Math.floor(Math.random() * 6)], a.currentTime, .03); }, 280);
    hum = { out, stop() { clearInterval(t); fan.stop(); step.stop(); } };
  }
  if (!hum) return;
  hum.out.gain.setTargetAtTime(vol, ac.currentTime, .15);
  if (vol === 0) { const h = hum; hum = null; setTimeout(() => h.stop(), 800); }
}

function crackSound(vol, big) {
  const a = audio();
  if (!a) return;
  const n = Math.floor(a.sampleRate * (big ? .55 : .22)), buf = a.createBuffer(1, n, a.sampleRate), d = buf.getChannelData(0);
  for (let i = 0; i < n; i++) {                    // a hard knock, then sand trickling
    const t = i / n;
    d[i] = (Math.random() * 2 - 1) * (Math.exp(-t * 26) + (Math.random() > .86 ? .35 : .05) * Math.exp(-t * 4));
  }
  const src = a.createBufferSource(), bp = a.createBiquadFilter(), g = a.createGain();
  src.buffer = buf; bp.type = 'lowpass'; bp.frequency.value = big ? 2600 : 3400; g.gain.value = Math.min(.8, vol);
  src.connect(bp).connect(g).connect(a.destination);
  src.start();
}

// ---------------------------------------------------------------- messages
addEventListener('message', e => {
  const m = e.data || {};
  if (m.type === 'open') {
    document.body.classList.remove('passive');
    C = { modes: m.modes, capacity: m.capacity, maxQty: m.maxQty, images: m.images, drain: m.drain, pickup: m.pickup, charger: m.charger, mainsCharges: m.mainsCharges };
    S = m.state; D = m.detail; tab = 'home'; qty = 1;
    closeModal();
    $('#device').hidden = false;
    draw(true);
  } else if (m.type === 'state' && (DUI || !$('#device').hidden)) {
    S = m.state;
    if (DUI) document.body.classList.toggle('off', S.power === false);
    if (m.detail) D = m.detail;
    draw(false);
  } else if (m.type === 'close') {
    if (DUI) {                                   // the screen stays on, showing the status
      document.body.classList.add('passive');
      closeModal();
      $('#keys').hidden = true;
      tab = 'home';
      draw(true);
    } else $('#device').hidden = true;
  } else if (m.type === 'sound') printing(m.volume);
  else if (m.type === 'crack') crackSound(m.volume, m.big);
});
