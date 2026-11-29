// Wordpile game rules. Plain JS so it runs in QML (.pragma library) and in
// Node for tests. All functions take and return plain objects.
.pragma library

var MIN_LETTERS = 4;
var CLEAN_BONUS = 50;

function indexPuzzle(puzzle) {
    if (!puzzle || puzzle._idx) return puzzle;
    var idx = {}, pts = [], wmap = {}, pangrams = [];
    for (var i = 0; i < puzzle.tiles.length; i++) {
        idx[puzzle.tiles[i].t] = i;
        pts.push(puzzle.tiles[i].p);
    }
    var nTiles = puzzle.tiles.length;
    for (var k = 0; k < puzzle.words.length; k++) {
        var e = puzzle.words[k];
        wmap[e.w] = e;
        if (e.w.length >= nTiles) {
            var seen = 0, mask = 0;
            for (var j = 0; j < e.w.length; j++) {
                var ti = idx[e.w[j]];
                if (ti !== undefined) {
                    var bit = 1 << ti;
                    if (!(mask & bit)) { mask |= bit; seen++; }
                }
            }
            if (seen === nTiles) pangrams.push(e.w);
        }
    }
    puzzle._idx = idx;
    puzzle._pts = pts;
    puzzle._wmap = wmap;
    puzzle._pangrams = pangrams;
    return puzzle;
}

function newState(puzzle) {
    indexPuzzle(puzzle);
    return {
        v: 2,
        date: puzzle.date,
        uses: puzzle.tiles.map(function (t) { return t.u; }),
        bonus: puzzle.bonus,  // tile index of the x2 letter; moves after each word
        current: [],          // tile indexes tapped for the word being built
        found: [],            // {w, pts, all}
        score: 0,
        hints: 0,
        hintWord: "",
        hintTier: 0,
        hintIdx: 0,
        over: false,
        clean: false,
        message: "Tap letters to build a word, then Enter."
    };
}

function wordOf(puzzle, idxs) {
    var out = "";
    for (var k = 0; k < idxs.length; k++) out += puzzle.tiles[idxs[k]].t;
    return out;
}

// how many times tile i is in the word being built
function pending(s, i) {
    var n = 0;
    for (var k = 0; k < s.current.length; k++) if (s.current[k] === i) n++;
    return n;
}

// A letter can be used more than once in a word; each use spends one.
function canTap(puzzle, s, i) {
    return !s.over && s.uses[i] - pending(s, i) > 0;
}

function tap(puzzle, s, i) {
    if (s.over) return false;
    var rem = s.uses[i] - pending(s, i);
    if (rem <= 0) {
        var ch = puzzle.tiles[i].t;
        s.message = s.uses[i] <= 0
            ? "No uses left for " + ch + "."
            : "All remaining uses of " + ch + " are in this word.";
        return false;
    }
    s.current.push(i);
    return true;
}

function undo(s) { s.current.pop(); }
function clear(s) { s.current = []; }

function findEntry(puzzle, word) {
    indexPuzzle(puzzle);
    return puzzle._wmap[word] || null;
}

function foundSet(s) {
    var set = {};
    for (var k = 0; k < s.found.length; k++) set[s.found[k].w] = true;
    return set;
}

function alreadyFound(s, word) {
    for (var k = 0; k < s.found.length; k++) if (s.found[k].w === word) return true;
    return false;
}

function usesAll(puzzle, word) {
    indexPuzzle(puzzle);
    var n = puzzle.tiles.length;
    if (word.length < n) return false;
    var mask = 0, count = 0;
    for (var k = 0; k < word.length; k++) {
        var ti = puzzle._idx[word[k]];
        if (ti !== undefined) {
            var bit = 1 << ti;
            if (!(mask & bit)) { mask |= bit; count++; }
        }
    }
    return count === n;
}

function tileIndex(puzzle, letter) {
    indexPuzzle(puzzle);
    var i = puzzle._idx[letter];
    return i === undefined ? -1 : i;
}

// Letter points, doubled if the word has the x2 letter, doubled again if it
// uses every letter.
function points(puzzle, s, word) {
    indexPuzzle(puzzle);
    var p = 0;
    for (var k = 0; k < word.length; k++) p += puzzle._pts[puzzle._idx[word[k]]];
    if (word.indexOf(puzzle.tiles[s.bonus].t) >= 0) p *= 2;
    if (usesAll(puzzle, word)) p *= 2;
    return p;
}

