// Admin panel (/printeradmin) and the print viewer (target "Check print"). Talks to client/admin.lua and client/peek.lua.
(() => {
  const RES = typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'gen_printer3d';
  const $ = s => document.querySelector(s);
  const post = (name, data) => fetch(`https://${RES}/${name}`, { method: 'POST', body: JSON.stringify(data || {}) }).then(r => r.json()).catch(() => ({}));
  function el(tag, attrs, ...kids) {
    const e = document.createElement(tag);
    for (const [k, v] of Object.entries(attrs || {})) {
      if (v === null || v === undefined || v === false) continue;
      if (k.startsWith('on')) e.addEventListener(k.slice(2), v);
      else if (k === 'class') e.className = v;
      else if (k === 'style') e.style.cssText = v;
      else e.setAttribute(k, v === true ? '' : v);
    }
    for (const k of kids.flat(9)) if (k !== null && k !== undefined && k !== false) e.append(k.nodeType ? k : document.createTextNode(k));
    return e;
  }
  const two = (a, b) => [a, el('em', {}, b)];                   // two-tone title: white + lavender
  const STATUS = { idle: ['Printer ', 'Idle'], printing: ['Now ', 'Printing'], paused: ['Print ', 'Paused'], done: ['Print ', 'Finished'] };
  const time = s => { s = Math.max(0, Math.round(s)); const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), x = s % 60;
    return h ? `${h}:${String(m).padStart(2, '0')}:${String(x).padStart(2, '0')}` : `${m}:${String(x).padStart(2, '0')}`; };
  function segs(pct, n = 20, small) {                              // slanted segment bar, the current segment in yellow
    const done = Math.floor(pct / 100 * n + 1e-6);
    return el('div', { class: 'segs' + (small ? ' small' : '') }, Array.from({ length: n }, (_, i) =>
      el('i', { class: i < done ? 'on' : (i === done && pct > 0 && pct < 100 ? 'cur' : '') })));
  }
  const arr = x => Array.isArray(x) ? x : x && typeof x === 'object' ? Object.values(x) : [];   // Lua sends an empty table as {}
  const stat = (label, value, bad) => el('div', { class: 'stat' }, el('small', {}, label), el('b', { class: bad ? 'bad' : '' }, value));

  // ---------------------------------------------------------------------------------------------------- admin
  let A = null;                                                   // { list, types, images, defaultType }
  let tab = 'list', sel = null, filter = 'all', search = '', draft = null, busy = false;
  const typeOf = key => A.types.find(t => t.key === key) || A.types[0];

  function toast(msg, err) {
    const t = $('#admin .atoast');
    if (!t || !msg) return;
    t.textContent = msg;
    t.className = 'atoast show' + (err ? ' err' : '');
    clearTimeout(toast.t);
    toast.t = setTimeout(() => { t.className = 'atoast' + (err ? ' err' : ''); }, 2600);
  }

  async function run(op, arg) {
    if (busy || !sel) return;
    busy = true;
    const r = await post('admin_do', { id: sel, op, arg });
    busy = false;
    if (r.list) A.list = arr(r.list);
    if (op === 'delete' && r.ok) sel = null;
    toast(r.msg, !r.ok);
    draw();
  }

  function confirmBox(title, text, yes, fn) {
    const box = el('div', { class: 'aconfirm' }, el('div', { class: 'card red' },
      el('h3', {}, title), el('small', {}, text),
      el('div', { class: 'grid2' },
        el('button', { class: 'bar', onclick: () => box.remove() }, 'Cancel'),
        el('button', { class: 'bar red', onclick: () => { box.remove(); fn(); } }, yes))));
    $('#admin').append(box);
  }

  function tags(p) {
    const t = typeOf(p.type);
    return el('div', { class: 'tags' },
      el('span', { class: 'tag' + (t.illegal ? ' illegal' : '') }, p.typeLabel),
      p.status !== 'idle' ? el('span', { class: `tag st-${p.status}` }, STATUS[p.status] ? STATUS[p.status][1] : p.status) : null,
      p.permanent ? el('span', { class: 'tag perm' }, 'Permanent') : null,
      p.powered ? el('span', { class: 'tag mains' }, 'Mains') : null,
      p.locked ? el('span', { class: 'tag lock' }, 'Locked') : null);
  }

  function rows() {
    const q = search.trim().toLowerCase();
    const list = A.list.filter(p => (filter === 'all' || (filter === 'permanent' ? p.permanent : p.type === filter))
      && (!q || p.name.toLowerCase().includes(q) || (p.ownerName || '').toLowerCase().includes(q) || p.id.includes(q)));
    if (!list.length) return [el('div', { class: 'empty' }, A.list.length ? 'Nothing matches.' : 'No printers on the server yet.')];
    return list.map(p => el('button', { class: 'prow' + (p.id === sel ? ' on' : ''), onclick: () => { sel = p.id; draw(); } },
      el('b', {}, p.name), el('span', { class: 'd' }, `${p.distance} m`),
      tags(p), el('span', { class: 'd' }, p.job ? `${Math.floor(p.job.percent)}%` : ''),
      p.job ? segs(p.job.percent, 24, true) : null));
  }

  function detail() {
    const p = A.list.find(x => x.id === sel);
    if (!p) return el('div', { class: 'dside' }, el('div', { class: 'empty' }, 'Pick a printer on the left.'));
    const t = typeOf(p.type), st = STATUS[p.status] || ['', p.status];
    const job = p.job, out = p.output;
    const owner = p.permanent ? 'Nobody (permanent)' : p.ownerName || (p.owner ? 'Offline player' : 'Nobody');
    const lowBat = !p.powered && (p.battery === null || p.battery === undefined || p.battery <= 15);
    return el('div', { class: 'dside' },
      el('div', { class: 'dhead' },
        el('div', {}, el('h2', {}, two(...p.name.includes(' ') ? [p.name.slice(0, p.name.lastIndexOf(' ') + 1), p.name.slice(p.name.lastIndexOf(' ') + 1)] : ['', p.name])),
          el('small', {}, `${p.typeLabel}  ·  ${p.id}`)),
        el('div', { class: 'clock' }, el('b', {}, job ? time(job.left) : `${p.distance} m`), el('small', {}, job ? 'Left' : 'Away'))),
      el('div', { class: 'card' + (p.status === 'paused' ? ' yel' : p.status === 'done' ? ' grn' : '') },
        el('h3', {}, two(...st)),
        job ? [el('div', { class: 'stats' }, stat('Design', `${job.label} x${job.qty}`), stat('Progress', `${Math.floor(job.percent)}%`), stat('Time left', time(job.left))),
               segs(job.percent)]
          : out ? el('div', { class: 'stats' }, stat('Ready', `${out.label} x${out.count}`)) : el('small', {}, 'Nothing is printing.'),
        el('div', { class: 'stats' },
          stat('Owner', owner),
          stat('Battery', p.powered ? 'Mains power' : p.battery === null || p.battery === undefined ? 'None' : `${p.battery}%`, lowBat),
          stat('Filament', `${p.filament} g`, p.filament < 50),
          stat('Position', `${p.coords.x.toFixed(1)}, ${p.coords.y.toFixed(1)}, ${p.coords.z.toFixed(1)}`))),
      el('div', { class: 'grid3' },
        el('button', { onclick: () => post('admin_teleport', { id: p.id }) }, 'Teleport'),
        el('button', { onclick: () => { post('admin_waypoint', { id: p.id }); toast('Waypoint set.'); } }, 'Waypoint'),
        el('button', { onclick: () => post('admin_move', { id: p.id }) }, 'Move')),
      el('button', { class: 'bar yel', onclick: () => run('refill') }, 'Refill Battery & Filament'),
      el('div', { class: 'card' }, el('h3', {}, two('Printer ', 'Type')),
        el('div', { class: 'grid2' }, A.types.map(x => el('button', { class: 'typebtn' + (x.key === p.type ? ' on' : ''), disabled: x.key === p.type,
          onclick: () => run('type', x.key) }, x.label)))),
      el('div', { class: 'card' }, el('h3', {}, two('Printer ', 'Settings')),
        toggle('Permanent', 'No owner, cannot be picked up', p.permanent, () => run('permanent', !p.permanent)),
        toggle('Mains power', 'Never needs a battery', p.powered, () => run('powered', !p.powered)),
        toggle('Locked', 'Only the owner and admins can use it', p.locked, () => run('lock', !p.locked)),
        el('div', { class: 'row' }, el('input', { id: 'rn', value: p.name, maxlength: 24, placeholder: 'Name' }),
          el('button', { onclick: () => run('rename', $('#rn').value) }, 'Rename'))),
      el('button', { class: 'bar red', onclick: () => confirmBox('Delete printer', `Delete ${p.name}? Its print, battery and filament are lost.`, 'Delete', () => run('delete')) }, 'Delete Printer'));
  }

  function toggle(title, sub, on, fn) {
    return el('button', { class: 'tog' + (on ? ' on' : ''), onclick: fn }, el('span', {}, title, el('small', {}, sub)), el('i'));
  }

  function listView() {
    const chips = [['all', 'All'], ...A.types.map(t => [t.key, t.label]), ['permanent', 'Permanent']];
    return el('div', { class: 'split' },
      el('div', { class: 'lside' },
        el('div', { class: 'filters' },
          el('input', { placeholder: 'Search name, owner or id', value: search, oninput: e => { search = e.target.value; const l = $('#admin .plist'); l.replaceChildren(...rows()); } }),
          el('div', { class: 'chips' }, chips.map(([k, l]) => el('button', { class: filter === k ? 'on' : '', onclick: () => { filter = k; draw(); } }, l)))),
        el('div', { class: 'plist' }, rows())),
      detail());
  }

  function placeView() {
    draft = draft || { type: A.defaultType, name: '', permanent: true, powered: true, locked: false };
    const t = typeOf(draft.type);
    return el('div', { class: 'place' },
      el('div', { class: 'types' }, A.types.map(x => el('button', { class: 'tcard' + (x.illegal ? ' illegal' : '') + (x.key === draft.type ? ' on' : ''),
          onclick: () => { draft.type = x.key; draw(); } },
        x.item && A.images ? el('img', { class: 'ticon', src: A.images.replace('%s', x.item), onerror: e => { e.target.replaceWith(el('div', { class: 'sw', style: `background:${x.dark ? '#16171a' : '#e4e6e8'}` })); } })
          : el('div', { class: 'sw', style: `background:${x.dark ? '#16171a' : '#e4e6e8'}` }),
        el('h3', {}, x.label),
        el('small', {}, `${x.recipes} design${x.recipes === 1 ? '' : 's'}${x.item ? '  ·  item ' + x.item : '  ·  admin only'}`),
        x.alert || x.seize ? el('div', { class: 'tags' }, x.alert ? el('span', { class: 'tag illegal' }, `Police alert ${x.alert}%`) : null,
          x.seize ? el('span', { class: 'tag illegal' }, 'Can be seized') : null) : null))),
      el('div', { class: 'opts' },
        el('div', { class: 'card' }, el('h3', {}, two('New ', t.label)),
          el('input', { placeholder: `Name (empty = ${t.label})`, maxlength: 24, value: draft.name, oninput: e => { draft.name = e.target.value; } }),
          toggle('Permanent', 'No owner, cannot be picked up', draft.permanent, () => { draft.permanent = !draft.permanent; draw(); }),
          toggle('Mains power', 'Never needs a battery', draft.powered, () => { draft.powered = !draft.powered; draw(); }),
          toggle('Locked', 'Only admins can use it', draft.locked, () => { draft.locked = !draft.locked; draw(); })),
        el('small', {}, 'The panel closes and a see-through printer follows your aim: scroll to rotate, E to place, Backspace to cancel.'),
        el('button', { class: 'bar lav', onclick: () => post('admin_place', { ...draft, name: draft.name.trim() || null }) }, 'Place Printer')));
  }

  function draw() {
    const root = $('#admin');
    const n = A.list.length, busyN = A.list.filter(p => p.status === 'printing').length;
    const scroll = root.querySelector('.plist')?.scrollTop || 0, dscroll = root.querySelector('.dside')?.scrollTop || 0;
    root.replaceChildren(el('div', { class: 'aw' },
      el('div', { class: 'atop' },
        el('div', {}, el('h1', {}, two('Printer ', 'Admin')), el('small', {}, `${n} printer${n === 1 ? '' : 's'} on the server  ·  ${busyN} printing`)),
        el('button', { class: 'x', title: 'Close', onclick: close }, '✕')),
      el('div', { class: 'atabs' },
        el('button', { class: tab === 'list' ? 'on' : '', onclick: () => { tab = 'list'; draw(); } }, 'All Printers'),
        el('button', { class: tab === 'place' ? 'on' : '', onclick: () => { tab = 'place'; draw(); } }, 'Place New'),
        el('button', { onclick: async () => { const r = await post('admin_refresh'); if (r.list) { A.list = arr(r.list); draw(); toast('Refreshed.'); } } }, 'Refresh')),
      el('div', { class: 'abody' }, tab === 'list' ? listView() : placeView())),
      el('div', { class: 'atoast' }));
    const pl = root.querySelector('.plist'), ds = root.querySelector('.dside');
    if (pl) pl.scrollTop = scroll;
    if (ds) ds.scrollTop = dscroll;
  }

  function close() { $('#admin').hidden = true; post('admin_close'); }

  // ---------------------------------------------------------------------------------------------------- viewer
  function peek(d) {
    const st = STATUS[d.status] || ['', d.status], j = d.job, o = d.output;
    const img = item => item ? el('img', { class: 'pic', src: d.images.replace('%s', item), onerror: e => { e.target.style.visibility = 'hidden'; } }) : null;
    const lowBat = !d.powered && (d.battery === null || d.battery === undefined || d.battery <= 15);
    $('#peek').replaceChildren(el('div', { class: 'pk' + (d.illegal ? ' illegal' : '') },
      el('div', { class: 'top' },
        el('div', {}, el('h2', {}, two(...st)), el('small', { class: 'sub' }, `${d.name}  ·  ${d.typeLabel}`)),
        j ? el('div', { class: 'clock' }, el('b', {}, time(j.left)), el('small', {}, d.status === 'paused' ? 'Paused' : 'Left')) : null),
      j ? el('div', { class: 'job' + (d.status === 'paused' ? ' yel' : '') }, img(j.item),
            el('div', {}, el('b', {}, `${j.label} x${j.qty}`), el('small', { style: 'display:block' }, d.status === 'paused'
              ? (d.reason === 'battery' ? 'Waiting for a battery' : d.reason === 'filament' ? 'Out of filament' : 'Paused by the user')
              : `${Math.floor(j.percent)}% done`)))
        : o ? el('div', { class: 'job grn' }, img(o.item), el('div', {}, el('b', {}, `${o.label} x${o.count}`), el('small', { class: 'grnt', style: 'display:block' }, d.block ? 'Ready: a sand block to take out' : 'Ready to take out')))
        : el('small', {}, 'Nothing is printing.'),
      j ? segs(j.percent) : null,
      el('div', { class: 'stats' },
        stat('Filament', `${d.filament} g`, d.filament < 50),
        stat('Battery', d.powered ? 'Mains' : d.battery === null || d.battery === undefined ? 'None' : `${Math.round(d.battery)}%`, lowBat),
        stat('Mode', d.modeLabel))));
    $('#peek').hidden = false;
  }

  addEventListener('message', e => {
    const m = e.data || {};
    if (m.type === 'admin') {
      A = { list: arr(m.list), types: arr(m.types), images: m.images, defaultType: m.defaultType };
      if (sel && !A.list.find(p => p.id === sel)) sel = null;
      draft = null;
      $('#admin').hidden = false;
      draw();
    } else if (m.type === 'adminList' && A) {
      A.list = arr(m.list);
      if (!$('#admin').hidden) draw();
    } else if (m.type === 'adminHide') $('#admin').hidden = true;
    else if (m.type === 'peek') peek(m.data);
    else if (m.type === 'peekClose') $('#peek').hidden = true;
  });
  addEventListener('keydown', e => {
    if ($('#admin').hidden) return;
    if (e.key === 'Escape') { const c = $('#admin .aconfirm'); if (c) c.remove(); else close(); }
  });
})();
