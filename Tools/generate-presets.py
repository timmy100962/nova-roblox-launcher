"""Generate Nova's original preset assets.
Optional tools: Python 3, fonttools, Pillow, soundfile, numpy.
The generated files are included, so building Nova needs none of these packages.
"""
from pathlib import Path
import math
import numpy as np
import soundfile as sf
from PIL import Image, ImageDraw, ImageFilter
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen

ROOT = Path(__file__).resolve().parent.parent / "Resources/Presets"
for folder in ("Fonts", "Cursors", "Sounds", "Textures"):
    (ROOT / folder).mkdir(parents=True, exist_ok=True)

# Original geometric 5-by-7 letter designs.
rows = {
"A":"01110 10001 10001 11111 10001 10001 10001",
"B":"11110 10001 10001 11110 10001 10001 11110",
"C":"01111 10000 10000 10000 10000 10000 01111",
"D":"11110 10001 10001 10001 10001 10001 11110",
"E":"11111 10000 10000 11110 10000 10000 11111",
"F":"11111 10000 10000 11110 10000 10000 10000",
"G":"01111 10000 10000 10111 10001 10001 01111",
"H":"10001 10001 10001 11111 10001 10001 10001",
"I":"11111 00100 00100 00100 00100 00100 11111",
"J":"00111 00010 00010 00010 10010 10010 01100",
"K":"10001 10010 10100 11000 10100 10010 10001",
"L":"10000 10000 10000 10000 10000 10000 11111",
"M":"10001 11011 10101 10101 10001 10001 10001",
"N":"10001 11001 11001 10101 10011 10011 10001",
"O":"01110 10001 10001 10001 10001 10001 01110",
"P":"11110 10001 10001 11110 10000 10000 10000",
"Q":"01110 10001 10001 10001 10101 10010 01101",
"R":"11110 10001 10001 11110 10100 10010 10001",
"S":"01111 10000 10000 01110 00001 00001 11110",
"T":"11111 00100 00100 00100 00100 00100 00100",
"U":"10001 10001 10001 10001 10001 10001 01110",
"V":"10001 10001 10001 10001 10001 01010 00100",
"W":"10001 10001 10001 10101 10101 11011 10001",
"X":"10001 10001 01010 00100 01010 10001 10001",
"Y":"10001 10001 01010 00100 00100 00100 00100",
"Z":"11111 00001 00010 00100 01000 10000 11111",
"0":"01110 10001 10011 10101 11001 10001 01110",
"1":"00100 01100 00100 00100 00100 00100 01110",
"2":"01110 10001 00001 00010 00100 01000 11111",
"3":"11110 00001 00001 01110 00001 00001 11110",
"4":"00010 00110 01010 10010 11111 00010 00010",
"5":"11111 10000 10000 11110 00001 00001 11110",
"6":"01110 10000 10000 11110 10001 10001 01110",
"7":"11111 00001 00010 00100 01000 01000 01000",
"8":"01110 10001 10001 01110 10001 10001 01110",
"9":"01110 10001 10001 01111 00001 00001 01110",
".":"00000 00000 00000 00000 00000 00110 00110",
",":"00000 00000 00000 00000 00110 00110 00100",
"!":"00100 00100 00100 00100 00100 00000 00100",
"?":"01110 10001 00001 00010 00100 00000 00100",
"-":"00000 00000 00000 11111 00000 00000 00000",
"_":"00000 00000 00000 00000 00000 00000 11111",
":":"00000 00110 00110 00000 00110 00110 00000",
"/":"00001 00010 00010 00100 01000 01000 10000",
"'":"00100 00100 00000 00000 00000 00000 00000",
'"':"01010 01010 00000 00000 00000 00000 00000",
"(":"00010 00100 01000 01000 01000 00100 00010",
")":"01000 00100 00010 00010 00010 00100 01000",
"+":"00000 00100 00100 11111 00100 00100 00000",
"=":"00000 00000 11111 00000 11111 00000 00000",
"#":"01010 01010 11111 01010 11111 01010 01010",
}
def rectangle(p, x, y, w, h, r):
    r = min(r, w/2, h/2)
    def pt(a,b): return (round(a),round(b))
    if r <= 0:
        p.moveTo(pt(x,y)); p.lineTo(pt(x,y+h)); p.lineTo(pt(x+w,y+h)); p.lineTo(pt(x+w,y)); p.closePath(); return
    p.moveTo(pt(x+r,y))
    p.qCurveTo(pt(x,y),pt(x,y+r)); p.lineTo(pt(x,y+h-r))
    p.qCurveTo(pt(x,y+h),pt(x+r,y+h)); p.lineTo(pt(x+w-r,y+h))
    p.qCurveTo(pt(x+w,y+h),pt(x+w,y+h-r)); p.lineTo(pt(x+w,y+r))
    p.qCurveTo(pt(x+w,y),pt(x+w-r,y)); p.lineTo(pt(x+r,y)); p.closePath()
