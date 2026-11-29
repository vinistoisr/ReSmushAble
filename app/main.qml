import QtQuick
import QtQuick.Window
import QtCore
import "game.js" as G

Window {
    id: win
    visible: true
    width: 1404; height: 1872
    color: "white"
    title: "ReSmushAble"

    readonly property string firstDay: "2026-11-28"
    readonly property int pageSize: 15

    property string todayDay: ""
    property string maxDay: ""
    property string currentDay: ""
    property var saves: ({})
    property var puzzle: null
    property var st: null
    property var tileOrder: [0, 1, 2, 3, 4, 5, 6, 7, 8]

    // Split revision counters so letter taps only refresh draft + tile rings,
    // without tearing down the Found Words list or writing flash storage.
    property int inputRev: 0
    property int gameRev: 0
    property int layoutRev: 0
    property int foundPage: 0

    property bool showHelp: false
    property bool showStats: false
    property bool viewingBoard: false
    property string loadError: ""

    function localDate() {
        var d = new Date()
        var m = d.getMonth() + 1, day = d.getDate()
        return d.getFullYear() + "-" + (m < 10 ? "0" : "") + m + "-" + (day < 10 ? "0" : "") + day
    }
    function readJson(url) {
        var x = new XMLHttpRequest()
        x.open("GET", url, false)
        x.send(null)
        if (!x.responseText) return null
        try { return JSON.parse(x.responseText) } catch (e) { return null }
    }
    function loadSaves() {
        var map = {}
        if (store.history) {
            try {
                var parsed = JSON.parse(store.history)
                if (parsed && typeof parsed === "object") map = parsed
            } catch (e) {
                console.log("SAVE_CORRUPT history", e)
            }
        }
        // Migrate legacy single-day save without losing today's progress.
        if (store.state) {
            try {
                var legacy = JSON.parse(store.state)
                if (legacy && legacy.v === 2 && legacy.date && !map[legacy.date]) {
                    map[legacy.date] = legacy
                }
            } catch (e) {
                console.log("SAVE_CORRUPT state", e)
            }
        }
        saves = map
    }
    function persist() {
        if (!st || !st.date) return
        var active = (st.found && st.found.length > 0) || st.over || (st.hints && st.hints > 0)
        if (active || saves[st.date]) {
            saves[st.date] = st
            try {
                store.history = JSON.stringify(saves)
                if (store.state) store.state = ""
            } catch (e) { console.log("SAVE_ERR", e) }
        }
    }
    function resetDay() {
        if (!puzzle) return
        idle.restart()
        delete saves[currentDay]
        st = G.newState(puzzle)
        st.message = "Puzzle cleared. Start fresh!"
        tileOrder = [0, 1, 2, 3, 4, 5, 6, 7, 8]
        foundPage = 0
        viewingBoard = false
        try {
            store.history = JSON.stringify(saves)
            if (store.state) store.state = ""
        } catch (e) { console.log("SAVE_ERR", e) }
        layoutRev++
        inputRev++
        gameRev++
        logState()
    }
    function logState() {
        if (!puzzle || !st) return
        console.log("STATE", JSON.stringify({score: st.score, found: st.found.length, cur: G.wordOf(puzzle, st.current), over: st.over, msg: st.message}))
    }
    function inputChanged() {
        idle.restart()
        inputRev++
        logState()
    }
    function gameChanged() {
        idle.restart()
        foundPage = 0
        inputRev++
        gameRev++
        persist()
        logState()
    }
    function shuffleTiles() {
        idle.restart()
        var arr = tileOrder.slice()
        for (var tries = 0; tries < 4; tries++) {
            for (var i = arr.length - 1; i > 0; i--) {
                var j = Math.floor(Math.random() * (i + 1))
                var tmp = arr[i]; arr[i] = arr[j]; arr[j] = tmp
            }
            var same = true
            for (var k = 0; k < arr.length; k++) if (arr[k] !== tileOrder[k]) { same = false; break }
            if (!same) break
        }
        tileOrder = arr
        layoutRev++
    }
    function loadDay(day) {
        var p = readJson(Qt.resolvedUrl("days/" + day + ".json"))
        if (!p) {
            loadError = "No puzzle found for " + day
            console.log("LOADERR", day)
            return false
        }
        persist()
        loadError = ""
        currentDay = day
        puzzle = G.indexPuzzle(p)
        var saved = saves[day]
        st = (saved && saved.date === p.date && saved.v === 2) ? saved : G.newState(p)
        tileOrder = [0, 1, 2, 3, 4, 5, 6, 7, 8]
        foundPage = 0
        viewingBoard = false
        layoutRev++
        inputRev++
        gameRev++
        console.log("READY", puzzle.date, puzzle.tiles.length, "tiles", puzzle.words.length, "words", "score", st.score, "found", st.found.length)
        return true
    }
    function stepDay(delta) {
        idle.restart()
        var next = G.shiftDate(currentDay, delta)
        if (next < firstDay || next > maxDay) return
        loadDay(next)
    }
    function quitApp() {
        persist()
        Qt.quit()
    }
    function recentDays() {
        var keys = []
        for (var k in saves) {
            var s = saves[k]
            if (s && s.v === 2 && ((s.found && s.found.length > 0) || s.over)) keys.push(k)
        }
        keys.sort().reverse()
        return keys.slice(0, 7)
    }

    // The tablet cannot sleep while the game owns the screen, so hand back to
    // the notes app after 10 minutes without a tap.
    Timer { id: idle; interval: 600000; running: true; onTriggered: { console.log("IDLE_EXIT"); quitApp() } }
    onShowHelpChanged: idle.restart()
    onShowStatsChanged: idle.restart()
    Component.onDestruction: persist()

    Settings {
        id: store
        location: Qt.resolvedUrl("save.ini")
        property string state: ""
        property string history: ""
    }

    Component.onCompleted: {
        todayDay = localDate()
        var argDay = Qt.application.arguments.length > 2 ? Qt.application.arguments[2] : todayDay
        maxDay = argDay > todayDay ? argDay : todayDay
        loadSaves()
        loadDay(argDay)
    }

    // ---------- header ----------
    Text { font.family: "Noto Sans"; x: 48; y: 26; text: "ReSmushAble"; font.pixelSize: 64; font.bold: true }
    Row {
        x: 48; y: 112; spacing: 14
        Btn {
            w: 72; h: 56; fontSize: 34; label: "<"
            active: currentDay !== "" && currentDay > firstDay
            onHit: stepDay(-1)
        }
        Text {
            font.family: "Noto Sans"
            height: 56; verticalAlignment: Text.AlignVCenter
            font.pixelSize: 32; font.bold: true; color: "#333"
            text: currentDay + (currentDay === todayDay ? "  (Today)" : "")
        }
        Btn {
            w: 72; h: 56; fontSize: 34; label: ">"
            active: currentDay !== "" && currentDay < maxDay
            onHit: stepDay(1)
        }
    }
    Text { font.family: "Noto Sans";
        anchors.right: statsBtn.left; anchors.rightMargin: 32; y: 52
        font.pixelSize: 52; font.bold: true
        text: (gameRev, st ? "Score " + st.score : "")
    }
    Btn { id: statsBtn; x: win.width - 428; y: 40; w: 180; h: 100; fontSize: 40; label: "Stats"; onHit: showStats = true }
    Btn { id: exitBtn; x: win.width - 228; y: 40; w: 180; h: 100; fontSize: 40; label: "Exit"; onHit: quitApp() }

    Rectangle { x: 48; y: 184; width: win.width - 96; height: 3; color: "black" }

    // ---------- message + current word ----------
    Text { font.family: "Noto Sans";
        x: 48; y: 198; width: win.width - 96; height: 52
        font.pixelSize: 34; horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: loadError ? loadError : (inputRev, gameRev, st ? st.message : "")
    }
    Rectangle {
        id: wordBox
        x: 48; y: 260; width: win.width - 96; height: 164
        border.width: 3; radius: 12
        readonly property var draft: (inputRev, gameRev, puzzle && st ? G.draftInfo(puzzle, st) : ({ word: "", pts: 0, mult: 1, hasBonus: false, all: false }))

        Text { font.family: "Noto Sans";
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: wordBox.draft.word.length > 0 ? -70 : 0
            font.pixelSize: wordBox.draft.word.length > 10 ? 74 : 96
            font.bold: true; font.letterSpacing: 5
            text: wordBox.draft.word
        }
        // Live score preview badge
        Rectangle {
            visible: wordBox.draft.word.length > 0
            anchors.right: parent.right; anchors.rightMargin: 24
            anchors.verticalCenter: parent.verticalCenter
            height: 76; width: draftLbl.implicitWidth + 36; radius: 12
            color: wordBox.draft.mult >= 4 ? "black" : "white"
            border.width: wordBox.draft.mult >= 2 ? 4 : 2
            border.color: wordBox.draft.mult >= 2 ? "black" : "#888"
            Text {
                id: draftLbl
                font.family: "Noto Sans"
                anchors.centerIn: parent
                font.pixelSize: 34; font.bold: true
                color: wordBox.draft.mult >= 4 ? "white" : (wordBox.draft.mult >= 2 ? "black" : "#444")
                text: "+" + wordBox.draft.pts + (wordBox.draft.mult >= 4 ? "  x4" : (wordBox.draft.mult === 2 ? "  x2" : ""))
            }
        }
        // Tap the word box to backspace the last letter
        MouseArea {
            anchors.fill: parent
            onPressed: {
                if (st && st.current.length > 0) {
                    G.undo(st)
                    inputChanged()
                }
            }
        }
    }
    Row {
        x: 48; y: 448; spacing: 24
        Btn { w: 294; label: "Undo"; onHit: { if (st && st.current.length > 0) { G.undo(st); inputChanged() } } }
        Btn { w: 294; label: "Clear"; onHit: { if (st && st.current.length > 0) { G.clear(st); inputChanged() } } }
        Btn { w: 294; label: "Shuffle"; onHit: shuffleTiles() }
        Btn {
            w: 354; label: "Enter"; dark: true
            onHit: {
                if (!puzzle || !st) return
                if (G.submit(puzzle, st)) gameChanged()
                else inputChanged()
            }
        }
    }

    // ---------- tiles ----------
    Grid {
        id: grid
        x: 72; y: 582; columns: 3; columnSpacing: 30; rowSpacing: 30
        Repeater {
            model: puzzle ? puzzle.tiles.length : 0
            Tile {
                required property int index
                readonly property int tileIdx: (layoutRev, tileOrder[index])
                tile: (layoutRev, puzzle ? puzzle.tiles[tileIdx] : null)
                bonus: (gameRev, layoutRev, st !== null && tileIdx === st.bonus)
                uses: (gameRev, layoutRev, st ? st.uses[tileIdx] : 0)
                pending: (inputRev, layoutRev, st ? G.pending(st, tileIdx) : 0)
                onHit: {
                    if (!puzzle || !st) return
                    G.tap(puzzle, st, tileIdx)
                    inputChanged()
                }
            }
        }
    }

    // ---------- found words (paginated, only updates on gameRev / foundPage) ----------
    Item {
        id: foundArea
        x: 48; y: 1390; width: win.width - 96; height: 330
        readonly property int totalFound: (gameRev, st ? st.found.length : 0)
        readonly property int totalPages: Math.max(1, Math.ceil(totalFound / pageSize))
        readonly property var pageWords: {
            var _g = gameRev, _p = foundPage
            if (!st || !st.found.length) return []
            var revList = st.found.slice().reverse()
            var start = foundPage * pageSize
            return revList.slice(start, start + pageSize)
        }

        Text { font.family: "Noto Sans";
            font.pixelSize: 34; font.bold: true
            text: (gameRev, st ? "Words found: " + st.found.length + "   ·   " + G.totalUsesLeft(st) + " uses left" : "")
        }
        Text { font.family: "Noto Sans";
            anchors.right: parent.right
            font.pixelSize: 30
            font.bold: (gameRev, st !== null && G.foundAll(st))
            color: (gameRev, puzzle && st ? (G.foundAll(st) ? "black" : (G.allLettersPossible(puzzle, st) ? "#333" : "#777")) : "#777")
            text: (gameRev, puzzle && st
                ? (G.foundAll(st) ? "All-letters word found!" : (G.allLettersPossible(puzzle, st) ? "All-letters word possible" : "All-letters word gone"))
                : "")
        }
        Flow {
            y: 54; width: parent.width; height: 210; spacing: 26; clip: true
            Repeater {
                model: foundArea.pageWords
                Text { font.family: "Noto Sans"; font.pixelSize: 34; font.bold: modelData.all; text: modelData.w.toLowerCase() + " " + modelData.pts }
            }
        }
        Row {
            visible: foundArea.totalPages > 1
            anchors.right: parent.right; anchors.bottom: parent.bottom
            spacing: 16
            Btn {
                w: 90; h: 56; fontSize: 32; label: "<"
                active: foundPage > 0
                onHit: { idle.restart(); foundPage-- }
            }
            Text {
                font.family: "Noto Sans"; height: 56; verticalAlignment: Text.AlignVCenter
                font.pixelSize: 30; color: "#333"
                text: (foundPage + 1) + " / " + foundArea.totalPages
            }
            Btn {
                w: 90; h: 56; fontSize: 32; label: ">"
                active: foundPage + 1 < foundArea.totalPages
                onHit: { idle.restart(); foundPage++ }
            }
        }
    }

    // ---------- footer ----------
    Btn { x: 48; y: 1742; w: 226; label: "Help"; onHit: showHelp = true }
    Btn {
        x: 298; y: 1742; w: 234; label: "Hint"
        visible: (gameRev, st !== null && !st.over)
        onHit: { G.hint(puzzle, st); gameChanged() }
    }
    Btn {
        id: replayBtn
        x: 556; y: 1742; w: 368
        property bool armed: false
        label: armed ? "Tap to reset" : "Replay"
        dark: armed
        active: (gameRev, inputRev, st !== null && (st.found.length > 0 || st.over || st.hints > 0 || st.current.length > 0))
        onHit: {
            if (!armed) { armed = true; disarmReplay.restart(); return }
            armed = false; resetDay()
        }
        Timer { id: disarmReplay; interval: 5000; onTriggered: parent.armed = false }
    }
    Btn {
        x: win.width - 456; y: 1742; w: 408
        property bool armed: false
        label: armed ? "Tap to confirm" : "I'm done"
        dark: armed
        visible: (gameRev, st !== null && !st.over)
        onHit: {
            if (!armed) { armed = true; disarm.restart(); return }
            armed = false; G.finish(puzzle, st); gameChanged()
        }
        Timer { id: disarm; interval: 5000; onTriggered: parent.armed = false }
    }
    Btn {
        x: win.width - 456; y: 1742; w: 408; label: "Summary"; dark: true
        visible: (gameRev, st !== null && st.over && viewingBoard)
        onHit: { idle.restart(); viewingBoard = false }
    }

    // ---------- help overlay ----------
    Rectangle {
        anchors.fill: parent; visible: showHelp; color: "white"; z: 20
        MouseArea { anchors.fill: parent }
        Column {
            x: 80; y: 90; width: win.width - 160; spacing: 30
            Text { font.family: "Noto Sans"; text: "How to play"; font.pixelSize: 68; font.bold: true }
            Repeater {
                model: [
                    "Tap letters in order to build a word, then tap Enter. Words need at least 4 letters. Tap the word box to backspace.",
                    "Each letter has limited uses (shown by squares). Using a letter twice in one word spends two uses.",
                    "The black x2 letter doubles a word's score and moves after every word. The badge in the word box previews your points.",
                    "One word uses all nine letters. It always has x2 and doubles again (x4).",
                    "Spend every use for a +50 clean plate bonus. Use Shuffle anytime to rearrange the grid.",
                    "Stuck? Tap Hint for a word's length and first letter; tap Hint again for the second letter and whether it uses x2.",
                    "Use < and > beside the date to play past puzzles, and Stats to track your streak and records.",
                    "To launch ReSmushAble from your notes, open the ReSmushAble document (or hold five fingers on the screen). Exit takes you back."
                ]
                Text { font.family: "Noto Sans"; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 38; text: "•  " + modelData }
            }
        }
        Btn { x: 80; y: 1730; w: 360; label: "Got it"; dark: true; onHit: showHelp = false }
    }

    // ---------- stats overlay ----------
    Rectangle {
        id: statsOverlay
        anchors.fill: parent; visible: showStats; color: "white"; z: 20
        readonly property var info: (gameRev, showStats ? G.computeStats(saves, todayDay) : ({ played: 0, completed: 0, cleanPlates: 0, allLetters: 0, bestScore: 0, avgScore: 0, streak: 0 }))
        readonly property var recent: (gameRev, showStats ? recentDays() : [])
        MouseArea { anchors.fill: parent }
        Column {
            x: 80; y: 100; width: win.width - 160; spacing: 36
            Text { font.family: "Noto Sans"; text: "Statistics"; font.pixelSize: 76; font.bold: true }
            Grid {
                columns: 3; columnSpacing: 28; rowSpacing: 28
                Repeater {
                    model: [
                        { label: "Streak", val: statsOverlay.info.streak + (statsOverlay.info.streak === 1 ? " day" : " days") },
                        { label: "Played / Done", val: statsOverlay.info.played + " / " + statsOverlay.info.completed },
                        { label: "Best score", val: "" + statsOverlay.info.bestScore },
                        { label: "Avg score", val: "" + statsOverlay.info.avgScore },
                        { label: "Clean plates", val: "" + statsOverlay.info.cleanPlates },
                        { label: "All-letters found", val: "" + statsOverlay.info.allLetters }
                    ]
                    Rectangle {
                        width: 396; height: 164; radius: 14
                        border.width: 3; border.color: "black"; color: "white"
                        Column {
                            anchors.centerIn: parent; spacing: 8
                            Text { font.family: "Noto Sans"; anchors.horizontalCenter: parent.horizontalCenter; font.pixelSize: 54; font.bold: true; text: modelData.val }
                            Text { font.family: "Noto Sans"; anchors.horizontalCenter: parent.horizontalCenter; font.pixelSize: 30; color: "#444"; text: modelData.label }
                        }
                    }
                }
            }
            Text { font.family: "Noto Sans"; font.pixelSize: 42; font.bold: true; text: "Recent puzzles (tap to open):" }
            Column {
                width: parent.width; spacing: 14
                Repeater {
                    model: statsOverlay.recent
                    Rectangle {
                        width: parent.width; height: 78; radius: 10
                        border.width: 2; border.color: modelData === currentDay ? "black" : "#999"
                        color: "white"
                        readonly property var rec: saves[modelData]
                        Text {
                            font.family: "Noto Sans"; anchors.left: parent.left; anchors.leftMargin: 24; anchors.verticalCenter: parent.verticalCenter
                            font.pixelSize: 34; font.bold: modelData === currentDay
                            text: modelData + (modelData === todayDay ? " (Today)" : "")
                        }
                        Text {
                            font.family: "Noto Sans"; anchors.right: parent.right; anchors.rightMargin: 24; anchors.verticalCenter: parent.verticalCenter
                            font.pixelSize: 32; color: "#333"
                            text: rec
                                ? ("Score " + rec.score + "  ·  " + rec.found.length + (rec.found.length === 1 ? " word" : " words")
                                    + (rec.clean ? "  ·  Clean" : "")
                                    + (G.foundAll(rec) ? "  ·  All-9" : "")
                                    + (rec.over ? "" : "  ·  In progress"))
                                : ""
                        }
                        MouseArea {
                            anchors.fill: parent
                            onPressed: { showStats = false; loadDay(modelData) }
                        }
                    }
                }
                Text {
                    visible: statsOverlay.recent.length === 0
                    font.family: "Noto Sans"; font.pixelSize: 34; color: "#555"
                    text: "No puzzles played yet."
                }
            }
        }
        Btn { x: 80; y: 1730; w: 360; label: "Close"; dark: true; onHit: showStats = false }
    }

    // ---------- end overlay ----------
    Rectangle {
        anchors.fill: parent; visible: (gameRev, st !== null && st.over && !viewingBoard); color: "white"; z: 10
        MouseArea { anchors.fill: parent }
        Column {
            x: 80; y: 96; width: win.width - 160; spacing: 28
            Text { font.family: "Noto Sans"; text: "Game over  ·  " + currentDay; font.pixelSize: 68; font.bold: true }
            Text { font.family: "Noto Sans"; font.pixelSize: 54; font.bold: true; text: (gameRev, st ? "Final score: " + st.score : "") }
            Text { font.family: "Noto Sans";
                font.pixelSize: 38; font.bold: true; visible: (gameRev, st !== null && st.clean === true)
                text: "Clean plate! Every letter spent: +" + G.CLEAN_BONUS
            }
            Text { font.family: "Noto Sans"; font.pixelSize: 38; text: (gameRev, puzzle && st ? "Words found: " + st.found.length + " of " + puzzle.words.length + (st.hints > 0 ? "   ·   Hints used: " + st.hints : "") : "") }
            Text { font.family: "Noto Sans"; font.pixelSize: 38; text: (gameRev, puzzle && st ? (G.foundAll(st) ? "You found the all-letters word: " : "The all-letters word was: ") + puzzle.key : "") }
            Text { font.family: "Noto Sans";
                width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 36
                visible: (gameRev, puzzle !== null && st !== null && !st.clean && !!puzzle.sol)
                text: (gameRev, puzzle && puzzle.sol ? "One clean plate: " + puzzle.sol.join(" · ").toLowerCase() : "")
            }
            Text { font.family: "Noto Sans"; font.pixelSize: 38; font.bold: true; text: "Common words you missed:" }
            Text { font.family: "Noto Sans";
                width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 36
                text: (gameRev, puzzle && st && st.over ? G.missed(puzzle, st, 24).join(", ").toLowerCase() || "None. Nice." : "")
            }
            Text {
                font.family: "Noto Sans"; font.pixelSize: 34; color: "#555"
                visible: currentDay === todayDay
                text: "A new puzzle arrives tomorrow."
            }
        }
        Row {
            x: 80; y: 1730; spacing: 24
            Btn { w: 316; label: "View board"; onHit: { idle.restart(); viewingBoard = true } }
            Btn {
                w: 344
                property bool armed: false
                label: armed ? "Tap to reset" : "Replay"
                dark: armed
                onHit: {
                    if (!armed) { armed = true; disarmEndReplay.restart(); return }
                    armed = false; resetDay()
                }
                Timer { id: disarmEndReplay; interval: 5000; onTriggered: parent.armed = false }
            }
            Btn { w: 248; label: "Stats"; onHit: showStats = true }
            Btn { w: 264; label: "Exit"; dark: true; onHit: quitApp() }
        }
    }
}
