# Génère l'icône de LaunchWarden (engrenages) aux tailles macOS.
import math, sys, json, os
from PIL import Image, ImageDraw, ImageFilter, ImageChops

SS = 2048  # supersampling
def lerp(a, b, t): return tuple(int(a[i] + (b[i]-a[i])*t) for i in range(len(a)))

def vgrad(size, top, bottom):
    g = Image.new("RGBA", (1, size))
    for y in range(size):
        g.putpixel((0, y), lerp(top, bottom, y/(size-1)))
    return g.resize((size, size))

def gear_poly(cx, cy, r_out, r_in, teeth, rot=0.0, tip=0.42, steps=6):
    pts = []
    per = 2*math.pi/teeth
    for i in range(teeth):
        a0 = rot + i*per
        # base (r_in) -> flank -> tip (r_out) -> flank -> base
        segs = [(0.0, r_in), (0.5-tip/2-0.08, r_in), (0.5-tip/2, r_out), (0.5+tip/2, r_out), (0.5+tip/2+0.08, r_in)]
        for f, r in segs:
            a = a0 + f*per
            pts.append((cx + r*math.cos(a), cy + r*math.sin(a)))
    return pts

def gear_layer(cx, cy, r_out, r_in, teeth, hole, rot, top, bottom):
    mask = Image.new("L", (SS, SS), 0)
    d = ImageDraw.Draw(mask)
    d.polygon(gear_poly(cx, cy, r_out, r_in, teeth, rot), fill=255)
    d.ellipse([cx-r_in*0.98, cy-r_in*0.98, cx+r_in*0.98, cy+r_in*0.98], fill=255)
    d.ellipse([cx-hole, cy-hole, cx+hole, cy+hole], fill=0)
    fill = vgrad(SS, top, bottom)
    layer = Image.new("RGBA", (SS, SS), (0,0,0,0))
    layer.paste(fill, (0,0), mask)
    return layer, mask

def make():
    img = Image.new("RGBA", (SS, SS), (0,0,0,0))
    # tuile macOS : 824/1024 avec coins arrondis
    inset = int(SS*100/1024); size = SS - 2*inset; radius = int(size*0.225)
    tile_mask = Image.new("L", (SS, SS), 0)
    ImageDraw.Draw(tile_mask).rounded_rectangle([inset, inset, inset+size, inset+size], radius, fill=255)
    # ombre portée
    shadow = Image.new("RGBA", (SS, SS), (0,0,0,0))
    sm = tile_mask.filter(ImageFilter.GaussianBlur(SS*0.018))
    shadow.paste((0,0,0,110), (0, int(SS*0.012)), sm)
    img = Image.alpha_composite(img, shadow)
    bg = vgrad(SS, (52, 58, 82, 255), (18, 20, 32, 255))
    tile = Image.new("RGBA", (SS, SS), (0,0,0,0)); tile.paste(bg, (0,0), tile_mask)
    img = Image.alpha_composite(img, tile)

    # grand engrenage (argent) + petit (cyan, « actif »)
    c1 = (SS*0.44, SS*0.56); c2 = (SS*0.705, SS*0.33)
    g1, m1 = gear_layer(*c1, SS*0.255, SS*0.205, 10, SS*0.085, 0.0, (245,247,252,255), (168,176,196,255))
    g2, m2 = gear_layer(*c2, SS*0.135, SS*0.104, 8, SS*0.042, math.pi/8, (120,230,255,255), (20,140,230,255))
    for g, m in ((g1, m1), (g2, m2)):
        sh = Image.new("RGBA", (SS, SS), (0,0,0,0))
        sh.paste((0,0,0,140), (int(SS*0.006), int(SS*0.014)), m.filter(ImageFilter.GaussianBlur(SS*0.012)))
        img = Image.alpha_composite(img, sh)
        img = Image.alpha_composite(img, g)
    # point « en cours » au centre du grand engrenage
    d = ImageDraw.Draw(img)
    r = SS*0.034
    d.ellipse([c1[0]-r, c1[1]-r, c1[0]+r, c1[1]+r], fill=(74, 222, 128, 255))
    # léger reflet en haut de la tuile
    gloss = Image.new("RGBA", (SS, SS), (0,0,0,0))
    ramp = Image.new("L", (1, SS), 0)
    for y in range(SS):
        t = (y - inset) / (size*0.55)
        ramp.putpixel((0, y), int(34*max(0.0, 1-t)) if y >= inset else 0)
    gm = ImageChops.multiply(ramp.resize((SS, SS)), tile_mask)
    gloss.paste((255,255,255,255), (0,0), gm)
    img = Image.alpha_composite(img, gloss)
    return img.resize((1024, 1024), Image.LANCZOS)

out = sys.argv[1]
master = make()
master.save(os.path.join(os.path.dirname(out), "..", "..", "design", "icon-1024.png"))
images = []
for pt in (16, 32, 128, 256, 512):
    for sc in (1, 2):
        px = pt*sc
        name = f"icon_{pt}x{pt}{'@2x' if sc == 2 else ''}.png"
        master.resize((px, px), Image.LANCZOS).save(os.path.join(out, name))
        images.append({"idiom": "mac", "scale": f"{sc}x", "size": f"{pt}x{pt}", "filename": name})
json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, open(os.path.join(out, "Contents.json"), "w"), indent=2)
print("icon ok")
