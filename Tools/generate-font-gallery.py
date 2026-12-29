"""Generate original Nova display fonts. Requires fonttools."""
from pathlib import Path
import ast, math
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen

root = Path(__file__).resolve().parent.parent
tree = ast.parse((root / "Tools/generate-presets.py").read_text())
rows = next(ast.literal_eval(n.value) for n in tree.body if isinstance(n, ast.Assign)
            and any(isinstance(t, ast.Name) and t.id == "rows" for t in n.targets))
rows.update({
    "$":"00100 01111 10100 01110 00101 11110 00100",
    "%":"11001 11010 00100 00100 01000 10110 00110",
    "&":"01100 10010 10100 01000 10101 10010 01101",
    "@":"01110 10001 10111 10101 10111 10000 01110",
    "*":"00000 10101 01110 11111 01110 10101 00000",
    "+":"00000 00100 00100 11111 00100 00100 00000",
    "!":"00100 00100 00100 00100 00100 00000 00100",
    "[":"01110 01000 01000 01000 01000 01000 01110",
    "]":"01110 00010 00010 00010 00010 00010 01110",
    " ":"00000 00000 00000 00000 00000 00000 00000"
})
# Name, cell shape, horizontal scale, spacing, shear
styles = [
 ("Dot Matrix","dot",1.0,80,0), ("Micro Dots","micro",1.0,75,0),
 ("Ring Dot","ring",1.0,80,0), ("Diamond Pixel","diamond",1.0,75,0),
 ("Hex Pixel","hex",1.0,75,0), ("Soft Tile","round",1.0,85,0),
 ("Scanline","scan",1.0,75,0), ("Stencil Cut","stencil",1.0,75,0),
 ("Circuit Trace","circuit",1.0,75,0), ("Cross Pixel","cross",1.0,75,0),
 ("Outline Tile","outline",1.0,75,0), ("Double Tile","double",1.0,75,0),
 ("Slant Block","square",1.0,85,0.22), ("Wide Block","square",1.32,95,0),
 ("Narrow Block","square",0.72,65,0), ("Bar Code","bars",1.0,75,0),
 ("Brick Pixel","brick",1.0,75,0), ("Star Pixel","star",1.0,75,0),
 ("Neon Slash","slash",1.0,75,0), ("Corner Pixel","corner",1.0,75,0),
 ("Triangle Tile","triangle",1.0,75,0), ("Octagon Pixel","octagon",1.0,75,0),
 ("Split Horizontal","splitH",1.0,75,0), ("Split Vertical","splitV",1.0,75,0),
 ("Checker Tile","checker",1.0,75,0), ("Fine Grid","fine",1.0,75,0),
 ("Wire Matrix","wire",1.0,75,0), ("Signal Dot","signal",1.12,75,0),
 ("Double Slash","dslash",1.0,75,0), ("Arrow Pixel","arrow",1.0,75,0),
 ("Wave Tile","wave",1.0,75,0), ("Diamond Ring","dring",1.0,75,0),
 ("Half Tone","halftone",1.0,75,0), ("Square Ring","sring",1.0,75,0),
 ("Step Pixel","step",1.0,75,0), ("Line Matrix","line",1.0,75,0)
]
out = root / "Resources/Presets/Fonts"
out.mkdir(parents=True, exist_ok=True)

