// Paints the prop's screen atlas (1024 x 2048, same layout as make_textures.py) except the touchscreen, which is the page itself:
//   0,656 640x320 battery display | 660..970 LEDs, lamp, power button | 0,1040 1024x640 printing panel of the auto prop
'use strict';
(() => {
const x = document.getElementById('c').getContext('2d');
const G = '#2fd4ee', W = '#eef0f6', M = '#8d919c', BG = '#060708', CARD = '#15171a', R = '#f2c230', A = '#f2c230';
const matGrams = () => {                       // the material of the running job, else everything loaded
  const f = S.filament || {};
  if (typeof f === 'number') return Math.round(f);
  if (S.job && S.job.material) return Math.round(f[S.job.material] || 0);
  return Math.round(Object.values(f).reduce((a, g) => a + g, 0));
};
let S = { name: '3D Printer', status: 'idle', battery: 100, charging: false, filament: { plastic: 1000 }, modeLabel: 'Balanced', minutes: 25, chargeMinutes: 0 };

const rect = (a, b, w, h, c) => { x.fillStyle = c; x.fillRect(a, b, w, h); };
function rr(a, b, w, h, r, c, line) { x.beginPath(); x.roundRect(a, b, w, h, r); if (line) { x.strokeStyle = c; x.lineWidth = line; x.stroke(); } else { x.fillStyle = c; x.fill(); } }
function tx(s, a, b, size, c, bold, align, max) {
  x.font = (bold ? '700 ' : '400 ') + size + 'px Archivo,"Segoe UI",sans-serif'; x.fillStyle = c || W; x.textAlign = align || 'left'; x.textBaseline = 'middle';
  x.fillText(String(s), a, b, max);
}
function bolt(a, b, s, c) { x.fillStyle = c; x.beginPath(); for (const [p, q] of [[.12, -1], [-.5, .15], [-.05, .15], [-.15, 1], [.5, -.2], [.05, -.2]]) x.lineTo(a + p * s, b + q * s); x.fill(); }
function batt(a, b, w, h, p, c) {
  rr(a, b, w, h, h * .14, W, Math.max(3, h * .07)); rr(a + w + h * .04, b + h * .3, h * .1, h * .4, 2, W);
  const pad = h * .15, cw = (w - 2 * pad - 1.5 * pad) / 4;
  for (let i = 0; i < 4; i++) if (p > i * 25 + (i ? 0 : .5)) rr(a + pad + i * (cw + pad * .5), b + pad, cw, h - 2 * pad, 2, c);
}
const time = s => { s = Math.max(0, Math.round(s)); const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60); return h ? h + ' h ' + m + ' min' : m ? m + ' min' : s + ' s'; };

function head(y, has, p, col) {
  rect(0, y, 1024, 640, BG); rect(0, y, 1024, 84, '#1a1a19');
  tx(S.name, 36, y + 42, 40, W, true, 'left', 600);
  tx(has ? Math.round(p) + '%' : '--', 800, y + 42, 34, W, true, 'right');
  batt(826, y + 24, 92, 36, p, col);
  if (S.charging) bolt(960, y + 42, 20, G);
}
function draw() {
  const has = typeof S.battery === 'number', p = has ? S.battery : 0, on = S.power !== undefined ? S.power : (S.charging && has || p > 0), col = p <= 20 ? R : G;
  rect(0, 0, 1024, 2048, '#000');
  rect(740, 660, 70, 70, on ? '#fffaf0' : '#15161a');                    // interior lamp
  rect(660, 660, 70, 70, on ? '#46ff8c' : '#10180f');
  for (let i = 0; i < 4; i++) rect(660 + 80 * i, 900, 70, 70, has && p > i * 25 + (i ? 0 : .5) ? (p <= 20 ? '#ff5548' : '#46ff8c') : '#101612');
  rect(660, 760, 128, 128, '#0c0d0e');                                    // power button
  x.strokeStyle = on ? '#7de8f7' : '#3a4440'; x.lineWidth = 8; x.beginPath(); x.arc(724, 826, 30, -55 * Math.PI / 180, 235 * Math.PI / 180); x.stroke(); x.beginPath(); x.moveTo(724, 786); x.lineTo(724, 824); x.stroke();
  if (!on) return;

  // battery display
  const o = 656; rect(0, o, 640, 320, '#060a0c');
  if (S.powered && !has) {                                                // mains power, no battery inside
    batt(34, o + 34, 176, 86, 0, col); bolt(122, o + 77, 34, G);
    tx('Mains', 606, o + 78, 92, W, true, 'right');
    tx('Mains power', 34, o + 162, 36, G, true); tx('No battery inside', 34, o + 216, 28, M);
    tx('Power mode', 34, o + 290, 28, M); tx(S.modeLabel, 606, o + 290, 30, W, true, 'right');
    return;
  } batt(34, o + 34, 176, 86, p, col); if (S.charging) bolt(122, o + 77, 34, '#060a0c');
  tx(Math.round(p) + '%', 606, o + 78, 104, W, true, 'right');
  if (S.charging) { bolt(50, o + 162, 22, G); tx(p >= 100 ? 'Charging complete' : 'Charging', 84, o + 162, 36, G, true); } else tx(p <= 20 ? 'Battery low' : 'On battery', 34, o + 162, 36, p <= 20 ? R : W, true);
  tx('Remaining', 34, o + 216, 28, M); tx(Math.round(518 * p / 100) + ' Wh · ' + (S.charging && p < 100 ? S.chargeMinutes + ' min to full' : S.minutes + ' min'), 606, o + 216, 30, W, true, 'right');
  rr(34, o + 242, 572, 16, 8, '#242e34'); if (p > 1) rr(34, o + 242, 572 * p / 100, 16, 8, col);
  tx('Power mode', 34, o + 290, 28, M); tx(S.modeLabel, 606, o + 290, 30, W, true, 'right');

  // printing panel of the self-playing prop (kar_printer3d_auto)
  const q = 1040, j = S.job || { label: '', qty: 1, percent: 100, left: 0 }, pause = S.status === 'paused';
  head(q, has, p, col); rr(36, q + 112, 952, 278, 18, CARD);
  tx(pause ? ({ battery: 'Battery empty', filament: 'Out of material' }[S.reason] || 'Paused') : 'Printing', 70, q + 160, 46, pause ? A : W, true);
  tx(Math.floor(j.percent) + '%', 954, q + 160, 56, G, true, 'right');
  tx(j.qty + 'x ' + j.label, 70, q + 222, 28, M, false, 'left', 560); tx(time(j.left) + ' left', 954, q + 222, 28, M, false, 'right');
  rr(70, q + 254, 884, 24, 12, '#2c3842'); if (j.percent > 1) rr(70, q + 254, 884 * Math.min(100, j.percent) / 100, 24, 12, pause ? A : G);
  [[70, 'Nozzle', '210 °C'], [300, 'Bed', '60 °C'], [500, 'Material', matGrams() + ' g'], [740, 'Battery Status', S.charging ? 'Charging' : 'On battery']].forEach(([a, l, v]) => { tx(l, a, q + 315, 24, M); tx(v, a, q + 355, 32, W, true, 'left', 210); });
  [[36, pause ? 'Resume' : 'Pause', '#1b1d21'], [363, 'Settings', '#1b1d21'], [690, 'Stop', '#962a24']].forEach(([a, l, c]) => { rr(a, q + 420, 297, 180, 20, c); tx(l, a + 148, q + 510, 42, W, true, 'center'); });
}
draw();
if (document.fonts) document.fonts.load('700 40px Archivo').then(draw).catch(() => {});
addEventListener('message', e => { const d = e.data || {}; if (d.state && d.state.status) { S = d.state; draw(); } });
})();
