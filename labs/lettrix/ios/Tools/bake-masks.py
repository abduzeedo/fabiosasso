"""Rasterize the original triangulated caps, preserving the holes in each glyph."""
import json
import math
import struct
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

root = Path(sys.argv[1])
style = sys.argv[2] if len(sys.argv) > 2 else "gloss"
layers = [(.045, .127, 5, .49), (.105, .175, 12, .33), (.17, .23, 8, .17)]
if style == "relief":
    layers = [(-.035 - i * .022, .043 + i * .025, 1.6 + i * .4, .062) for i in range(7)]
    layers += [(-.174, .205, 2, .13), (-.035, .046, 4, .28)]
mesh = list(struct.iter_unpack("<8f", (root / f"{style}.mesh").read_bytes()))
indices = [index for (index,) in struct.iter_unpack("<I", (root / f"{style}.indices").read_bytes())]
atlas = Image.new("RGBA", (256 * 8, 256 * 5))
normals = Image.new("RGBA", (160 * 8, 160 * 5), (128, 128, 255, 255))


def mask(faces, size, unit):
    image = Image.new("L", (size * 3, size * 3))
    draw = ImageDraw.Draw(image)
    for face in faces:
        draw.polygon([((size / 2 + (u - .5) * unit) * 3,
                       (size / 2 + (v - .5) * unit) * 3) for u, v in face], fill=255)
    return image.resize((size, size), Image.Resampling.LANCZOS)


for slot, entry in enumerate(json.loads((root / f"{style}.json").read_text())["glyphs"].values()):
    start = entry["offset"]
    vertices = [mesh[index] for index in indices[start:start + entry["count"]]]
    front = max(v[2] for v in vertices)
    faces = [[(v[6], v[7]) for v in vertices[i:i + 3]]
             for i in range(0, len(vertices), 3)
             if all(abs(v[2] - front) < .0001 for v in vertices[i:i + 3])]
    shadow = Image.new("RGBA", (256, 256))
    for dx, dy, blur, alpha in layers:
        opacity = mask([[(u + dx, v + dy) for u, v in f] for f in faces], 256, 128)
        opacity = opacity.filter(ImageFilter.GaussianBlur(blur)).point(lambda p: round(p * alpha))
        layer = Image.new("RGBA", (256, 256), (43, 25, 9, 0))
        layer.putalpha(opacity)
        shadow = Image.alpha_composite(shadow, layer)
    atlas.paste(shadow, (slot % 8 * 256, slot // 8 * 256))

    if style == "relief":
        continue
    height = mask(faces, 160, 160).filter(ImageFilter.GaussianBlur(8)).load()
    normal = Image.new("RGBA", (160, 160))
    pixels = normal.load()
    for y in range(160):
        for x in range(160):
            dx = (height[x - 1, y] - height[x + 1, y]) * .032 if 0 < x < 159 else 0
            dy = (height[x, y + 1] - height[x, y - 1]) * .032 if 0 < y < 159 else 0
            k = 127 / math.sqrt(dx * dx + dy * dy + 1)
            pixels[x, y] = round(128 + dx * k), round(128 + dy * k), round(128 + k), 255
    normals.paste(normal, (slot % 8 * 160, slot // 8 * 160))

if style == "relief":
    atlas.save(root / "relief-shadows.png")
else:
    atlas.save(root / "shadows.png")
    normals.save(root / "normals.png")
