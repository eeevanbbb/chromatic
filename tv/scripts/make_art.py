"""Draws the layered app icon and top shelf images into the asset catalog. Needs Pillow."""
import json, math, os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT = os.path.join(os.path.dirname(__file__), '..', 'Chromatic', 'Assets.xcassets')
INFO = {'author': 'xcode', 'version': 1}
# x, y from the centre and width, in units of icon height; angle; color; layer
BRICKS = [(-.36, -.20, .36, 24, '#ff4d5e', 'Middle'), (.33, -.17, .37, -17, '#ffd23f', 'Middle'), (-.14, .06, .37, -8, '#34dca0', 'Front'),
          (.42, .20, .37, 32, '#3fa9ff', 'Front'), (-.40, .29, .36, -4, '#a968ff', 'Front')]

def write(path, data):
    os.makedirs(path, exist_ok=True)
    json.dump({**data, 'info': INFO}, open(os.path.join(path, 'Contents.json'), 'w'), indent=2)

def brick(img, cx, cy, w, ang, color, glow):
    s = 3; h = w * .47; pad = w
    t = Image.new('RGBA', (int((w + pad) * s), int((w + pad) * s)), color + '00')
    c = t.width / 2
    ImageDraw.Draw(t).rounded_rectangle([c - w * s / 2, c - h * s / 2, c + w * s / 2, c + h * s / 2], radius=w * s * .08, fill=color)
    t = t.rotate(ang, Image.BICUBIC).resize((int(w + pad),) * 2, Image.LANCZOS)
    at = (int(cx - t.width / 2), int(cy - t.height / 2))
    if glow:
        g = t.filter(ImageFilter.GaussianBlur(w * .16)); g.putalpha(g.getchannel('A').point(lambda a: a * 45 // 100)); img.alpha_composite(g, at) if min(at) >= 0 else img.paste(g, at, g)
    else: img.paste(t, at, t)

def layer(name, W, H):
    if name == 'Back':
        img = Image.new('RGBA', (W, H), 'black')
        for x, y, w, a, c, _ in BRICKS: brick(img, W / 2 + x * H, H / 2 + y * H, w * H, a, c, True)
        return img.convert('RGB')
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    for x, y, w, a, c, l in BRICKS:
        if l == name: brick(img, W / 2 + x * H, H / 2 + y * H, w * H, a, c, False)
    return img

def imageset(path, make, W, H, scales):
    os.makedirs(path, exist_ok=True); images = []
    for s in scales:
        f = f'{s}x.png'; make(W * s, H * s).save(os.path.join(path, f)); images.append({'filename': f, 'idiom': 'tv', 'scale': f'{s}x'})
    write(path, {'images': images})

def stack(path, W, H, scales):
    names = ['Front', 'Middle', 'Back']
    write(path, {'layers': [{'filename': n + '.imagestacklayer'} for n in names]})
    for n in names:
        p = os.path.join(path, n + '.imagestacklayer'); write(p, {})
        imageset(os.path.join(p, 'Content.imageset'), lambda w, h, n=n: layer(n, w, h), W, H, scales)

def shelf(W, H):
    img = Image.new('RGBA', (W, H), 'black')
    for glow in (True, False):
        for i, (x, y, w, a, c, _) in enumerate(BRICKS):
            side = -1 if i % 2 == 0 else 1
            brick(img, W / 2 + side * W * (.33 + .03 * (i % 3)) , H * (.2 + .15 * i), H * .24, a, c, glow)
    font = ImageFont.truetype('/System/Library/Fonts/Avenir Next.ttc', int(H * .24), index=5)
    ImageDraw.Draw(img).text((W / 2, H / 2), 'Chromatic', font=font, fill='white', anchor='mm')
    return img.convert('RGB')

write(OUT, {})
write(os.path.join(OUT, 'Black.colorset'), {'colors': [{'idiom': 'universal', 'color': {'color-space': 'srgb', 'components': {'red': '0', 'green': '0', 'blue': '0', 'alpha': '1'}}}]})
B = os.path.join(OUT, 'Brand.brandassets')
write(B, {'assets': [
    {'filename': 'Store.imagestack', 'idiom': 'tv', 'role': 'primary-app-icon', 'size': '1280x768'},
    {'filename': 'Icon.imagestack', 'idiom': 'tv', 'role': 'primary-app-icon', 'size': '400x240'},
    {'filename': 'ShelfWide.imageset', 'idiom': 'tv', 'role': 'top-shelf-image-wide', 'size': '2320x720'},
    {'filename': 'Shelf.imageset', 'idiom': 'tv', 'role': 'top-shelf-image', 'size': '1920x720'}]})
stack(os.path.join(B, 'Store.imagestack'), 1280, 768, [1])
stack(os.path.join(B, 'Icon.imagestack'), 400, 240, [1, 2])
imageset(os.path.join(B, 'ShelfWide.imageset'), shelf, 2320, 720, [1, 2])
imageset(os.path.join(B, 'Shelf.imageset'), shelf, 1920, 720, [1, 2])
