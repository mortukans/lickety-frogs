/* Level generator for Lickety Frogs. Used offline for the 300 journey levels (levels/build_levels.js) and on the device for the
   Daily Picture and for Candy Rain. Everything is driven by a seed, so the same date gives the same puzzle on every phone. */
(function (root) {
'use strict';
var E = (typeof module !== 'undefined' && module.exports) ? require('./engine.js') : root.Engine;
var NAMES = { r: 'Red', o: 'Orange', y: 'Yellow', g: 'Green', s: 'Sky', b: 'Blue', p: 'Purple', k: 'Pink', n: 'Choco', w: 'White', c: 'Midnight', a: 'Peach' };
/* second colour that decorates a background: clouds, stars, dots */
var DECO = { s: 'w', b: 'y', w: 's', y: 'o', k: 'w', g: 'y', p: 'k', o: 'y', c: 'w', r: 'o', a: 'w', n: 'o' };
/* colour swaps that keep a picture readable. "ry" = red becomes yellow */
var SWAPS = { heart: ['rk', 'rp', 'rb', 'ro'], cherry: ['rp', 'ro', 'rk'], star: ['yk', 'yo', 'yg'], mushroom: ['rp', 'ro', 'rb', 'rk'], apple: ['rg', 'ry'], fish: ['or', 'op', 'ok', 'oy'], duck: ['yk', 'yw', 'yg'],
  butterfly: ['pb', 'pr', 'ps'], teapot: ['br', 'bp', 'bg', 'bk'], whale: ['bp', 'bk', 'bc'], rocket: ['ro', 'rp', 'rg'], donut: ['kn', 'kg', 'kr', 'kp'], umbrella: ['rp', 'rb', 'rg', 'rk'], cat: ['oa', 'os', 'ok'],
  lighthouse: ['rb', 'ro', 'rp'], icecream: ['kg', 'ky', 'ks', 'kp'], cupcake: ['kp', 'ks', 'ky', 'kr'], snail: ['op', 'ob', 'or', 'ok'], ladybug: ['ro', 'ry', 'rp'], crab: ['ro', 'rp', 'rb'], octopus: ['pg', 'py', 'pa', 'pn'],
  turtle: ['gs', 'gp', 'gb'], owl: ['np', 'nb', 'no'], fox: ['oa', 'or', 'on'], bear: ['no', 'np', 'nb'], rabbit: ['wa', 'wn', 'ws'], pig: ['ks', 'ky', 'kp'], chick: ['yk', 'yo', 'ys'], frogface: ['gr', 'gp', 'go', 'gk'], balloon: ['rb', 'rp', 'rk', 'rg'],
  sailboat: ['rp', 'ro', 'rk', 'rg'], gem: ['br', 'bg', 'bp', 'bk'], gift: ['rb', 'rg', 'rk', 'rp'], guitar: ['or', 'ob', 'op'], candle: ['wk', 'wr', 'ws'], house: ['rb', 'rp', 'rg'], tulip: ['rp', 'ro', 'ry', 'rk'], grapes: ['pg', 'pr', 'pb'], coffee: ['rb', 'rp', 'rg', 'ro'],
  candy: ['pr', 'pb', 'pg', 'po'], robot: ['so', 'sk', 'sg'], ufo: ['pr', 'po', 'pk'], planet: ['op', 'or', 'ok', 'og'], volcano: ['np', 'nb', 'nc'], camera: ['br', 'bp', 'bk', 'bg'], car: ['rb', 'rp', 'rg', 'ro'], flamingo: ['kr', 'ko', 'kp'], parrot: ['rg', 'rp', 'ro'], seahorse: ['op', 'or', 'ok'],
  starfish: ['or', 'op', 'ob'], jellyfish: ['ks', 'ky', 'kg'], pumpkin: ['ow', 'og'], acorn: ['nr', 'ng'], letter: ['wk', 'wy', 'ws'], boot: ['yr', 'yg', 'yk', 'yb'], headphones: ['pr', 'pb', 'pg'], dragonfly: ['bp', 'br', 'bo'], lantern: ['rg', 'rp', 'rk'], icepop: ['rk', 'rp', 'rg'], cloud: ['ws', 'wk'], tree: ['gk', 'go', 'gy'], crown: ['yw', 'yo'], bell: ['yw', 'yo'] };

function parsePictures(txt) {
  var out = [], cur = null;
  txt.split('\n').forEach(function (l) {
    if (!l || l[0] === '#') return;
    if (l[0] === '@') { var a = l.slice(1).split('|'); cur = { id: a[0], title: a[1], mode: a[2], bgs: a[3].split(','), world: +a[4], rows: [] }; out.push(cur); }
    else { var r = l.split('').reverse().join(''); cur.rows.push(cur.mode === 'F' ? l : cur.mode === 'E' ? l + r : l + r.slice(1)); }
  });
  return out;
}
function rows2(W, H, c) { var g = []; for (var y = 0; y < H; y++) { g.push([]); for (var x = 0; x < W; x++) g[y].push(c); } return g; }

/* Compose picture + background + frame into a full W x H grid. v: {mirror, swap:'ry'|'' , bg:'s_g', deco:0..4, frame:''|'solid'|'check'|'corners', pad:[l,r,t,b]} */
function compose(pic, v) {
  var src = pic.rows, pw = src[0].length, ph = src.length, fr = v.frame ? 1 : 0, L = v.pad[0] + fr, R = v.pad[1] + fr, T = v.pad[2] + fr, B = v.pad[3] + fr, W = pw + L + R, H = ph + T + B;
  var bg = v.bg.split('_'), sky = bg[0], ground = bg[1] || '', gh = ground ? Math.max(1, v.pad[3] + 1) + fr : 0, g = rows2(W, H, sky), mask = rows2(W, H, 0), x, y, i;
  for (y = H - gh; y < H; y++) for (x = 0; x < W; x++) g[y][x] = ground;
  for (y = 0; y < ph; y++) for (x = 0; x < pw; x++) { var ch = src[y][v.mirror ? pw - 1 - x : x]; if (ch === '.') continue; if (v.swap && ch === v.swap[0]) ch = v.swap[1]; g[y + T][x + L] = ch; mask[y + T][x + L] = 1; }
  // decorations only where they touch neither the picture nor each other
  var d = DECO[sky], rnd = E.rng(v.seed || 1), hs = H - gh;
  function clear(x0, y0, w, h) { for (var yy = y0 - 1; yy <= y0 + h; yy++) for (var xx = x0 - 1; xx <= x0 + w; xx++) if (yy >= 0 && yy < H && xx >= 0 && xx < W && mask[yy][xx]) return false; return x0 >= fr && y0 >= fr && x0 + w <= W - fr && y0 + h <= hs - fr; }
  function put(x0, y0, shape) { if (!clear(x0, y0, shape[0].length, shape.length)) return false; shape.forEach(function (r, yy) { r.split('').forEach(function (c, xx) { if (c === '#') { g[y0 + yy][x0 + xx] = d; mask[y0 + yy][x0 + xx] = 1; } }); }); return true; }
  if (v.deco === 1) { var shapes = sky === 's' || sky === 'k' || sky === 'o' ? [['.##.', '####'], ['.#.', '###'], ['##']] : [['.#.', '###', '.#.'], ['#'], ['#']]; for (i = 0; i < 40; i++) put(Math.floor(rnd() * W), Math.floor(rnd() * hs), shapes[i < 14 ? 0 : i < 26 ? 1 : 2]); }
  if (v.deco === 2) for (y = 0; y < hs; y++) for (x = 0; x < W; x++) if ((x + y * 2) % 4 === 0 && y % 2 === 0 && clear(x, y, 1, 1)) g[y][x] = d;
  if (v.deco === 3) for (y = 0; y < hs; y++) for (x = 0; x < W; x++) if (!mask[y][x] && y % 4 >= 2) g[y][x] = d;
  if (v.deco === 4) { var cx = W / 2, cy = T + ph / 2; for (y = 0; y < hs; y++) for (x = 0; x < W; x++) if (!mask[y][x] && Math.floor((Math.atan2(y + .5 - cy, x + .5 - cx) + Math.PI) / Math.PI * 6) % 2) g[y][x] = d; }
  if (v.frame) { var f = v.fcol || 'n', f2 = v.fcol2 || 'y'; for (y = 0; y < H; y++) for (x = 0; x < W; x++) if (!x || !y || x === W - 1 || y === H - 1) g[y][x] = v.frame === 'check' ? ((x + y) % 2 ? f : f2) : v.frame === 'corners' ? ((x < 2 || x > W - 3) && (y < 2 || y > H - 3) ? f2 : f) : f; }
  return g.map(function (r) { return r.join(''); });
}
function licks(grid) { var n = {}; grid.forEach(function (r) { r.split('').forEach(function (c) { if (c === '*' || c === '!' || c === '.') return; var l = c.toLowerCase(); n[l] = (n[l] || 0) + (c === l ? 1 : 2); }); }); return n; }
function setCh(g, x, y, c) { g[y] = g[y].slice(0, x) + c + g[y].slice(x + 1); }

/* Split the licks of every colour into bellies of about avg. */
function bellies(grid, avg, rnd) {
  var n = licks(grid), out = [];
  Object.keys(n).sort().forEach(function (c) {
    var t = n[c], k = Math.max(1, Math.round(t / avg)), i; if (t / k > 40) k = Math.ceil(t / 40);
    var parts = []; for (i = 0; i < k; i++) parts.push(Math.floor(t / k)); for (i = 0; i < t - Math.floor(t / k) * k; i++) parts[i]++;
    for (i = 0; i + 1 < k; i += 2) { var m = Math.floor(rnd() * parts[i] * .45); parts[i] += m; parts[i + 1] -= m; if (parts[i] > 40 || parts[i + 1] < 2) { parts[i] -= m; parts[i + 1] += m; } }
    parts.forEach(function (v) { out.push({ c: E.COLORS.indexOf(c), n: v, q: false, z: 0, p: 0 }); });
  });
  return out;
}
/* Play the level forward with a free choice of frogs. The order in which they are sent becomes the order in the queues, so a solution exists by construction.
   noise 0 = always send a frog that can eat now, 1 = send any frog. */
function buildQueues(grid, bag, Q, noise, rnd, pads) {
  for (var attempt = 0; attempt < 12; attempt++) {
    var rest = bag.slice(), order = [], total = grid.length * grid[0].length;
    var big = rest.map(function (f) { return f; });
    var d = E.compile({ grid: grid, queues: [''], pads: pads }), s = E.init(d), ok = true;
    E.settle(d, s);
    while (rest.length) {
      if (E.freePads(d, s) < 1) { ok = false; break; }
      var good = [], i, tight = E.freePads(d, s) < 2;
      for (i = 0; i < rest.length; i++) { var m = E.matchCount(d, s, rest[i].c); if (m > 0) good.push(i); }
      var pick = (good.length && (tight || rnd() > noise)) ? good[Math.floor(rnd() * good.length)] : Math.floor(rnd() * rest.length);
      if (tight && good.length) { // prefer a frog that can finish
        var bestI = pick, bestV = -1; good.forEach(function (g) { var t = s.slice(), d2 = d; put(d2, t, rest[g]); E.settle(d2, t); var v = E.freePads(d2, t) * 1000 + t[0]; if (v > bestV) { bestV = v; bestI = g; } }); pick = bestI; }
      var f = rest.splice(pick, 1)[0]; order.push(f); put(d, s, f); E.settle(d, s);
    }
    if (!ok || s[0] < d.total) continue;
    var qs = [], sol = '', q; for (q = 0; q < Q; q++) qs.push([]);
    order.forEach(function (f, i) { var lens = qs.map(function (a) { return a.length; }), mn = Math.min.apply(null, lens), c = []; for (q = 0; q < Q; q++) if (lens[q] <= mn + (i < Q ? 0 : 1)) c.push(q); q = c[Math.floor(rnd() * c.length)]; qs[q].push(Object.assign({}, f)); sol += q; });
    return { queues: qs, sol: sol };
  }
  return null;
  function put(d, s, f) { for (var i = 0; i < s[2]; i++) if (E.padUsable(d, s, i) && s[d.oPad + i * 3] < 0) { s[d.oPad + i * 3] = f.c; s[d.oPad + i * 3 + 1] = f.n; s[d.oPad + i * 3 + 2] = -1; return; } }
}
/* Twists that change the picture. Return the new grid. bg = background letters that may be replaced */
function twistGrid(grid, tw, rnd, bg) {
  var g = grid.slice(), W = g[0].length, H = g.length, i, x, y, n;
  function pickBg(y0, y1) { for (var t = 0; t < 400; t++) { x = Math.floor(rnd() * W); y = y0 + Math.floor(rnd() * (y1 - y0)); if (bg.indexOf(g[y][x]) >= 0) return true; } return false; }
  if (tw.gold) for (i = 0; i < tw.gold; i++) if (pickBg(0, H - 1)) setCh(g, x, y, '*');
  if (tw.key && pickBg(Math.floor(H * .35), Math.floor(H * .75))) setCh(g, x, y, '!');
  if (tw.ice) { n = 0; for (i = 0; i < 200 && n < tw.ice; i++) { var w = 2 + Math.floor(rnd() * 3), h = 1 + Math.floor(rnd() * 2); x = Math.floor(rnd() * (W - w)); y = Math.floor(H * .25 + rnd() * (H * .75 - h)); for (var yy = y; yy < y + h; yy++) for (var xx = x; xx < x + w && n < tw.ice; xx++) { var c = g[yy][xx]; if (c !== '*' && c !== '!' && c === c.toLowerCase()) { setCh(g, xx, yy, c.toUpperCase()); n++; } } } }
  return g;
}
/* Twists that change the frogs. Changes queues in place. */
function twistQueues(qs, tw, rnd) {
  var i, q, k, t;
  if (tw.pair) for (i = 1; i <= tw.pair; i++) for (t = 0; t < 60; t++) { q = Math.floor(rnd() * (qs.length - 1)); k = 1 + Math.floor(rnd() * 3); var k2 = Math.max(0, k + Math.floor(rnd() * 3) - 1), a = qs[q][k], b = qs[q + 1][k2]; if (a && b && !a.p && !b.p && !a.z && !b.z && a.c !== b.c) { a.p = b.p = i; break; } }
  if (tw.sleepy) for (i = 0; i < tw.sleepy; i++) for (t = 0; t < 60; t++) { q = Math.floor(rnd() * qs.length); k = Math.floor(rnd() * Math.max(1, qs[q].length - 1)); a = qs[q][k]; if (a && !a.p && !a.z) { a.z = 2 + Math.floor(rnd() * 3); break; } }
  if (tw.mystery) { var all = []; qs.forEach(function (Q) { Q.forEach(function (f, i) { if (i > 0 && !f.p && !f.z) all.push(f); }); }); for (i = 0; i < tw.mystery && all.length; i++) all.splice(Math.floor(rnd() * all.length), 1)[0].q = true; }
}
/* Try many deals and keep the one whose difficulty is nearest to the target (0..100). o: {grid,bg,Q,avg,tw,target,tries,seed,plays} */
function makeLevel(o) {
  var rnd = E.rng(o.seed), best = null, tw = o.tw || {}, grid = twistGrid(o.grid, tw, rnd, o.bg);
  for (var t = 0; t < o.tries; t++) {
    var noise = o.target < 6 ? 0 : Math.min(1, .15 + rnd() * .85 * Math.min(1, .3 + o.target / 60)), b = buildQueues(grid, bellies(grid, o.avg * (.85 + rnd() * .3), rnd), o.Q, noise, rnd, 5 - (tw.snail ? 1 : 0)); if (!b) continue;
    twistQueues(b.queues, tw, rnd);
    var L = { grid: grid, queues: b.queues.map(function (q) { return q.map(E.frogText).join(' '); }), pads: 5 };
    if (tw.snail) L.snail = Math.round(grid.length * grid[0].length * (.25 + rnd() * .2));
    if (tw.key && grid.join('').indexOf('!') >= 0) L.lock = Math.floor(rnd() * o.Q);
    var d = E.compile(L), sol = E.solve(d, E.init(d), 2500); if (!sol) continue;
    var r = E.rate(d, o.plays || 24, o.seed + t), D = 100 * (.35 * r.random + .65 * r.casual), e = Math.abs(D - o.target);
    if (!best || e < best.e) { L.sol = sol.join(''); best = { e: e, L: L, D: D, r: r }; if (e < 2.5) break; }
  }
  return best;
}
/* Daily Picture: same for everyone on a given day number. pics = parsePictures(...) */
function daily(pics, day) {
  var rnd = E.rng(day * 7919 + 13), pic = pics[Math.floor(rnd() * pics.length)], sw = SWAPS[pic.id] || [], bg = pic.bgs[Math.floor(rnd() * pic.bgs.length)], pw = pic.rows[0].length, ph = pic.rows.length;
  var pad = Math.max(1, Math.floor((17 - pw) / 2)), v = { mirror: rnd() < .5, swap: rnd() < .4 && sw.length ? sw[Math.floor(rnd() * sw.length)] : '', bg: bg, deco: 1, frame: rnd() < .5 ? 'corners' : '', fcol: 'p', fcol2: 'y', pad: [pad, pad, 2, 1], seed: day };
  if (v.swap && v.swap[1] === bg[0]) v.swap = '';
  var grid = compose(pic, v), tws = [{ gold: 3 }, { gold: 2, ice: 10 }, { gold: 2, mystery: 5 }, { gold: 2, pair: 2 }, { gold: 2, sleepy: 2 }, { gold: 2, snail: 1 }, { gold: 3, key: 1 }], b = null, k = 0;
  while (!b) b = makeLevel({ grid: grid, bg: bg.replace('_', ''), Q: 4 + (day % 2), avg: 15, tw: k > 3 ? { gold: 2 } : tws[day % 7], target: 30, tries: 10, seed: day * 31 + 7 + k++, plays: 10 });
  b.L.title = pic.title; b.L.pic = pic.id; b.L.day = day; return b.L;
}
/* Candy Rain: one wave = a 10 wide strip with n colours. Returns {grid, queues:[[frog]...]} to be added on top of the run. */
function wave(pics, seed, waveNo) {
  var rnd = E.rng(seed + waveNo * 101), fit = pics.filter(function (p) { return p.rows[0].length <= 11 && p.rows.length <= 13; }), pic = fit[Math.floor(rnd() * fit.length)], pw = pic.rows[0].length, l = Math.floor((12 - pw) / 2), bg = pic.bgs[Math.floor(rnd() * pic.bgs.length)], g = compose(pic, { bg: bg, deco: 0, frame: '', pad: [l, 12 - pw - l, 1, 0], seed: seed + waveNo }), k = 0, b = null;
  while (!b) b = buildQueues(g, bellies(g, 11 + Math.min(6, waveNo), rnd), 4, Math.min(.75, .12 * waveNo), rnd, waveNo < 3 ? 5 : 4);
  return { grid: g, queues: b.queues, title: pic.title, pic: pic.id };
}
var G = { NAMES: NAMES, DECO: DECO, SWAPS: SWAPS, parsePictures: parsePictures, compose: compose, licks: licks, bellies: bellies, buildQueues: buildQueues, twistGrid: twistGrid, twistQueues: twistQueues, makeLevel: makeLevel, daily: daily, wave: wave };
if (typeof module !== 'undefined' && module.exports) module.exports = G; else root.Gen = G;
})(typeof window !== 'undefined' ? window : globalThis);