def make_font(name, cell, gap, radius, spacing):
    fb = FontBuilder(1000, isTTF=True)
    chars = list(rows.keys()) + [" "]
    chars += list("abcdefghijklmnopqrstuvwxyz")
    def glyphname(c): return "uni%04X" % ord(c)
    order = [".notdef"] + [glyphname(c) for c in chars]
    fb.setupGlyphOrder(order)
    cmap = {ord(c):glyphname(c) for c in chars}
    glyphs, metrics = {}, {}
    def draw(pattern, scale=1):
        pen = TTGlyphPen(None)
        for row, line in enumerate(pattern.split()):
            for col, v in enumerate(line):
                if v == "1":
                    size = cell-gap
                    rectangle(pen, 45+col*cell*scale, (6-row)*cell*scale+90,
                              size*scale, size*scale, radius*scale)
        return pen.glyph()
    glyphs[".notdef"] = draw(rows["?"]); metrics[".notdef"] = (int(5*cell+spacing),45)
    for c in chars:
        if c == " ":
            glyphs[glyphname(c)] = TTGlyphPen(None).glyph()
            metrics[glyphname(c)] = (int(3*cell),0)
        else:
            scale = .78 if c.islower() else 1
            glyphs[glyphname(c)] = draw(rows[c.upper()], scale)
            metrics[glyphname(c)] = (int(5*cell*scale+spacing),45)
    fb.setupCharacterMap(cmap); fb.setupGlyf(glyphs); fb.setupHorizontalMetrics(metrics)
    fb.setupHorizontalHeader(ascent=850, descent=-150)
    ps = name.replace(" ","")
    fb.setupNameTable({"familyName":name,"styleName":"Regular","uniqueFontIdentifier":ps+"-1",
                       "fullName":name,"psName":ps,"version":"Version 1.0"})
    fb.setupOS2(sTypoAscender=850,sTypoDescender=-150,usWinAscent=850,usWinDescent=150)
    fb.setupPost(); fb.setupMaxp()
    fb.save(ROOT/"Fonts"/(ps+".ttf"))
make_font("Nova Pixel Blocks", 92, 2, 0, 100)
make_font("Nova Soft Arcade", 92, 2, 23, 100)
make_font("Nova Terminal", 96, 18, 0, 80)

palettes = {
    "Violet": ((155,123,255),(65,221,232)),
    "Mint": ((63,224,174),(122,244,215)),
    "Amber": ((255,174,63),(255,218,118))
}
for name,(accent,light) in palettes.items():
    for style in ("Arrow","Pixel"):
        im=Image.new("RGBA",(64,64)); d=ImageDraw.Draw(im)
        if style=="Arrow":
            pts=[(6,4),(10,52),(23,38),(34,60),(43,55),(31,34),(52,32)]
            d.polygon(pts,fill=accent+(255,),outline=(255,255,255,255),width=3)
        else:
            pts=[(4,4),(4,48),(12,48),(12,40),(20,40),(20,32),(28,32),
                 (28,40),(36,40),(36,52),(44,52),(44,44),(36,44),(36,32),
                 (48,32),(48,24),(40,24),(40,20),(32,20),(32,16),(24,16),(24,12),(16,12),(16,8),(8,8)]
            d.polygon(pts,fill=accent+(255,),outline=(255,255,255,255),width=2)
        im.save(ROOT/"Cursors"/(name+style+".png"))