for name, shape, sx, spacing, shear in styles:
    def glyph(pattern, small=False):
        pen = TTGlyphPen(None)
        scale = .78 if small else 1
        def pt(x,y):
            return (round(40 + (x*sx + shear*y)*scale), round(75 + y*scale))
        def poly(points, reverse=False):
            if reverse: points = list(reversed(points))
            pen.moveTo(pt(*points[0]))
            for p in points[1:]: pen.lineTo(pt(*p))
            pen.closePath()
        def rect(x,y,w,h,reverse=False):
            poly([(x,y),(x,y+h),(x+w,y+h),(x+w,y)],reverse)
        def ellipse(cx,cy,rx,ry,reverse=False):
            poly([(cx+rx*math.cos(-2*math.pi*i/12),cy+ry*math.sin(-2*math.pi*i/12))
                  for i in range(12)],reverse)
        grid = pattern.split()
        for r,line in enumerate(grid):
            for c,v in enumerate(line):
                if v != "1": continue
                x,y = c*100,(6-r)*100
                if shape == "dot": ellipse(x+50,y+50,40,40)
                elif shape == "micro": ellipse(x+50,y+50,27,27)
                elif shape == "ring":
                    ellipse(x+50,y+50,42,42); ellipse(x+50,y+50,21,21,True)
                elif shape == "diamond": poly([(x+50,y+4),(x+4,y+50),(x+50,y+96),(x+96,y+50)])
                elif shape == "hex":
                    poly([(x+5,y+50),(x+27,y+90),(x+73,y+90),(x+95,y+50),(x+73,y+10),(x+27,y+10)])
                elif shape == "round":
                    poly([(x+12,y+22),(x+12,y+78),(x+22,y+88),(x+78,y+88),
                          (x+88,y+78),(x+88,y+22),(x+78,y+12),(x+22,y+12)])
                elif shape == "scan": 
                    for dy in (10,40,70): rect(x+5,y+dy,90,18)
                elif shape == "stencil":
                    rect(x+5,y+5,38,90); rect(x+55,y+5,40,90)
                elif shape == "circuit":
                    rect(x+25,y+25,50,50)
                    if c < 4 and line[c+1] == "1": rect(x+70,y+42,60,16)
                    if r < 6 and grid[r+1][c] == "1": rect(x+42,y-30,16,60)
                elif shape == "cross":
                    rect(x+36,y+5,28,90); rect(x+5,y+36,90,28)
                elif shape == "outline":
                    rect(x+5,y+5,90,90); rect(x+22,y+22,56,56,True)
                elif shape == "double":
                    rect(x+5,y+5,90,90); rect(x+17,y+17,66,66,True); rect(x+33,y+33,34,34)
                elif shape == "bars":
                    rect(x+8,y+4,24,92); rect(x+53,y+4,30,92)
                elif shape == "brick":
                    rect(x+4,y+8,92,63); rect(x+25,y+72,50,20)
                elif shape == "star":
                    poly([(x+50,y+3),(x+61,y+39),(x+97,y+50),(x+61,y+61),
                          (x+50,y+97),(x+39,y+61),(x+3,y+50),(x+39,y+39)])
                elif shape == "slash":
                    poly([(x+3,y+12),(x+15,y+90),(x+52,y+90),(x+40,y+12)])
                    poly([(x+52,y+12),(x+64,y+90),(x+95,y+90),(x+83,y+12)])
                elif shape == "corner":
                    poly([(x+5,y+5),(x+5,y+95),(x+68,y+95),(x+95,y+68),(x+95,y+5)])
                elif shape == "triangle":
                    poly([(x+5,y+8),(x+50,y+94),(x+95,y+8)])
                elif shape == "octagon":
                    poly([(x+25,y+5),(x+5,y+25),(x+5,y+75),(x+25,y+95),(x+75,y+95),(x+95,y+75),(x+95,y+25),(x+75,y+5)])
                elif shape == "splitH":
                    rect(x+5,y+6,90,37); rect(x+5,y+56,90,38)
                elif shape == "splitV":
                    rect(x+6,y+5,37,90); rect(x+56,y+5,38,90)
                elif shape == "checker":
                    rect(x+5,y+5,42,42); rect(x+53,y+53,42,42)
                elif shape == "fine":
                    for dx in (5,35,65):
                        for dy in (5,35,65): rect(x+dx,y+dy,24,24)
                elif shape == "wire":
                    rect(x+5,y+5,90,90); rect(x+12,y+12,76,76,True)
                elif shape == "signal":
                    ellipse(x+50,y+50,43,27)
                elif shape == "dslash":
                    poly([(x+4,y+5),(x+34,y+95),(x+54,y+95),(x+24,y+5)])
                    poly([(x+46,y+5),(x+76,y+95),(x+96,y+95),(x+66,y+5)])
                elif shape == "arrow":
                    poly([(x+5,y+5),(x+50,y+30),(x+95,y+5),(x+95,y+65),(x+50,y+95),(x+5,y+65)])
                elif shape == "wave":
                    poly([(x+4,y+22),(x+28,y+6),(x+68,y+28),(x+96,y+12),(x+96,y+78),(x+68,y+94),(x+28,y+72),(x+4,y+88)])
                elif shape == "dring":
                    poly([(x+50,y+3),(x+3,y+50),(x+50,y+97),(x+97,y+50)])
                    poly([(x+50,y+26),(x+74,y+50),(x+50,y+74),(x+26,y+50)])
                elif shape == "halftone":
                    ellipse(x+50,y+50,22+3*r,22+3*r)
                elif shape == "sring":
                    rect(x+5,y+5,90,90); rect(x+29,y+29,42,42,True)
                elif shape == "step":
                    rect(x+5,y+5,90,45); rect(x+5,y+50,45,45)
                elif shape == "line":
                    for dy in (8,35,62): rect(x+4,y+dy,92,17)
                else: rect(x+5,y+5,90,90)
        return pen.glyph()
    ps = "Nova" + name.replace(" ","")
    chars = list(dict.fromkeys(list(rows) + list("abcdefghijklmnopqrstuvwxyz")))
    gname = lambda c: "uni%04X" % ord(c)
    order = [".notdef"] + [gname(c) for c in chars]
    fb = FontBuilder(1000,isTTF=True); fb.setupGlyphOrder(order)
    fb.setupCharacterMap({ord(c):gname(c) for c in chars})
    glyphs = {".notdef":glyph(rows["?"])}
    metrics = {".notdef":(round(500*sx+spacing),40)}
    for c in chars:
        small = c.islower()
        glyphs[gname(c)] = glyph(rows[c.upper()],small)
        width = (500*sx*(.78 if small else 1) + spacing) if c != " " else 260*sx
        metrics[gname(c)] = (round(width),40 if c != " " else 0)
    fb.setupGlyf(glyphs); fb.setupHorizontalMetrics(metrics)
    fb.setupHorizontalHeader(ascent=900,descent=-150)
    fb.setupNameTable({"familyName":"Nova "+name,"styleName":"Regular","uniqueFontIdentifier":ps+"-1",
                       "fullName":"Nova "+name,"psName":ps,"version":"Version 1.0"})
    fb.setupOS2(sTypoAscender=900,sTypoDescender=-150,usWinAscent=900,usWinDescent=150)
    fb.setupPost(); fb.setupMaxp(); fb.save(out / (ps+".ttf"))
print("Generated",len(styles),"Nova fonts")
