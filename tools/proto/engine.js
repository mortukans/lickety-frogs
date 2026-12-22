/* Lickety Frogs rules engine. Pure functions, no DOM, no timers, no randomness except where a seed is passed in.
   A Swift port can follow this file line by line. Same file runs in Node (generator, solver, tests) and in the browser.

   LEVEL (as stored in levels.json)
     grid   : rows, top row first. One character per candy.
              r red, o orange, y yellow, g green, s sky, b blue, p purple, k pink, n brown, w white, c black, a peach
              UPPERCASE = the same colour with ice (needs two licks).  '*' gold candy.  '!' key candy.
     queues : array of strings, front frog first. "r12" = red frog, belly 12.
              Suffixes: ? mystery, zN sleepy (N other frogs must hop first), &N paired with the other frog that carries &N.
     snail  : optional, number of candies that must be eaten before the snail leaves the last pad.
     lock   : optional, index of the queue that is locked until the key candy is taken.

   DEF   = compiled level, never changed by tap or tick. Boosters return a new DEF.
   STATE = one Int16Array, so copying is state.slice().                                                             */
(function (root) {
'use strict';
var COLORS = 'roygsbpknwca', GOLD = 32, KEY = 33, ICE = 16, MAXPAD = 8;
// state header
var EATEN = 0, SENT = 1, NPADS = 2, SNAIL = 3, LOCK = 4, GOLDS = 5, TAPS = 6, HDR = 8;

function parseFrog(t) {
  var m = /^([a-z])(\d+)(\?)?(?:z(\d+))?(?:&(\d+))?$/.exec(t);
  if (!m) throw new Error('bad frog ' + t);
  return { c: COLORS.indexOf(m[1]), n: +m[2], q: !!m[3], z: m[4] ? +m[4] : 0, p: m[5] ? +m[5] : 0 };
}
function frogText(f) { return COLORS[f.c] + f.n + (f.q ? '?' : '') + (f.z ? 'z' + f.z : '') + (f.p ? '&' + f.p : ''); }

/* cells[col] = array of codes from the BOTTOM up: colour 0..11, +16 when iced, 32 gold, 33 key */
function compile(L) {
  var H = L.grid.length, W = L.grid[0].length, cells = [], total = 0, x, y;
  for (x = 0; x < W; x++) {
    var col = [];
    for (y = H - 1; y >= 0; y--) {
      var ch = L.grid[y][x];
      if (ch === '.') continue;
      if (ch === '*') col.push(GOLD);
      else if (ch === '!') col.push(KEY);
      else { var lo = ch.toLowerCase(); col.push(COLORS.indexOf(lo) + (lo !== ch ? ICE : 0)); }
    }
    total += col.length; cells.push(col);
  }
  return makeDef(W, H, cells, L.queues.map(function (q) { return q ? q.split(' ').map(parseFrog) : []; }), L.pads || 5, L.snail || 0,
    L.lock === undefined || L.lock === null ? -1 : L.lock, total);
}
function makeDef(W, H, cells, queues, pads, snail, lock, total) {
  var Q = queues.length, pair = {};
  queues.forEach(function (q, qi) { q.forEach(function (f, i) { if (f.p) (pair[f.p] = pair[f.p] || []).push([qi, i]); }); });
  return { W: W, H: H, cells: cells, queues: queues, Q: Q, pads: pads, snail: snail, lock: lock, total: total, pair: pair,
    oPtr: HDR, oIce: HDR + W, oHead: HDR + 2 * W, oSleep: HDR + 2 * W + Q, oPad: HDR + 2 * W + 2 * Q, size: HDR + 2 * W + 2 * Q + MAXPAD * 3 };
}
function init(d) {
  var s = new Int16Array(d.size), i;
  s[NPADS] = d.pads; s[SNAIL] = d.snail > 0 ? 1 : 0; s[LOCK] = d.lock >= 0 ? 1 : 0;
  for (i = 0; i < MAXPAD; i++) s[d.oPad + i * 3] = -1;
  for (i = 0; i < d.Q; i++) s[d.oSleep + i] = d.queues[i].length ? d.queues[i][0].z : 0;
  wakeIfStuck(d, s);
  return s;
}
function bottom(d, s, x) { var i = s[d.oPtr + x], c = d.cells[x]; return i < c.length ? c[i] : -1; }
function front(d, s, q) { return d.queues[q][s[d.oHead + q]] || null; }
function padUsable(d, s, i) { return i < s[NPADS] && !(s[SNAIL] && i === d.pads - 1); }
function freePads(d, s) { var n = 0; for (var i = 0; i < s[NPADS]; i++) if (padUsable(d, s, i) && s[d.oPad + i * 3] < 0) n++; return n; }
function padFrogs(d, s) { var n = 0; for (var i = 0; i < s[NPADS]; i++) if (s[d.oPad + i * 3] >= 0) n++; return n; }
/* queue index of the partner of the front frog of q, or -1 when it has none, or -2 when the partner is not at the front yet */
function partner(d, s, q) {
  var f = front(d, s, q); if (!f || !f.p) return -1;
  var two = d.pair[f.p]; if (!two || two.length < 2) return -1;
  var o = two[0][0] === q ? two[1] : two[0];
  return s[d.oHead + o[0]] === o[1] ? o[0] : -2;
}
/* 0 = can hop. 1 empty queue, 2 locked queue, 3 asleep, 4 partner not ready, 5 not enough free pads */
function whyNot(d, s, q) {
  var f = front(d, s, q); if (!f) return 1;
  if (s[LOCK] && q === d.lock) return 2;
  if (s[d.oSleep + q] > 0) return 3;
  var o = partner(d, s, q);
  if (o === -2) return 4;
  if (o >= 0) { if (s[LOCK] && o === d.lock) return 2; if (s[d.oSleep + o] > 0) return 3; }
  return freePads(d, s) >= (o >= 0 ? 2 : 1) ? 0 : 5;
}
/* Sleepy frogs never end a game by themselves: if every front frog that is left sleeps, all of them wake up. */
function wakeIfStuck(d, s) {
  var any = false, q, w;
  for (q = 0; q < d.Q; q++) { w = whyNot(d, s, q); if (w === 0 || w === 5) return false; if (w === 3) any = true; }
  if (!any) return false;
  for (q = 0; q < d.Q; q++) s[d.oSleep + q] = 0;
  return true;
}
/* The front frog of queue q (and its partner) hops to the lowest free pads. Changes s. Returns the hops [{q,pad,c,n}] or null. */
function tap(d, s, q) {
  if (whyNot(d, s, q) !== 0) return null;
  var o = partner(d, s, q), list = o >= 0 ? [Math.min(q, o), Math.max(q, o)] : [q], hops = [], i, k;
  for (k = 0; k < list.length; k++) {
    var f = front(d, s, list[k]);
    for (i = 0; !(padUsable(d, s, i) && s[d.oPad + i * 3] < 0); i++) { }
    s[d.oPad + i * 3] = f.c; s[d.oPad + i * 3 + 1] = f.n; s[d.oPad + i * 3 + 2] = -1;
    hops.push({ q: list[k], pad: i, c: f.c, n: f.n });
  }
  // sleepy fronts count the hop, then the queues move up
  for (i = 0; i < d.Q; i++) if (list.indexOf(i) < 0 && s[d.oSleep + i] > 0) s[d.oSleep + i] = Math.max(0, s[d.oSleep + i] - list.length);
  for (k = 0; k < list.length; k++) { s[d.oHead + list[k]]++; var g = front(d, s, list[k]); s[d.oSleep + list[k]] = g ? g.z : 0; }
  s[SENT] += list.length; s[TAPS]++;
  wakeIfStuck(d, s);
  return hops;
}
/* One lick for every frog that can lick, in pad order. A frog sweeps: it takes the next matching column to the right of its
   last lick and wraps round. No column is licked twice in one tick. A frog without a match takes a gold or key candy for free.
   Changes s. Returns [{pad,col,code,kind:'eat'|'ice'|'gold'|'key',left}], empty when nothing can happen.
   ev.left === 0 on 'eat'/'ice' means the frog is full and has left the pad. ev.snailLeft is set on the array. */
function tick(d, s) {
  var ev = [], used = 0, i, k, x, code, W = d.W;
  for (i = 0; i < s[NPADS]; i++) {
    var p = d.oPad + i * 3, c = s[p]; if (c < 0) continue;
    var start = s[p + 2] + 1, hit = -1, free = -1;
    for (k = 0; k < W; k++) {
      x = (start + k) % W; if (used & (1 << x)) continue;
      code = bottom(d, s, x); if (code < 0) continue;
      if (code >= GOLD) { if (free < 0) free = x; } else if ((code & 15) === c) { hit = x; break; }
    }
    if (hit < 0) hit = free;
    if (hit < 0) continue;
    used |= 1 << hit; s[p + 2] = hit; code = bottom(d, s, hit);
    if (code >= GOLD) {
      s[d.oPtr + hit]++; s[EATEN]++; if (code === GOLD) s[GOLDS]++; else s[LOCK] = 0;
      ev.push({ pad: i, col: hit, code: code, kind: code === GOLD ? 'gold' : 'key', left: s[p + 1] });
    } else {
      var left = --s[p + 1];
      if ((code & ICE) && !s[d.oIce + hit]) { s[d.oIce + hit] = 1; ev.push({ pad: i, col: hit, code: code, kind: 'ice', left: left }); }
      else { s[d.oPtr + hit]++; s[d.oIce + hit] = 0; s[EATEN]++; ev.push({ pad: i, col: hit, code: code, kind: 'eat', left: left }); }
      if (left === 0) s[p] = -1;
    }
  }
  if (!ev.length && queuesEmpty(d, s) && padFrogs(d, s) === 0)      // nobody left outside the locked queue: gold and key candies pop by themselves
    for (x = 0; x < W; x++) { code = bottom(d, s, x); if (code >= GOLD) { s[d.oPtr + x]++; s[EATEN]++; if (code === GOLD) s[GOLDS]++; else s[LOCK] = 0; ev.push({ pad: -1, col: x, code: code, kind: code === GOLD ? 'gold' : 'key', left: 0 }); } }
  if (s[SNAIL] && s[EATEN] >= d.snail) { s[SNAIL] = 0; ev.snailLeft = true; }
  if (ev.length) wakeIfStuck(d, s);
  return ev;
}
function queuesEmpty(d, s) { for (var q = 0; q < d.Q; q++) if (front(d, s, q) && !(s[LOCK] && q === d.lock)) return false; return true; }
function settle(d, s) { var n = 0; while (tick(d, s).length) n++; return n; }
function isSettled(d, s) { return tick(d, s.slice()).length === 0; }
function moves(d, s) {
  var m = []; for (var q = 0; q < d.Q; q++) if (whyNot(d, s, q) === 0) { var o = partner(d, s, q); if (o < 0 || o > q) m.push(q); }
  return m;
}
/* call on a settled state */
function status(d, s) { return s[EATEN] >= d.total ? 'win' : moves(d, s).length ? 'play' : 'lose'; }

/* ---------- boosters: each returns {d, s} (new objects) or null ---------- */
function rebase(d, s, cells, queues) {   // fold progress into a fresh DEF so that cells and queues can be edited
  var nc = cells || d.cells.map(function (c, x) { return c.slice(s[d.oPtr + x]); }), nq = queues || d.queues.map(function (q, i) { return q.slice(s[d.oHead + i]); });
  var nd = makeDef(d.W, d.H, nc, nq, d.pads, d.snail, d.lock, d.total), ns = new Int16Array(nd.size), i;
  for (i = 0; i < HDR; i++) ns[i] = s[i];
  for (i = 0; i < d.W; i++) ns[nd.oIce + i] = s[d.oIce + i];
  for (i = 0; i < d.Q; i++) ns[nd.oSleep + i] = s[d.oSleep + i];
  for (i = 0; i < MAXPAD * 3; i++) ns[nd.oPad + i] = s[d.oPad + i];
  return { d: nd, s: ns };
}
function addPad(d, s) { if (s[NPADS] >= 7) return null; s = s.slice(); s[NPADS]++; wakeIfStuck(d, s); return { d: d, s: s }; }
/* Big Lick: the frog on this pad reaches ANY candy of its colour, lowest rows first, left to right, until it is full.
   Iced candy costs two licks as always. Returns also eaten:[{col,row,code,kind}] in lick order (row counted from the bottom of the column before the booster). */
function bigLick(d, s, pad) {
  var r = rebase(d, s), nd = r.d, ns = r.s, p = nd.oPad + pad * 3, c = ns[p], eaten = [], row, x; if (c < 0) return null;
  var gone = nd.cells.map(function () { return {}; });
  var top = 0; nd.cells.forEach(function (c) { top = Math.max(top, c.length); });
  for (row = 0; row < top && ns[p + 1] > 0; row++) for (x = 0; x < d.W && ns[p + 1] > 0; x++) {
    var code = nd.cells[x][row]; if (code === undefined || code >= GOLD || (code & 15) !== c) continue;
    var iced = (code & ICE) && !(row === 0 && ns[nd.oIce + x]);
    if (iced) { ns[p + 1]--; eaten.push({ col: x, row: row, code: code, kind: 'ice' }); if (!ns[p + 1]) { nd.cells[x][row] = code & 15; break; } }
    ns[p + 1]--; gone[x][row] = 1; ns[EATEN]++; eaten.push({ col: x, row: row, code: code, kind: 'eat' });
  }
  nd.cells = nd.cells.map(function (col, x) { if (gone[x][0]) ns[nd.oIce + x] = 0; return col.filter(function (_, i) { return !gone[x][i]; }); });
  if (ns[p + 1] <= 0) ns[p] = -1;
  if (ns[SNAIL] && ns[EATEN] >= nd.snail) ns[SNAIL] = 0;
  wakeIfStuck(nd, ns);
  return { d: nd, s: ns, eaten: eaten };
}
/* Shuffle: plain frogs swap places among all queue slots. Paired and sleepy frogs keep their place. The new order is always solvable when one is found in 60 tries. */
function shuffle(d, s, seed) {
  var rnd = rng(seed), best = null, first = null;
  for (var t = 0; t < 60; t++) {
    var r = rebase(d, s), slots = [], bag = [], q, i;
    r.d.queues.forEach(function (Q, qi) { Q.forEach(function (f, i) { if (!f.p && !f.z) { slots.push([qi, i]); bag.push(f); } }); });
    if (bag.length < 2) return null;
    for (i = bag.length - 1; i > 0; i--) { q = Math.floor(rnd() * (i + 1)); var tmp = bag[i]; bag[i] = bag[q]; bag[q] = tmp; }
    var nq = r.d.queues.map(function (Q) { return Q.slice(); }); slots.forEach(function (S, i) { nq[S[0]][S[1]] = bag[i]; });
    r = rebase(r.d, r.s, null, nq); wakeIfStuck(r.d, r.s); if (!first) first = r;
    if (solve(r.d, r.s, 1500)) { best = r; break; }
  }
  return best || first;
}
/* ---------- random, hash ---------- */
function rng(seed) { var a = seed >>> 0; return function () { a = (a + 0x6D2B79F5) >>> 0; var t = a; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; }; }
function hash(s) { var a = 2166136261, b = 5381; for (var i = 0; i < s.length; i++) { if (i === TAPS) continue; a = Math.imul(a ^ s[i], 16777619); b = (Math.imul(b, 33) + s[i]) | 0; } return (a >>> 0) * 2097152 + ((b >>> 0) & 2097151); }

/* ---------- solver: depth first over settled states, best looking move first, with a seen-set ----------
   Returns the list of queue taps, or null when none was found within maxNodes (solve.exhausted tells which). */
function matchCount(d, s, c) { var n = 0; for (var x = 0; x < d.W; x++) { var v = bottom(d, s, x); if (v >= 0 && v < GOLD && (v & 15) === c) n++; } return n; }
function solve(d, s0, maxNodes) {
  maxNodes = maxNodes || 40000; var seen = new Set(), nodes = 0, path = [];
  s0 = s0.slice(); settle(d, s0);
  function go(s) {
    if (s[EATEN] >= d.total) return true;
    var h = hash(s); if (seen.has(h)) return false; seen.add(h);
    if (++nodes > maxNodes) return false;
    var ms = moves(d, s), next = [];
    for (var i = 0; i < ms.length; i++) { var t = s.slice(); tap(d, t, ms[i]); settle(d, t); next.push([ms[i], t, freePads(d, t) * 1000 + t[EATEN] - s[EATEN]]); }
    next.sort(function (a, b) { return b[2] - a[2]; });
    for (i = 0; i < next.length; i++) { path.push(next[i][0]); if (go(next[i][1])) return true; path.pop(); if (nodes > maxNodes) return false; }
    return false;
  }
  var ok = go(s0); solve.nodes = nodes; solve.exhausted = nodes <= maxNodes;
  return ok ? path.slice() : null;
}
/* ---------- models of a player, for the difficulty number ---------- */
function playOut(d, rnd, careful) {
  var s = init(d), peak = 0;
  for (;;) {
    settle(d, s); if (s[EATEN] >= d.total) return { win: true, peak: peak };
    var ms = moves(d, s); if (!ms.length) return { win: false, peak: peak, done: s[EATEN] / d.total };
    var q = ms[Math.floor(rnd() * ms.length)];
    if (careful) { var bs = -1; ms.forEach(function (m) { var f = front(d, s, m), v = f.q ? 0 : Math.min(f.n, matchCount(d, s, f.c)) + rnd() * 1.5; if (v > bs) { bs = v; q = m; } }); }
    tap(d, s, q); var u = padFrogs(d, s); if (u > peak) peak = u;
  }
}
function rate(d, n, seed) {
  var rnd = rng(seed || 7), a = 0, b = 0, i; for (i = 0; i < n; i++) { if (!playOut(d, rnd, false).win) a++; if (!playOut(d, rnd, true).win) b++; }
  return { random: a / n, casual: b / n };
}
/* fewest pads a found solution needs at its busiest moment */
function padsNeeded(d, path) { var s = init(d), m = 0; settle(d, s); path.forEach(function (q) { tap(d, s, q); m = Math.max(m, padFrogs(d, s)); settle(d, s); }); return m; }

/* readable form of a state, used by the test vectors */
function dump(d, s) {
  var c = function (v) { return v === GOLD ? '*' : v === KEY ? '!' : (v & ICE) ? COLORS[v & 15].toUpperCase() : COLORS[v]; };
  var o = { cols: d.cells.map(function (col, x) { return col.slice(s[d.oPtr + x]).map(c).join(''); }), cracked: [], pads: [], queues: d.queues.map(function (q, i) { return q.slice(s[d.oHead + i]).map(frogText).join(' '); }),
    sleep: Array.from(s.slice(d.oSleep, d.oSleep + d.Q)), eaten: s[EATEN], sent: s[SENT], gold: s[GOLDS], snail: s[SNAIL], locked: s[LOCK] };
  for (var x = 0; x < d.W; x++) if (s[d.oIce + x]) o.cracked.push(x);
  for (var i = 0; i < s[NPADS]; i++) { var p = d.oPad + i * 3; o.pads.push(s[p] < 0 ? (padUsable(d, s, i) ? '' : 'snail') : COLORS[s[p]] + s[p + 1]); }
  return o;
}
var E = { COLORS: COLORS, GOLD: GOLD, KEY: KEY, ICE: ICE, H: { EATEN: EATEN, SENT: SENT, NPADS: NPADS, SNAIL: SNAIL, LOCK: LOCK, GOLDS: GOLDS, TAPS: TAPS },
  parseFrog: parseFrog, frogText: frogText, compile: compile, makeDef: makeDef, init: init, bottom: bottom, front: front, freePads: freePads, padFrogs: padFrogs, padUsable: padUsable, partner: partner,
  whyNot: whyNot, tap: tap, tick: tick, settle: settle, isSettled: isSettled, moves: moves, status: status, rebase: rebase, addPad: addPad, bigLick: bigLick, shuffle: shuffle,
  rng: rng, hash: hash, solve: solve, matchCount: matchCount, playOut: playOut, rate: rate, padsNeeded: padsNeeded, dump: dump };
if (typeof module !== 'undefined' && module.exports) module.exports = E; else root.Engine = E;
})(typeof window !== 'undefined' ? window : globalThis);
