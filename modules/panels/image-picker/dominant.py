#!/usr/bin/python3
"""Print '<image path>\t#rrggbb' (dominant color) for each 'path\tthumbnail' row in argv[1].

Dominant = the most frequent color after a median-cut quantize, weighted toward
saturated, mid-brightness colors so a mostly-dark wallpaper reports its accent
instead of near-black. Results are cached by path + mtime + size."""
import colorsys, os, sys
from PIL import Image

cache_dir = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")), "morpher", "morpher-image-picker")
cache_file = os.path.join(cache_dir, "colors.tsv")
os.makedirs(cache_dir, exist_ok=True)

cache = {}
try:
    with open(cache_file) as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) == 3:
                cache[(parts[0], parts[1])] = parts[2]
except OSError:
    pass

def dominant(path):
    im = Image.open(path).convert("RGB")
    im.thumbnail((96, 96))
    q = im.quantize(colors=10, method=Image.Quantize.MEDIANCUT)
    pal = q.getpalette()
    best, best_score = (128, 128, 128), -1.0
    for count, idx in q.getcolors():
        r, g, b = pal[idx * 3: idx * 3 + 3]
        h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
        weight = 0.15 + s
        if v < 0.12 or (s < 0.08 and v > 0.92):
            weight *= 0.2
        score = count * weight
        if score > best_score:
            best, best_score = (r, g, b), score
    # Lift dull/dark results so the line stays visible on a dark box while
    # keeping the wallpaper's own hue.
    h, s, v = colorsys.rgb_to_hsv(best[0] / 255, best[1] / 255, best[2] / 255)
    s = min(1.0, s * 1.2)
    v = max(v, 0.6)
    r, g, b = colorsys.hsv_to_rgb(h, s, v)
    return "#%02x%02x%02x" % (round(r * 255), round(g * 255), round(b * 255))

dirty = False
for row in (sys.argv[1] if len(sys.argv) > 1 else "").splitlines():
    cols = row.split("\t")
    if not cols or not cols[0]:
        continue
    image = cols[0]
    source = cols[1] if len(cols) > 1 and cols[1] else image
    try:
        st = os.stat(image)
        sig = "%d:%d" % (st.st_mtime_ns // 1000000000, st.st_size)
        color = cache.get((image, sig))
        if not color:
            color = dominant(source)
            cache[(image, sig)] = color
            dirty = True
        print("%s\t%s" % (image, color), flush=True)
    except Exception:
        continue

if dirty:
    with open(cache_file, "w") as f:
        for (path, sig), color in cache.items():
            f.write("%s\t%s\t%s\n" % (path, sig, color))