// Live preview for the current draft word (does not leak dictionary validity).
function draftInfo(puzzle, s) {
    indexPuzzle(puzzle);
    if (!s || !s.current || s.current.length === 0) {
        return { word: "", pts: 0, mult: 1, hasBonus: false, all: false };
    }
    var word = wordOf(puzzle, s.current);
    var p = 0, hasBonus = false, mask = 0, distinct = 0;
    for (var k = 0; k < s.current.length; k++) {
        var ti = s.current[k];
        p += puzzle._pts[ti];
        if (ti === s.bonus) hasBonus = true;
        var bit = 1 << ti;
        if (!(mask & bit)) { mask |= bit; distinct++; }
    }
    var all = distinct === puzzle.tiles.length;
    var mult = (hasBonus ? 2 : 1) * (all ? 2 : 1);
    return { word: word, pts: p * mult, mult: mult, hasBonus: hasBonus, all: all };
}

function buildable(puzzle, s, word) {
    indexPuzzle(puzzle);
    var need = [0, 0, 0, 0, 0, 0, 0, 0, 0];
    var idx = puzzle._idx;
    for (var k = 0; k < word.length; k++) {
        var i = idx[word[k]];
        if (i === undefined) return false;
        need[i]++;
        if (need[i] > s.uses[i]) return false;
    }
    return true;
}

function totalUsesLeft(s) {
    var left = 0;
    for (var k = 0; k < s.uses.length; k++) left += s.uses[k];
    return left;
}

// Move the x2 to the next letter (in tile order) that still has uses.
function moveBonus(puzzle, s) {
    var n = puzzle.tiles.length;
    for (var k = 1; k <= n; k++) {
        var i = (s.bonus + k * 4) % n;   // step by 4 so it jumps around the grid
        if (s.uses[i] > 0) { s.bonus = i; return; }
    }
}

// Returns true if the word was accepted. Sets s.message either way.
function submit(puzzle, s) {
    if (s.over || s.current.length === 0) return false;
    indexPuzzle(puzzle);
    var word = wordOf(puzzle, s.current);
    if (word.length < MIN_LETTERS) { s.message = "Words need at least " + MIN_LETTERS + " letters."; return false; }
    if (alreadyFound(s, word)) { s.message = word + " is already on your list."; return false; }
    if (!findEntry(puzzle, word)) { s.message = word + " is not in the word list."; return false; }
    var pts = points(puzzle, s, word);
    var all = usesAll(puzzle, word);
    for (var k = 0; k < s.current.length; k++) s.uses[s.current[k]]--;
    s.found.push({ w: word, pts: pts, all: all });
    s.score += pts;
    s.current = [];
    s.hintWord = "";
    s.hintTier = 0;
    s.message = (all ? "Every letter! " : "") + word + "  +" + pts;
    moveBonus(puzzle, s);
    if (!anyLeft(puzzle, s)) finish(puzzle, s);
    return true;
}

function remainingWords(puzzle, s) {
    indexPuzzle(puzzle);
    var fset = foundSet(s);
    var out = [];
    for (var k = 0; k < puzzle.words.length; k++) {
        var e = puzzle.words[k];
        if (!fset[e.w] && buildable(puzzle, s, e.w)) out.push(e);
    }
    return out;
}

// Short-circuit check: returns true on the very first buildable unfound word.
function anyLeft(puzzle, s) {
    indexPuzzle(puzzle);
    var fset = foundSet(s);
    for (var k = 0; k < puzzle.words.length; k++) {
        var e = puzzle.words[k];
        if (!fset[e.w] && buildable(puzzle, s, e.w)) return true;
    }
    return false;
}

// True if the player hasn't found an all-letters word yet and at least one can still be built.
function allLettersPossible(puzzle, s) {
    if (!puzzle || !s || foundAll(s)) return false;
    indexPuzzle(puzzle);
    for (var i = 0; i < s.uses.length; i++) if (s.uses[i] <= 0) return false;
    var fset = foundSet(s);
    for (var k = 0; k < puzzle._pangrams.length; k++) {
        var w = puzzle._pangrams[k];
        if (!fset[w] && buildable(puzzle, s, w)) return true;
    }
    return false;
}

