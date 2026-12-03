// Admin panel (/printeradmin). Same window as the printer's touchscreen (style.css + the shell pieces of app.js: el, svg,
// time, beep), so it looks exactly like the tablet. Talks to client/admin.lua.
(() => {
  const root = $('#admin');
  const send = (name, data) => fetch(`https://${RES}/${name}`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data || {}) })
    .then(r => r.json()).catch(() => ({ ok: false }));
  const arr = x => Array.isArray(x) ? x : x && typeof x === 'object' ? Object.values(x) : [];   // Lua sends an empty table as {}
  ICON.refresh = 'M19.5 12a7.5 7.5 0 1 1-2.2-5.3M19.5 4.5v4h-4';
  ICON.pin = 'M12 21s-6.5-6.2-6.5-11a6.5 6.5 0 0 1 13 0c0 4.8-6.5 11-6.5 11zM12 7.5a2.5 2.5 0 1 0 0 5 2.5 2.5 0 0 0 0-5z';

  // tablet pieces (same markup as app.js)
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
  function pic(item) {
    if (!item || !A.images) return svg('cube', 'pic line');
    const i = el('img', { class: 'pic', alt: '', src: A.images.replace('%s', encodeURIComponent(item)) });
    i.addEventListener('error', () => i.replaceWith(svg('cube', 'pic line')), { once: true });
    return i;
  }

  let A = null;                                                   // { list, types, images, defaultType }
  let tab = 'list', sel = null, filter = 'all', search = '', draft = null, busy = false, toastT;
  const typeOf = key => A.types.find(t => t.key === key) || A.types[0] || { label: key };

  function say(msg, err) {
    const t = root.querySelector('.atoast');
    if (!t || !msg) return;
    t.textContent = msg;
    t.className = 'atoast show' + (err ? ' err' : '');
    clearTimeout(toastT);
    toastT = setTimeout(() => { t.className = 'atoast'; }, 2600);
  }
  const box = () => root.querySelector('.amodal');
  function closeModal() { const m = box(); if (m) { m.hidden = true; m.replaceChildren(); } }
  function confirmBox(title, text, yes, fn) {
    const m = box();
    m.replaceChildren(el('div', { class: 'dialog' },
      el('div', { class: 'dtitle' }, el('b', {}, title), el('button', { class: 'plain', ariaLabel: 'Close', onclick: closeModal }, svg('x'))),
      el('div', { class: 'dbody' }, el('p', {}, text)),
      el('div', { class: 'dfoot' }, el('button', { onclick: closeModal }, 'Cancel'), el('button', { class: 'danger', onclick: () => { closeModal(); fn(); } }, yes))));
    m.hidden = false;
  }

  async function run(op, arg) {
    if (busy || !sel) return;
    busy = true;
    beep();
    let r = {};
    try { r = await send('admin_do', { id: sel, op, arg }); } finally { busy = false; }
    if (r.list) A.list = arr(r.list);
    if (op === 'delete' && r.ok) sel = null;
    draw();
    say(r.msg, !r.ok);
  }

  function statusText(p) {                                        // [white part, coloured part, card class]
    if (p.status === 'printing') return ['Now ', 'Printing', ''];
    if (p.status === 'paused') return ['Print ', p.reason === 'battery' ? 'Paused: Battery Empty' : p.reason === 'filament' ? 'Paused: No Material' : 'Paused', 'gold'];
    if (p.status === 'done') return ['Print ', 'Finished', 'green'];
    return ['Printer ', 'Idle', ''];
  }
  const noBat = p => p.battery === null || p.battery === undefined;
  const batText = p => p.powered ? (noBat(p) ? 'Mains' : `Mains + ${p.battery}%`) : noBat(p) ? 'None' : `${p.battery}%`;
  const lowBat = p => !p.powered && (noBat(p) || p.battery <= 20);
  const where = p => { const c = p.coords || {}, f = v => typeof v === 'number' ? v.toFixed(1) : '?'; return `${f(c.x)}, ${f(c.y)}, ${f(c.z)}`; };
  const owner = p => p.permanent ? 'Permanent' : p.ownerName || (p.owner ? 'Offline player' : 'Nobody');

  // ---------------------------------------------------------------- printers
  function rows() {
    const q = search.trim().toLowerCase();
    const list = A.list.filter(p => (filter === 'all' || (filter === 'permanent' ? p.permanent : p.type === filter))
      && (!q || p.name.toLowerCase().includes(q) || (p.ownerName || '').toLowerCase().includes(q) || String(p.id).includes(q)));
    if (!list.length) return [el('p', { class: 'muted' }, A.list.length ? 'Nothing matches.' : 'No printers on the server yet.')];
    return list.map(p => {
      const t = typeOf(p.type), [, b] = statusText(p);
      return el('button', { class: 'rowcard prow' + (p.id === sel ? ' on' : ''), onclick: () => { beep(); sel = p.id; closeModal(); draw(); } },
        el('b', {}, p.name, t.illegal ? el('span', { class: 'tag' }, 'Illegal') : null, p.permanent ? el('span', { class: 'tag perm' }, 'Fixed') : null),
        el('span', { class: 'between' }, el('small', {}, p.job ? `${b}  ·  ${Math.floor(p.job.percent)}%` : b), el('small', { class: 'num' }, `${p.distance} m`)),
        p.job ? stripes(p.job.percent, p.status === 'paused' ? 'gold' : '') : null);
    });
  }

  function detail() {
    const p = A.list.find(x => x.id === sel);
    if (!p) return [el('section', { class: 'card' }, head('cube', 'No ', 'Printer', 'Pick a printer on the left to manage it.'))];
    const [wa, wb, cls] = statusText(p), j = p.job, o = p.output, t = typeOf(p.type);
    const main = el('section', { class: 'card main ' + cls }, head('cube', wa, wb, `${p.name}  ·  ${p.typeLabel}  ·  #${p.id}`,
      el('div', { class: 'clock' }, el('b', { class: 'num' }, j ? time(j.left) : `${p.distance} m`), el('small', {}, j ? 'Left' : 'Away'))));
    if (j) main.append(stripes(j.percent, cls), el('div', { class: 'statrow' },
      stat('Design', `${j.qty}x ${j.label}`), stat('Progress', `${Math.floor(j.percent)}%`), stat('Time left', time(j.left)), stat('Owner', owner(p))));
    else main.append(el('div', { class: 'statrow' },
      stat('Ready', o ? `${o.count}x ${o.label}` : 'Nothing'), stat('Owner', owner(p)),
      stat('Position', where(p))));

    const bat = el('section', { class: 'card' + (lowBat(p) ? ' gold' : '') }, el('div', { class: 'between' },
      el('div', {}, el('h3', {}, 'Battery ', el('em', {}, 'Status')), el('small', {}, p.powered ? (noBat(p) ? 'Mains power, no battery inside' : 'Mains power, battery inside as a spare') : noBat(p) ? 'Not inserted' : 'Battery inside')),
      el('b', { class: 'huge num' }, noBat(p) ? (p.powered ? 'Mains' : '--') : `${p.battery}%`)),
      segments(p.battery || 0, lowBat(p) ? 'gold' : ''));

    const mode = (label, sub, on, fn) => el('button', { class: on ? 'gold on' : '', onclick: fn }, el('b', {}, label), el('small', {}, sub));
    const name = el('input', { maxLength: 24, value: p.name, ariaLabel: 'Printer name', placeholder: 'Name' });
    return [main, bat,
      el('div', { class: 'three' },
        tile('spool', 'Print ', 'Material', 'All loaded', `${Object.values(p.filament || {}).reduce((a, g) => a + g, 0)} g`, Object.values(p.filament || {}).reduce((a, g) => a + g, 0) < 100 ? 'gold' : ''),
        tile('bolt', 'Power ', 'Source', 'Battery or mains', batText(p), lowBat(p) ? 'gold' : ''),
        tile('lock', 'User ', 'Access', 'Who may print', p.locked ? 'Owner only' : 'Everyone')),
      el('section', { class: 'card' }, head('pin', 'Go ', 'There', 'Teleport, set a waypoint or move the printer'),
        el('div', { class: 'btns' },
          el('button', { onclick: () => { beep(); send('admin_teleport', { id: p.id }); } }, 'Teleport'),
          el('button', { onclick: () => { beep(); send('admin_waypoint', { id: p.id }); say('Waypoint set.'); } }, 'Waypoint'),
          el('button', { onclick: () => { beep(); send('admin_move', { id: p.id }); } }, 'Move'),
          el('button', { class: 'gold', onclick: () => run('refill') }, 'Refill'))),
      el('section', { class: 'card' + (t.illegal ? ' gold' : '') }, head('cube', 'Printer ', 'Type', t.illegal ? 'Illegal: police can be alerted' : 'Changes the model and the designs'),
        el('div', { class: 'btns' }, A.types.map(x => el('button', { class: x.key === p.type ? (x.illegal ? 'gold on' : 'go on') : '', onclick: () => x.key !== p.type && run('type', x.key) }, x.label)))),
      el('section', { class: 'card' }, head('gauge', 'Printer ', 'Settings', 'Tap to switch on or off'),
        el('div', { class: 'three modes' },
          mode('Permanent', p.permanent ? 'On  ·  no owner, no pick up' : 'Off  ·  owned by a player', p.permanent, () => run('permanent', !p.permanent)),
          mode('Mains Power', p.powered ? 'On  ·  never needs a battery' : 'Off  ·  runs on a battery', p.powered, () => run('powered', !p.powered)),
          mode('Locked', p.locked ? 'On  ·  owner and admins only' : 'Off  ·  everyone can print', p.locked, () => run('lock', !p.locked)))),
      el('div', { class: 'half' },
        el('section', { class: 'card' }, head('tag', 'Printer ', 'Name', 'Up to 24 characters'),
          el('div', { class: 'btns' }, name, el('button', { class: 'go fit', onclick: () => run('rename', name.value) }, 'Save'))),
        el('section', { class: 'card' }, head('x', 'Remove ', 'Printer', 'Its print, battery and materials are lost'),
          el('div', { class: 'btns' }, el('button', { class: 'danger', onclick: () => { beep(); confirmBox('Delete Printer', `Delete ${p.name}? Its print, battery and materials are lost.`, 'Delete', () => run('delete')); } }, 'Delete'))))];
  }

  function listView() {
    const chips = [['all', 'All'], ...A.types.map(t => [t.key, t.label.replace(/ ?3D Printer$/, '') || t.label]), ['permanent', 'Permanent']];
    const n = A.list.length;
    const find = el('input', { placeholder: 'Search name, owner or id', value: search, ariaLabel: 'Search',
      oninput: e => { search = e.target.value; root.querySelector('.rows').replaceChildren(...rows()); } });
    return [el('div', { class: 'dash' },
      el('section', { class: 'card recent' }, head('list', 'All ', 'Printers', `${n} on the server, nearest first`),
        find,
        el('span', { class: 'pills' }, chips.map(([k, l]) => el('button', { class: filter === k ? 'on' : '', onclick: () => { beep(); filter = k; draw(); } }, l))),
        el('div', { class: 'rows' }, rows())),
      el('div', { class: 'col adet' }, detail()))];
  }

  // ---------------------------------------------------------------- place new
  function placeView() {
    draft = draft || { type: A.defaultType, name: '', permanent: true, powered: true, locked: false };
    const t = typeOf(draft.type);
    const mode = (label, sub, key) => el('button', { class: draft[key] ? 'gold on' : '', onclick: () => { beep(); draft[key] = !draft[key]; draw(); } },
      el('b', {}, label), el('small', {}, (draft[key] ? 'On  ·  ' : 'Off  ·  ') + sub));
    const cards = A.types.map(x => el('section', { class: 'card job' + (x.key === draft.type ? '' : ' dim') + (x.illegal ? ' gold' : '') },
      el('div', { class: 'between top' }, el('div', { class: 'name' }, el('h3', {}, x.label), el('small', {}, x.item ? `Item: ${x.item}` : 'Admin only')),
        el('div', { class: 'clock' }, el('b', { class: 'num' }, `${x.recipes}`), el('small', {}, x.recipes === 1 ? 'design' : 'designs'))),
      el('div', { class: 'mid' }, pic(x.item), el('div', { class: 'statrow' },
        stat('Model', x.dark ? 'Black' : 'White'), stat('Police alert', x.alert ? `${x.alert}%` : 'None', x.alert ? 'bad' : ''), stat('Seize', x.seize ? 'Yes' : 'No', x.seize ? 'bad' : ''))),
      el('button', { class: x.key === draft.type ? (x.illegal ? 'gold' : 'go') : '', onclick: () => { beep(); draft.type = x.key; draw(); } }, x.key === draft.type ? 'Selected' : 'Select')));
    const name = el('input', { placeholder: `Name (empty = ${t.label})`, maxLength: 24, value: draft.name, ariaLabel: 'Printer name', oninput: e => { draft.name = e.target.value; } });
    return [head('cube', 'Place ', 'Printer', 'Pick a type, set it up, then aim where it goes.'),
      el('div', { class: 'grid' }, cards),
      el('section', { class: 'card' }, head('gauge', 'New ', t.label, 'The window closes and a see-through printer follows your aim: scroll to rotate, E to place, Backspace to cancel.'),
        el('div', { class: 'three modes' }, mode('Permanent', 'no owner, no pick up', 'permanent'), mode('Mains Power', 'never needs a battery', 'powered'), mode('Locked', 'admins only', 'locked')),
        el('div', { class: 'btns' }, name, el('button', { class: 'go fit', onclick: () => { beep(); send('admin_place', { ...draft, name: draft.name.trim() || null }); } }, 'Place Printer')))];
  }

  // ---------------------------------------------------------------- window
  function shell() {
    const tabs = [['list', 'Printers'], ['place', 'Place New']];
    root.replaceChildren(el('div', { class: 'ascreen' },
      el('div', { class: 'title' }, svg('cube'), el('span', {}, 'Printer Admin'), el('span', { class: 'grow' }),
        el('button', { class: 'aclose', ariaLabel: 'Refresh', title: 'Refresh', onclick: refresh }, svg('refresh')),
        el('button', { class: 'aclose', ariaLabel: 'Close', onclick: close }, svg('x'))),
      el('header', {},
        el('nav', {}, tabs.map(([id, label]) => { const b = el('button', { onclick: () => { beep(); closeModal(); tab = id; draw(); } }, label); b.dataset.atab = id; return b; })),
        el('div', { class: 'who' }, el('b', { class: 'aname' }, 'Server Printers'), el('span', { class: 'chips' }))),
      el('main', { class: 'aview' }),
      el('div', { class: 'atoast', role: 'status' }),
      el('div', { class: 'amodal', hidden: true })));
  }

  function draw() {
    if (!A) return;
    if (!root.querySelector('.ascreen')) shell();
    const view = root.querySelector('.aview');
    const keep = [...view.querySelectorAll('.rows, .adet, .grid')].map(e => e.scrollTop);
    const n = A.list.length, printing = A.list.filter(p => p.status === 'printing').length, illegal = A.list.filter(p => typeOf(p.type).illegal).length;
    root.querySelector('.chips').replaceChildren(
      el('span', { class: 'chip' }, svg('cube'), `${n} placed`),
      el('span', { class: 'chip' }, svg('clock'), `${printing} printing`),
      illegal ? el('span', { class: 'chip gold' }, `${illegal} illegal`) : null);
    root.querySelectorAll('nav button').forEach(b => b.classList.toggle('on', b.dataset.atab === tab));
    view.className = 'aview ' + (tab === 'list' ? 'home' : 'aplace');
    view.replaceChildren(...(tab === 'list' ? listView() : placeView()));
    [...view.querySelectorAll('.rows, .adet, .grid')].forEach((e, i) => { e.scrollTop = keep[i] || 0; });
  }

  async function refresh() {
    beep();
    const r = await send('admin_refresh');
    if (r.list) { A.list = arr(r.list); draw(); say('Refreshed.'); }
  }
  function close() { closeModal(); root.hidden = true; send('admin_close'); }

  addEventListener('message', e => {
    const m = e.data || {};
    if (m.type === 'admin') {
      A = { list: arr(m.list), types: arr(m.types), images: m.images, defaultType: m.defaultType };
      if (sel && !A.list.find(p => p.id === sel)) sel = null;
      if (!sel && A.list.length) sel = A.list[0].id;
      draft = null;
      root.hidden = false;
      draw();
    } else if (m.type === 'adminList' && A) {
      A.list = arr(m.list);
      if (!root.hidden && !(document.activeElement && document.activeElement.tagName === 'INPUT')) draw();
    } else if (m.type === 'adminHide') { closeModal(); root.hidden = true; }
  });
  addEventListener('keydown', e => {
    if (root.hidden || e.key !== 'Escape') return;
    const m = box();
    if (m && !m.hidden) closeModal(); else close();
  });
})();
