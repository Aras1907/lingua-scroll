#!/usr/bin/env python3
"""Draws the launcher icon (play button + subtitle bars) and writes all Android mipmap sizes.
Usage: python3 -I tools/make_icon.py   (from the repo root; needs Pillow)"""
from PIL import Image, ImageDraw

S = 1024
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(img)
d.rounded_rectangle((0, 0, S, S), radius=230, fill=(15, 15, 15, 255))
d.rounded_rectangle((150, 190, 874, 640), radius=110, fill=(11, 138, 74, 255))  # screen
d.polygon([(440, 300), (440, 530), (630, 415)], fill=(255, 255, 255, 255))  # play
d.rounded_rectangle((210, 720, 814, 780), radius=30, fill=(255, 255, 255, 255))  # subtitle line 1
d.rounded_rectangle((300, 820, 560, 880), radius=30, fill=(255, 255, 255, 255))  # word ...
d.rounded_rectangle((590, 820, 724, 880), radius=30, fill=(150, 220, 170, 255))  # ... tapped word

for name, px in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
    img.resize((px, px), Image.LANCZOS).save(f"android/app/src/main/res/mipmap-{name}/ic_launcher.png")
img.save("docs/icon.png")
print("icons written")