for name,(accent,light) in palettes.items():
    folder=ROOT/"Textures"/name; folder.mkdir(exist_ok=True)
    # Distinct, original geometric artwork for the client's loading background.
    im=Image.new("RGB",(648,360)); px=im.load()
    for y in range(360):
        for x in range(648):
            glow=max(0,1-math.hypot((x-500)/550,(y-60)/360))
            px[x,y]=(int(9+accent[0]*glow*.24),int(12+accent[1]*glow*.22),int(22+accent[2]*glow*.27))
    d=ImageDraw.Draw(im)
    for x in range(-360,850,32):
        d.line((x,360,x+190,0),fill=tuple(int(v*.35) for v in accent),width=1)
    for y in range(0,360,24):
        d.line((0,y,648,y),fill=tuple(int(v*.23) for v in light),width=1)
    for r in (38,57,78):
        d.ellipse((498-r,105-r,498+r,105+r),outline=accent,width=2)
    for i in range(45):
        x=(i*137+27)%648; y=(i*83+31)%360
        d.rectangle((x,y,x+2,y+2),fill=light)
    im.save(folder/"LoadingBKG.png")
    ph=Image.new("RGB",(256,256),(12,16,28)); d=ImageDraw.Draw(ph)
    for x in range(0,256,16):
        d.line((x,0,x,256),fill=tuple(int(v*.45) for v in accent))
    for y in range(0,256,16):
        d.line((0,y,256,y),fill=tuple(int(v*.45) for v in accent))
    d.polygon([(128,76),(180,128),(128,180),(76,128)],outline=light,width=4)
    ph.save(folder/"GuiImagePlaceholder.png")
    for size in (128,256,512):
        g=Image.new("RGB",(size,size),(14,18,30)); d=ImageDraw.Draw(g)
        step=size//8
        for x in range(0,size,step):
            d.line((x,0,x,size),fill=accent,width=2)
            d.line((0,x,size,x),fill=accent,width=2)
        g.save(folder/("Grid"+str(size)+".png"))

# Short, non-musical UI impact sounds synthesized from scratch.
rate=44100
rng=np.random.default_rng(42)
for name,duration,start,end,noise in [
    ("SoftPop",.24,520,130,.015),("DigitalBlip",.18,1050,390,.01),("RetroHit",.32,260,65,.08)]:
    t=np.arange(int(rate*duration))/rate
    phase=2*np.pi*(start*t+(end-start)*t*t/(2*duration))
    env=np.minimum(1,t/.006)*np.exp(-5*t/duration)*np.minimum(1,(duration-t)/.02)
    wave=(np.sin(phase)+.24*np.sin(phase*2.03)+noise*rng.standard_normal(len(t)))*env*.48
    sf.write(ROOT/"Sounds"/(name+".ogg"),wave,rate,format="OGG",subtype="VORBIS")
    sf.write(ROOT/"Sounds"/(name+".wav"),wave,rate,format="WAV",subtype="PCM_16")
print("Generated Nova preset assets in",ROOT)

# Original plastic-brick clatter: short impacts with resonant plastic modes.
duration = .72
mix = np.zeros(int(rate * duration))
for onset, strength, pitch in [(0,.85,850),(.035,.65,1100),(.078,.75,720),(.13,.52,1300),
                               (.19,.48,980),(.26,.37,1450),(.34,.26,1200),(.43,.17,1600)]:
    n = min(int(rate*.12), len(mix)-int(onset*rate))
    t = np.arange(n)/rate
    attack = np.minimum(1, t/.0007)
    click = rng.standard_normal(n)*np.exp(-t*680)*.26
    resonances = sum(np.sin(2*np.pi*pitch*r*t + rng.uniform(-.4,.4))*np.exp(-t*d)*a
                     for r,d,a in [(1,95,.55),(1.83,140,.32),(2.76,185,.2)])
    start = int(onset*rate)
    mix[start:start+n] += strength*(resonances+click)*attack
mix = mix / max(1, np.max(np.abs(mix))) * .75
sf.write(ROOT/"Sounds/BrickClatter.ogg",mix,rate,format="OGG",subtype="VORBIS")
sf.write(ROOT/"Sounds/BrickClatter.wav",mix,rate,format="WAV",subtype="PCM_16")
