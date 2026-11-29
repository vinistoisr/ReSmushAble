"""Render the game on the PC (offscreen) and save screenshots after taps.

Usage: python render.py OUT_DIR DATE "x,y x,y ..." [shot names after each tap: "name@k"]
Taps are screen coordinates. A screenshot is saved at start and after each tap.
"""
import faulthandler
import os
faulthandler.dump_traceback_later(45, exit=True)
import sys
import shutil
import tempfile
from pathlib import Path

os.environ["QT_QPA_PLATFORM"] = "offscreen"
os.environ["QT_QUICK_BACKEND"] = "software"
os.environ["QML_XHR_ALLOW_FILE_READ"] = "1"
os.environ.setdefault("QT_QPA_FONTDIR", str(Path(__file__).resolve().parent / "fonts"))

from PySide6.QtCore import QPointF, Qt, QTimer, QUrl
from PySide6.QtGui import QGuiApplication, QMouseEvent
from PySide6.QtQml import QQmlApplicationEngine

out = Path(sys.argv[1]); day = sys.argv[2]
taps = [tuple(map(int, t.split(","))) for t in sys.argv[3].split()] if len(sys.argv) > 3 else []
out.mkdir(parents=True, exist_ok=True)

# Work on a copy so the PC test never touches a real save file.
app_src = Path(__file__).resolve().parent.parent / "app"
work = Path(tempfile.mkdtemp()) / "app"
shutil.copytree(app_src, work)

app = QGuiApplication(["wordpile", str(work / "main.qml"), day])
engine = QQmlApplicationEngine()
engine.load(QUrl.fromLocalFile(str(work / "main.qml")))
if not engine.rootObjects():
    sys.exit("QML failed to load")
from PySide6.QtQuick import QQuickWindow
from shiboken6 import Shiboken
win = Shiboken.wrapInstance(Shiboken.getCppPointer(engine.rootObjects()[0])[0], QQuickWindow)


def press(x, y):
    for typ in (QMouseEvent.Type.MouseButtonPress, QMouseEvent.Type.MouseButtonRelease):
        ev = QMouseEvent(typ, QPointF(x, y), QPointF(x, y), Qt.MouseButton.LeftButton,
                         Qt.MouseButton.LeftButton if typ == QMouseEvent.Type.MouseButtonPress else Qt.MouseButton.NoButton,
                         Qt.KeyboardModifier.NoModifier)
        QGuiApplication.sendEvent(win, ev)


step = {"i": 0}


def tick():
    i = step["i"]
    win.grabWindow().save(str(out / f"{i:02d}.png"))
    if i < len(taps):
        press(*taps[i]); step["i"] += 1
        QTimer.singleShot(50, tick)
    else:
        app.quit()


QTimer.singleShot(300, tick)
app.exec()
print("saved", step["i"] + 1, "shots to", out)
