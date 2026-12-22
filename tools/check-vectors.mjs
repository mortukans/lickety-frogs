// node tools/check-vectors.mjs
// Runs the prototype rules (tools/proto/engine.js + gen.js, copies of handoff/03_PLAYABLE_PROTOTYPE/src) against the
// same vector files the Swift tests read (app/GameTests/*), in the same way FrogEngineTests / FrogGeneratorTests do.
// If this passes and a Swift test fails, the Swift port is wrong. Never edit a vector.
import { createRequire } from 'module';
import { readFileSync } from 'fs';
import { dirname, join } from 'path';
import { fileURLToPath } from 'url';

const here = dirname(fileURLToPath(import.meta.url));
const require = createRequire(import.meta.url);
const E = require('./proto/engine.js');
const G = require('./proto/gen.js');
const T = join(here, '..', 'app', 'GameTests');
const json = (f) => JSON.parse(readFileSync(join(T, f), 'utf8'));

let failures = 0, checks = 0;
const same = (a, b, what) => {
  checks++;
  const x = JSON.stringify(a), y = JSON.stringify(b);
  if (x !== y) { failures++; console.log(`FAIL ${what}\n  got      ${x}\n  expected ${y}`); }
};

// ---- test-vectors.json: single moves ----
const V = json('test-vectors.json');
same(V.cases.length, 41, 'case count');
for (const c of V.cases) {
  let d = E.compile(c.level), s = E.init(d);
  E.settle(d, s);
  for (const q of c.before) { same(E.tap(d, s, q) !== null, true, `before tap ${c.name}`); E.settle(d, s); }
  same(E.dump(d, s), c.stateBefore, `before: ${c.name}`);
  if (c.move.type === 'tap') {
    const why = E.whyNot(d, s, c.move.queue);
    same(why, c.result.whyNot, `whyNot: ${c.name}`);
    if (why === 0) {
      const hops = E.tap(d, s, c.move.queue).map((h) => ({ queue: h.q, pad: h.pad }));
      same(hops, c.result.hops, `hops: ${c.name}`);
      const ticks = [];
      for (;;) { const ev = E.tick(d, s); if (!ev.length) break; if (ticks.length < 6) ticks.push(ev.map((e) => [e.pad, e.col, e.kind, e.left])); }
      same(ticks, c.result.ticks, `ticks: ${c.name}`);
    }
  } else if (c.move.type === 'bigLick') {
    const r = E.bigLick(d, s, c.move.pad);
    same(r.eaten.map((e) => [e.col, e.row, e.kind]), c.result.eaten, `bigLick: ${c.name}`);
    d = r.d; s = r.s; E.settle(d, s);
  } else if (c.move.type === 'addPad') {
    const r = E.addPad(d, s); d = r.d; s = r.s; E.settle(d, s);
  } else { failures++; console.log('unknown move', c.move.type); }
  same(E.dump(d, s), c.stateAfter, `after: ${c.name}`);
  same(E.status(d, s), c.status, `status: ${c.name}`);
}

// ---- full traces + all 300 stored solutions + belly sums ----
const levels = json('levels.json').levels;
same(levels.length, 300, 'level count');
for (const f of V.fullSolutions) {
  const d = E.compile(levels[f.level - 1]), s = E.init(d), trace = [];
  E.settle(d, s);
  for (const ch of f.solution) { const q = +ch; E.tap(d, s, q); const n = E.settle(d, s); trace.push([q, n, s[E.H.EATEN], E.padFrogs(d, s)]); }
  same(trace, f.trace, `trace level ${f.level}`);
  same(E.status(d, s), f.end, `end level ${f.level}`);
}
for (const L of levels) {
  const d = E.compile(L), s = E.init(d);
  E.settle(d, s);
  for (const ch of L.sol) { if (!E.tap(d, s, +ch)) { same('blocked', 'tap', `level ${L.id} tap`); break; } E.settle(d, s); }
  same(E.status(d, s), 'win', `level ${L.id} solution`);
  const need = new Array(12).fill(0);
  d.cells.forEach((col) => col.forEach((v) => { if (v < E.GOLD) need[v & 15] += v & E.ICE ? 2 : 1; }));
  d.queues.forEach((q) => q.forEach((fr) => { need[fr.c] -= fr.n; }));
  same(need, new Array(12).fill(0), `bellies level ${L.id}`);
}

// ---- generator-vectors.json ----
const GV = json('generator-vectors.json');
const pics = G.parsePictures(readFileSync(join(T, 'pictures.txt'), 'utf8'));
same(pics.length, GV.pictureCount, 'picture count');
const rnd = E.rng(GV.random.seed);
same(GV.random.values.map(() => rnd()), GV.random.values, 'rng');
for (const day of GV.days) {
  const L = G.daily(pics, day.day);
  same([L.title, L.grid, L.queues, L.snail ?? null, L.lock ?? null, L.sol],
       [day.title, day.grid, day.queues, day.snail ?? null, day.lock ?? null, day.solution], `day ${day.day}`);
}
for (const w of GV.waves) {
  const r = G.wave(pics, w.seed, w.number);
  same([r.title, r.grid, r.queues.map((q) => q.map(E.frogText).join(' '))], [w.title, w.grid, w.queues], `wave ${w.number}`);
}

console.log(`${checks - failures}/${checks} checks passed`);
process.exit(failures ? 1 : 0);
