// Node tests for app/game.js. Run: node test/logic.test.js
const fs = require("fs"), path = require("path"), assert = require("assert");
const src = fs.readFileSync(path.join(__dirname, "../app/game.js"), "utf8").replace(/^.pragma library$/m, "");
const m = { exports: {} }; new Function("module", src)(m); const G = m.exports;
const dir = path.join(__dirname, "../app/days");
const files = fs.readdirSync(dir).sort();
const p = JSON.parse(fs.readFileSync(path.join(dir, files[0])));
const idx = c => p.tiles.findIndex(x => x.t === c);
const type = (s, w) => { for (const c of w) assert.ok(G.tap(p, s, idx(c)), "tap " + c + " in " + w); };
const pts = w => [...w].reduce((a, c) => a + p.tiles[idx(c)].p, 0);

// A common word without the x2 letter scores plain letter points.
let s = G.newState(p);
const bonusLetter = p.tiles[s.bonus].t;
const plain = p.words.find(e => e.c && !e.w.includes(bonusLetter) && e.w !== p.key && G.buildable(p, s, e.w));
type(s, plain.w);
let draft = G.draftInfo(p, s);
assert.strictEqual(draft.word, plain.w);
assert.strictEqual(draft.pts, pts(plain.w));
assert.strictEqual(draft.mult, 1);
assert.ok(G.submit(p, s), s.message);
assert.strictEqual(s.score, pts(plain.w));
assert.notStrictEqual(p.tiles[s.bonus].t, bonusLetter, "x2 moved");

// Rejections.
s = G.newState(p); s.found.push({ w: plain.w, pts: 1 });
type(s, plain.w); assert.ok(!G.submit(p, s)); assert.match(s.message, /already/); G.clear(s);
type(s, plain.w.slice(0, 3)); assert.ok(!G.submit(p, s)); assert.match(s.message, /at least/); G.clear(s);

// Letters can repeat in a word, but never past their uses, and give feedback.
s = G.newState(p);
const i0 = 0;
for (let k = 0; k < p.tiles[i0].u; k++) assert.ok(G.tap(p, s, i0));
assert.ok(!G.tap(p, s, i0), "tapped past uses");
assert.match(s.message, /remaining uses/);
G.clear(s);
s.uses[i0] = 0;
assert.ok(!G.tap(p, s, i0), "tapped empty tile");
assert.match(s.message, /No uses left/);

// The full word: x2 for having the bonus letter, x2 for every letter.
s = G.newState(p);
assert.ok(G.allLettersPossible(p, s), "all letters possible at start");
type(s, p.key);
draft = G.draftInfo(p, s);
assert.strictEqual(draft.all, true);
assert.strictEqual(draft.mult, 4);
assert.strictEqual(draft.pts, pts(p.key) * 4);
assert.ok(G.submit(p, s), s.message);
assert.strictEqual(s.score, pts(p.key) * 4);
assert.match(s.message, /Every letter/);
assert.ok(G.foundAll(s));
assert.ok(!G.allLettersPossible(p, s), "no longer needed after finding");

// Tiered hints: Tier 1 (1st letter) -> Tier 2 (2 letters) -> cycles to next word.
s = G.newState(p);
G.hint(p, s);
const h1 = s.hintWord;
assert.strictEqual(s.hintTier, 1);
assert.ok(s.message.includes("starts with " + h1[0] + " "), "tier 1 shows 1 letter: " + s.message);
G.hint(p, s);
assert.strictEqual(s.hintWord, h1, "tier 2 stays on same word");
assert.strictEqual(s.hintTier, 2);
assert.ok(s.message.includes("starts with " + h1.slice(0, 2)), "tier 2 shows 2 letters: " + s.message);
G.hint(p, s);
assert.notStrictEqual(s.hintWord, h1, "next tap cycles to a new word");
assert.strictEqual(s.hintTier, 1);
assert.strictEqual(s.hints, 3);

// Stats & streak calculation.
const stats = G.computeStats({
    "2026-11-26": { v: 2, score: 100, found: [{ w: "TEST", pts: 10, all: false }], over: true, clean: false },
    "2026-11-27": { v: 2, score: 200, found: [{ w: "COMPUTING", pts: 64, all: true }], over: true, clean: true },
    "2026-11-28": { v: 2, score: 92, found: [{ w: "COIN", pts: 6, all: false }], over: false, clean: false }
}, "2026-11-28");
assert.strictEqual(stats.played, 3);
assert.strictEqual(stats.completed, 2);
assert.strictEqual(stats.cleanPlates, 1);
assert.strictEqual(stats.allLetters, 1);
assert.strictEqual(stats.bestScore, 200);
assert.strictEqual(stats.avgScore, 150);
assert.strictEqual(stats.streak, 3);

// Every generated day: full word accepted, max uses <= 9, clean-plate solution clears board, greedy play ends.
for (const f of files) {
    const q = JSON.parse(fs.readFileSync(path.join(dir, f)));
    assert.ok(q.tiles.every(t => t.u <= 9), f + " tile uses > 9");
    assert.ok(Array.isArray(q.sol) && q.sol[0] === q.key, f + " missing sol");
    // Playing q.sol must produce a clean plate!
    const solSt = G.newState(q);
    for (const w of q.sol) {
        for (const c of w) assert.ok(G.tap(q, solSt, q.tiles.findIndex(t => t.t === c)), f + " sol tap " + w);
        assert.ok(G.submit(q, solSt), f + " sol submit " + w + ": " + solSt.message);
    }
    assert.strictEqual(G.totalUsesLeft(solSt), 0, f + " sol did not clear board");
    assert.ok(solSt.over && solSt.clean, f + " sol did not trigger clean plate");

    const st = G.newState(q);
    assert.ok(q.words.some(w => w.w === q.key), f + " full word not accepted");
    assert.ok(G.buildable(q, st, q.key), f + " full word does not fit uses");
    assert.ok(q.words.every(e => G.buildable(q, st, e.w)), f + " has unreachable words");
    assert.strictEqual(new Set(q.tiles.map(t => t.t)).size, q.tiles.length, f + " duplicate letters");
    let guard = 0;
    while (!st.over && guard++ < 500) {
        const left = G.remainingWords(q, st);
        if (!left.length) { G.finish(q, st); break; }
        for (const c of left[0].w) G.tap(q, st, q.tiles.findIndex(t => t.t === c));
        assert.ok(G.submit(q, st), f + " " + st.message);
    }
    assert.ok(st.over, f + " never ended");
    assert.ok(st.uses.every(u => u >= 0), f + " negative uses");
}
console.log("all logic tests passed (" + files.length + " days)");
