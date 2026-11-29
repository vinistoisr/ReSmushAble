#!/bin/sh
# Screenshot of the notes app (xochitl) over USB, saved as PNG.  Usage: test/shot.sh OUT.png
# Reads xochitl's framebuffer from memory (the mapping right after /dev/fb0, BGRA, +8 bytes).
export MSYS_NO_PATHCONV=1
OUT="$1"
ssh remarkable 'P=$(pidof xochitl); A=$(grep -A1 /dev/fb0 /proc/$P/maps | tail -n 1 | cut -d- -f1); dd if=/proc/$P/mem bs=4096 skip=$((0x$A/4096)) count=2600 2>/dev/null | gzip -1' \
 | uv run --with pillow python -c "
import gzip,sys
from PIL import Image
d=gzip.decompress(sys.stdin.buffer.read())[8:]
Image.frombytes('RGBA',(1404,1872),d[:1404*1872*4],'raw','BGRA').convert('L').resize((702,936)).save(sys.argv[1])" "$OUT"
