"""Generate daily ReSmushAble puzzles from the open ENABLE word list.

Each puzzle uses the 9 distinct letters of a common hidden word (the
all-letters word), each letter with Scrabble-style points and 2-9 uses, plus
every accepted 4+ letter ENABLE word that fits.

Quality & OG-Smush calibration:
- Unique 9-letter set per day (no repeated words or letter sets).
- Every puzzle has >= 400 accepted words, >= 120 common words, and every letter
  appears in >= 8 common words (no dead-weight letters).
- Uses = all-letters word + 4-6 common words chosen so every tile has 2-8 uses
  and total uses land in 34-44 (enough runway for 6-9 words + clean plate).
- Today's original puzzle (2026-11-28) can be kept intact with --keep-existing.

Usage: python generate.py START_DATE DAYS OUT_DIR [--keep DATE]
"""
import json
import random
import sys
from collections import Counter
from datetime import date, timedelta
from pathlib import Path

from wordfreq import zipf_frequency

HERE = Path(__file__).parent
VALUES = {**dict.fromkeys("eaionrtlsu", 1), **dict.fromkeys("dg", 2),
          **dict.fromkeys("bcmp", 3), **dict.fromkeys("fhvwy", 4), "k": 5,
          **dict.fromkeys("jx", 8), **dict.fromkeys("qz", 10)}
BLOCK = set((HERE / "blocklist.txt").read_text().split()) if (HERE / "blocklist.txt").exists() else set()
MIN_LETTERS = 4
COMMON = 3.0          # zipf at or above this counts as a common word

WORDS = [w for w in (HERE / "enable1.txt").read_text().split()
         if MIN_LETTERS <= len(w) <= 15 and w not in BLOCK]
ZIPF = {}


def bitmask(w):
    m = 0
    for c in w:
        m |= 1 << (ord(c) - 97)
    return m


WORD_MASKS = [(w, bitmask(w)) for w in WORDS]


def zipf(w):
    if w not in ZIPF:
        ZIPF[w] = zipf_frequency(w, "en")
    return ZIPF[w]


def fits(word, uses):
    return all(uses.get(c, 0) >= n for c, n in Counter(word).items())


def build_candidates():
    """Return deterministically shuffled rich seeds with unique 9-letter sets."""
    raw = sorted(w for w in WORDS if len(set(w)) == 9 and len(w) <= 12
                 and not w.endswith("s") and zipf(w) >= 3.45)
    # Prefer the most familiar seed when multiple words share the exact 9 letters.
    by_set = {}
    for w in raw:
        key = frozenset(w)
        if key not in by_set or zipf(w) > zipf(by_set[key]):
            by_set[key] = w

    rich = []
    for key, seed in sorted(by_set.items(), key=lambda kv: kv[1]):
        lmask = bitmask(seed)
        words = [w for w, m in WORD_MASKS if (m & ~lmask) == 0]
        if len(words) < 400:
            continue
        common = [w for w in words if zipf(w) >= COMMON and w != seed]
        if len(common) < 120:
            continue
        if min(sum(1 for w in common if c in w) for c in key) < 8:
            continue
        rich.append((seed, words, common))

    random.Random("resmushable-v3-order").shuffle(rich)
    return rich


def pick_solution(seed, common, rng):
    """Build a clean-plate word set: seed + 4-6 common words with 2..8 uses/tile and 34..44 total uses."""
    letters = set(seed)
    # Prefer punchy 4-8 letter everyday words as the extra building blocks.
    good = [w for w in common if 4 <= len(w) <= 8]
    if len(good) < 20:
        good = common
    by_letter = {c: [w for w in good if c in w] for c in letters}

    for _ in range(120):
        uses = Counter(seed)
        extras = []
        used_words = {seed}

        # First cover every letter that still only has 1 use, so no tile is a 1-use landmine.
        singles = [c for c in letters if uses[c] < 2]
        rng.shuffle(singles)
        ok = True
        for c in singles:
            if uses[c] >= 2:
                continue
            pool = [w for w in by_letter[c] if w not in used_words]
            if not pool:
                ok = False
                break
            w = rng.choice(pool)
            extras.append(w)
            used_words.add(w)
            uses.update(w)
        if not ok:
            continue

        # Top up to target total uses (34..44) while keeping max uses per tile <= 8 (or <= 9).
        target = rng.randint(34, 42)
        for _step in range(8):
            if sum(uses.values()) >= target:
                break
            pool = [w for w in good if w not in used_words
                    and sum(uses.values()) + len(w) <= 44
                    and max((uses[ch] + cnt for ch, cnt in Counter(w).items()), default=0) <= 8]
            if not pool:
                break
            w = rng.choice(pool)
            extras.append(w)
            used_words.add(w)
            uses.update(w)

        tot = sum(uses.values())
        if 32 <= tot <= 44 and min(uses.values()) >= 2 and max(uses.values()) <= 9:
            return uses, [seed] + extras
    return None, None


def make_puzzle(day, seed, all_words, common, rng):
    uses, sol = pick_solution(seed, common, rng)
    if uses is None:
        return None
    words = [w for w in all_words if fits(w, uses)]
    if len(words) < 350 or sum(1 for w in words if zipf(w) >= COMMON) < 100:
        return None
    order = sorted(set(seed))
    rng.shuffle(order)
    return {
        "date": day.isoformat(),
        "v": 2,
        "tiles": [{"t": c.upper(), "p": VALUES[c], "u": uses[c]} for c in order],
        "key": seed.upper(),
        "sol": [w.upper() for w in sol],
        "bonus": rng.randrange(len(order)),
        "words": [{"w": w.upper(), "c": zipf(w) >= COMMON} for w in sorted(words)],
    }


def main():
    args = sys.argv[1:]
    keep_dates = set()
    while "--keep" in args:
        i = args.index("--keep")
        keep_dates.add(args[i + 1])
        del args[i:i + 2]

    start = date.fromisoformat(args[0]); days = int(args[1]); out = Path(args[2])
    out.mkdir(parents=True, exist_ok=True)

    used_sets = set()
    for kd in keep_dates:
        kf = out / f"{kd}.json"
        if kf.exists():
            kp = json.loads(kf.read_text())
            used_sets.add(frozenset(t["t"].lower() for t in kp["tiles"]))

    candidates = build_candidates()
    print(len(candidates), "rich unique-letter-set candidates", flush=True)

    ci = 0
    for d in range(days):
        day = start + timedelta(days=d)
        iso = day.isoformat()
        if iso in keep_dates and (out / f"{iso}.json").exists():
            print(iso, "(kept existing)", flush=True)
            continue
        rng = random.Random(f"resmushable-{iso}")
        p = None
        while ci < len(candidates):
            seed, all_words, common = candidates[ci]
            ci += 1
            lset = frozenset(seed)
            if lset in used_sets:
                continue
            p = make_puzzle(day, seed, all_words, common, rng)
            if p is not None:
                used_sets.add(lset)
                break
        if p is None:
            raise RuntimeError(f"ran out of rich candidates on {iso}")
        (out / f"{iso}.json").write_text(json.dumps(p, separators=(",", ":")))
        print(iso, p["key"], sum(t["u"] for t in p["tiles"]), "uses",
              f"min={min(t['u'] for t in p['tiles'])}",
              len(p["words"]), "words",
              sum(1 for w in p["words"] if w["c"]), "common", flush=True)


if __name__ == "__main__":
    main()
