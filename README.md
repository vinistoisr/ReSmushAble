# ReSmushAble

A native, offline daily word game for the **reMarkable 2** e-ink tablet, inspired by Hank Green's [Smush](https://www.hankgreen.com/smush).

Build words from nine letter tiles with limited uses, chase a rotating `x2` multiplier, hunt for the all-letters word (`x4`), and spend every use on the board for a `+50` **clean plate** bonus. Ships with **400 unique daily puzzles** (`2026-11-28` through `2028-01-01`), zero internet required, and launches directly by opening a **ReSmushAble** document in *My files*.

<p align="center">
  <img src="docs/hero.jpg" width="100%" alt="ReSmushAble running on a reMarkable 2 e-ink tablet" />
</p>

<details>
<summary>More screenshots (Gameplay, Game Over &amp; Clean-Plate Reveal, Statistics)</summary>
<p align="center">
  <img src="docs/gameplay.png" width="31%" alt="ReSmushAble gameplay screen" />
  <img src="docs/gameover.png" width="31%" alt="Game over summary and clean plate reveal" />
  <img src="docs/stats.png" width="31%" alt="Statistics and puzzle history" />
</p>
</details>

> **Compatibility:** Tested on **reMarkable 2**, software `3.30.0.115` (Qt `6.10.3`). Other reMarkable models or firmware versions are untested. This is an independent, open-source project and is not affiliated with reMarkable AS or Smush.

---

## Features

- **Native e-ink UI (Qt 6 / QML):** Crisp high-contrast black-and-white layout designed specifically for the reMarkable 2's 1404×1872 display—no browser, no cloud, no X11/Wayland overhead.
- **Launch from My files (zero idle battery drain):** Open the **ReSmushAble** PDF in your normal document library to start the game. The background watcher sleeps in `poll(..., -1)` with **0 idle CPU wakeups/sec** and only scans briefly after screen input.
- **Live score preview & tap-to-backspace:** See your word's point value and `x2` / `x4` multiplier badge before tapping Enter; tap the word box to backspace.
- **Shuffle & tiered hints:** Shuffle the 3×3 grid anytime without affecting your game. First **Hint** gives a word's length and first letter; tapping Hint again reveals the second letter and whether it hits `x2`; a third tap moves on to another word.
- **Clean-plate tracking & reveal:** Tracks remaining uses and whether an all-letters word is still possible. When a puzzle ends without a clean plate, the summary reveals one guaranteed clean-plate solution, and **View board** lets you inspect your final grid and paginated found words.
- **Replay, Archive & Statistics:** Clear and replay today's or any past puzzle (with two-tap confirmation), browse past days with `<` / `>`, and track streaks, clean plates, all-letters words found, and scores.
- **400 calibrated puzzles included:** Every puzzle uses a unique 9-letter set with 364–4,687 accepted words (median 1,136), 119–928 common words, 34–44 total letter uses, 2–9 uses per tile, and a verified clean-plate solution.

---

## How to Play

1. Tap letters in order to build words of **4+ letters**, then tap **Enter**.
2. Each letter has a limited number of uses (shown as squares under the letter). You can use a letter more than once in a single word if it has uses left.
3. Each word scores the sum of its letter values. Including the black **`x2`** tile doubles the word's score, and the `x2` moves to another tile after every word.
4. One word uses **all nine letters**—it always includes `x2` and doubles again (**`x4`**).
5. Spend every single use on the board for a **`+50` clean plate** bonus. Every daily puzzle is constructed so a clean plate is always possible.

---

## Install on reMarkable 2