// Tiered hints:
//   Tier 1: length + first letter ("tap Hint again for more")
//   Tier 2: length + first two letters + whether it uses x2 ("tap again for another")
//   Next tap cycles to a different remaining word (common words preferred).
function hint(puzzle, s) {
    if (s.over) return;
    indexPuzzle(puzzle);
    var bonusCh = puzzle.tiles[s.bonus].t;

    // If we have an active Tier 1 hint word that is still playable, upgrade to Tier 2.
    if (s.hintWord && s.hintTier === 1 && !alreadyFound(s, s.hintWord) && buildable(puzzle, s, s.hintWord)) {
        var hw = s.hintWord;
        var hasX2 = hw.indexOf(bonusCh) >= 0;
        s.hintTier = 2;
        s.hints = (s.hints || 0) + 1;
        s.message = "Hint: " + hw.length + " letters, starts with " + hw.slice(0, 2)
            + (hasX2 ? " (uses x2)" : "") + ".";
        return;
    }

    var left = remainingWords(puzzle, s);
    if (!left.length) { s.message = "No words left."; return; }
    var common = [];
    for (var k = 0; k < left.length; k++) if (left[k].c) common.push(left[k]);
    var pool = common.length ? common : left;

    var idx = (s.hintIdx || 0) % pool.length;
    var pick = pool[idx];
    if (pool.length > 1 && pick.w === s.hintWord) {
        idx = (idx + 1) % pool.length;
        pick = pool[idx];
    }
    s.hintIdx = idx + 1;
    s.hintWord = pick.w;
    s.hintTier = 1;
    s.hints = (s.hints || 0) + 1;
    s.message = "Hint: " + pick.w.length + " letters, starts with " + pick.w[0] + " (tap Hint for more).";
}

function finish(puzzle, s) {
    if (s.over) return;
    s.over = true;
    s.current = [];
    if (totalUsesLeft(s) === 0) { s.clean = true; s.score += CLEAN_BONUS; }
    s.message = "Game over.";
}

function foundAll(s) {
    for (var k = 0; k < s.found.length; k++) if (s.found[k].all) return true;
    return false;
}

function missed(puzzle, s, max) {
    var fset = foundSet(s);
    var out = [];
    for (var k = 0; k < puzzle.words.length && out.length < max; k++) {
        var e = puzzle.words[k];
        if (e.c && !fset[e.w]) out.push(e.w);
    }
    return out;
}

function shiftDate(iso, deltaDays) {
    var parts = iso.split("-");
    var d = new Date(Date.UTC(parseInt(parts[0], 10), parseInt(parts[1], 10) - 1, parseInt(parts[2], 10) + deltaDays));
    return d.toISOString().slice(0, 10);
}

// Compute summary statistics from a map of { "YYYY-MM-DD": state }.
function computeStats(savesByDate, todayIso) {
    var played = 0, completed = 0, cleanPlates = 0, allLetters = 0, bestScore = 0;
    var totalScore = 0, scoreCount = 0;
    var activeDays = {};
    for (var day in savesByDate) {
        var st = savesByDate[day];
        if (!st || st.v !== 2) continue;
        var hasActivity = (st.found && st.found.length > 0) || st.over;
        if (!hasActivity) continue;
        played++;
        activeDays[day] = true;
        if (st.score > bestScore) bestScore = st.score;
        if (st.over) {
            completed++;
            totalScore += st.score;
            scoreCount++;
        }
        if (st.clean) cleanPlates++;
        if (foundAll(st)) allLetters++;
    }
    if (scoreCount === 0 && played > 0) {
        for (var d2 in activeDays) { totalScore += savesByDate[d2].score; scoreCount++; }
    }
    // Current streak: consecutive days ending today (or yesterday if today not started yet).
    var streak = 0;
    if (todayIso) {
        var cur = activeDays[todayIso] ? todayIso : shiftDate(todayIso, -1);
        while (activeDays[cur]) {
            streak++;
            cur = shiftDate(cur, -1);
        }
    }
    return {
        played: played,
        completed: completed,
        cleanPlates: cleanPlates,
        allLetters: allLetters,
        bestScore: bestScore,
        avgScore: scoreCount > 0 ? Math.round(totalScore / scoreCount) : 0,
        streak: streak
    };
}

if (typeof module !== "undefined") module.exports = {
    newState: newState, tap: tap, undo: undo, clear: clear, submit: submit,
    canTap: canTap, wordOf: wordOf, anyLeft: anyLeft, remainingWords: remainingWords,
    finish: finish, missed: missed, points: points, pending: pending, hint: hint,
    buildable: buildable, foundAll: foundAll, totalUsesLeft: totalUsesLeft,
    allLettersPossible: allLettersPossible, draftInfo: draftInfo,
    shiftDate: shiftDate, computeStats: computeStats, indexPuzzle: indexPuzzle,
    CLEAN_BONUS: CLEAN_BONUS, MIN_LETTERS: MIN_LETTERS
};
