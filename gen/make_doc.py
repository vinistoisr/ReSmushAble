"""Make ReSmushAble.pdf: the document that starts the game when opened on the tablet.

The row of squares is the marker the watcher looks for on screen (see
launcher/watcher.c: MARK, MARK_X0, MARK_STEP, MARK_Y). Keep them in sync.
Usage: python make_doc.py OUT.pdf
"""
import sys
from reportlab.pdfgen import canvas

PX = 72 / 226                      # one rM2 screen pixel in PDF points
W, H = 1404 * PX, 1872 * PX        # page = screen, so it opens at 1:1
MARK, X0, STEP, Y = "101100101001", 414, 48, 1240

c = canvas.Canvas(sys.argv[1], pagesize=(W, H))
c.setTitle("ReSmushAble"); c.setAuthor("ReSmushAble")
c.setFont("Helvetica-Bold", 48); c.drawCentredString(W / 2, H - 700 * PX, "ReSmushAble")
c.setFont("Helvetica", 16)
c.drawCentredString(W / 2, H - 820 * PX, "The game is starting. This takes about 15 seconds.")
c.drawCentredString(W / 2, H - 880 * PX, "Exit in the game brings you back to your files.")
c.setFont("Helvetica", 11)
c.drawCentredString(W / 2, H - 1340 * PX, "Please don't write on the squares: they tell the tablet to start the game.")
for k, bit in enumerate(MARK):
    if bit == "1":
        c.rect((X0 + k * STEP) * PX, H - (Y + STEP / 2) * PX, STEP * PX, STEP * PX, stroke=0, fill=1)
c.save()