### Prerequisites
- A **reMarkable 2** connected over USB (Developer Mode / SSH enabled; default address `root@10.11.99.1`).
- On your computer (macOS, Linux, or Windows Git Bash):
  - [`uv`](https://docs.astral.sh/uv/) (automatically downloads Zig as the ARM cross-compiler—no Qt SDK or Linux VM needed)
  - `node` (runs the logic test suite before deploying)
  - `ssh`, `scp`, `tar`, `curl`

### 1. Build and deploy

```sh
git clone https://github.com/vinistoisr/ReSmushAble.git
cd ReSmushAble
./deploy.sh root@10.11.99.1
```

*(If you have a `Host remarkable` entry in `~/.ssh/config`, you can just run `./deploy.sh`. Your PC's local timezone offset is automatically stored in `/home/root/wordpile/tz` so daily puzzles roll over at your local midnight; override anytime with `RESMUSHABLE_TZ=America/New_York ./deploy.sh ...`.)*

### 2. Upload the launch document (one-time)

Enable **Settings → Storage → USB web interface** on the tablet, then upload `ReSmushAble.pdf`:

```sh
curl -F "file=@ReSmushAble.pdf;type=application/pdf" http://10.11.99.1/upload
```

Open **ReSmushAble** in *My files* on your tablet to start playing (takes ~15 seconds while the notes app hands over the screen). Tap **Exit** in-game to return to your notes.

### Uninstall

```sh
ssh root@10.11.99.1 'systemctl disable --now wordpile-watcher; rm -f /etc/systemd/system/wordpile-watcher.service; systemctl daemon-reload; rm -rf /home/root/wordpile'
```

Then delete the **ReSmushAble** document in *My files*.

---

## How It Works

The reMarkable 2 doesn't have an app store or browser, so ReSmushAble works alongside the stock software without modifying any system files:

- **[launcher/launcher.c](launcher/launcher.c):** A ~4 KB C program that loads QML directly via `dlopen`/`dlsym` against the tablet's own `libQt6*.so.6` libraries (querying `qVersion()` dynamically), so no Qt headers or SDK are needed to cross-compile.
- **[launcher/watcher.c](launcher/watcher.c):** Lightweight background daemon started by systemd. When idle, it blocks in `poll(..., -1)` with **0 wakeups/sec**. After touch or pen input, it reads a single 2.3 KB scanline from `xochitl`'s framebuffer (`/proc/<pid>/mem`, read-only) to detect the 12-square marker on `ReSmushAble.pdf`.
- **[run.sh](run.sh):** Closes the launch PDF cleanly, waits until `xochitl` has been up for ≥ 30 s (preventing boot-crash loops), stops `xochitl`, launches QML full-screen on the `epaper` backend with rM2 touch rotation, and always restarts `xochitl` on exit or crash.
- **[app/](app/):** Pure JS rules ([game.js](app/game.js)), QML UI ([main.qml](app/main.qml), [Tile.qml](app/Tile.qml), [Btn.qml](app/Btn.qml)), and pre-generated daily JSON files ([app/days/](app/days/)).

### Notes & Limits
- While ReSmushAble is open, the tablet cannot sleep; the app automatically exits back to your notes after **10 minutes** of inactivity (or 2 hours max).
- **Firmware updates:** Because the reMarkable 2 uses A/B root partitions, an OS update clears `/etc/systemd/system/wordpile-watcher.service`, while leaving `/home/root/wordpile` (puzzles, binaries, `save.ini`) and the **ReSmushAble** PDF intact. To re-enable launching after an update without rebuilding, run:
  ```sh
  ssh root@10.11.99.1 'cp /home/root/wordpile/wordpile-watcher.service /etc/systemd/system/ && systemctl daemon-reload && systemctl enable --now wordpile-watcher'
  ```
  *(Or simply re-run `./deploy.sh`. Turning off Automatic updates in Settings → General → Software lets you update when you're at your computer.)*

---

## Testing & Generating More Puzzles

```sh
# Run unit tests + full clean-plate & play-through verification across all 400 puzzles
node test/logic.test.js

# Render screenshots locally on PC (uses PySide6 + bundled Noto Sans)
uv run --with PySide6 python test/render.py /tmp/shots 2026-12-01 "272,972 272,1242"

# Generate more daily puzzles (e.g. for 2028+)
uv run --with wordfreq python gen/generate.py 2028-01-02 365 app/days

# Regenerate the launch PDF
uv run --with reportlab python gen/make_doc.py ReSmushAble.pdf
```

---

## Credits & License

- **Code:** [MIT License](LICENSE).
- **Inspiration:** Inspired by Hank Green's daily word game [Smush](https://www.hankgreen.com/smush) (independent implementation and puzzle set).
- **Word data:** [ENABLE](gen/enable1.txt) word list (public domain), [LDNOOBW](gen/blocklist.txt) blocklist (CC-BY 4.0), and [`wordfreq`](https://github.com/rspeer/wordfreq) for familiarity scoring.
- **Test font:** [Noto Sans](test/fonts/NotoSans-VariableFont_wdth,wght.ttf) (SIL Open Font License 1.1, used only for PC screenshot tests; the tablet uses its built-in system font).
