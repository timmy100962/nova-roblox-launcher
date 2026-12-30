"""Draws the extra Roblox cursors. Needs Pillow. Run: python3 Tools/generate-cursors.py"""
import colorsys, math, pathlib, random
from PIL import Image, ImageDraw, ImageFilter
OUT = pathlib.Path(__file__).resolve().parent.parent/"Resources/Presets/Cursors"
K = 8; N = 64*K
ARROW = [(7,4),(7,49),(17.5,39.5),(25,57),(33.5,53.4),(26,36.3),(40.5,35.8)]
SLIM = [(6,4),(16,56),(26,31),(52,22)]
def mask(draw):
    m = Image.new("L",(N,N)); draw(ImageDraw.Draw(m)); return m
def poly(points): return mask(lambda d: d.polygon([(x*K,y*K) for x,y in points],fill=255))
def ball(r): return mask(lambda d: d.ellipse([(32-r)*K,(32-r)*K,(32+r)*K,(32+r)*K],fill=255))
def minus(a,b): return Image.composite(Image.new("L",(N,N)),a,b)
def flat(c): return Image.new("RGB",(N,N),c)
def blend(stops, dx=0.35, dy=1.0):
    small = Image.new("RGB",(64,64)); px = small.load()
    for y in range(64):
        for x in range(64):
            t = min(.999,max(0,(x*dx+y*dy)/(64*(dx+dy)*.8)))*(len(stops)-1); i = int(t); f = t-i
            px[x,y] = tuple(round(a+(b-a)*f) for a,b in zip(stops[i],stops[i+1]))
    return small.resize((N,N),Image.BICUBIC)
def save(name, shape, fill, line, width=2.0):
    edge = shape.filter(ImageFilter.MaxFilter(int(width*K)*2+1)).filter(ImageFilter.GaussianBlur(K/4))
    im = Image.new("RGBA",(N,N)); im.paste(flat(line),(0,0),edge); im.paste(fill,(0,0),shape)
    im.resize((64,64),Image.LANCZOS).save(OUT/(name+".png"))
WHITE, DARK = (255,255,255), (18,18,26)
arrow = poly(ARROW)
save("WhiteArrow",arrow,flat(WHITE),DARK); save("BlackArrow",arrow,flat(DARK),WHITE)
save("RedArrow",arrow,blend([(255,120,110),(214,24,48)]),WHITE); save("BlueArrow",arrow,blend([(120,190,255),(28,92,235)]),WHITE)
save("PinkArrow",arrow,blend([(255,190,225),(255,84,170)]),WHITE)
save("RainbowArrow",arrow,blend([tuple(round(v*255) for v in colorsys.hsv_to_rgb(h/7,.78,1)) for h in range(7)]),WHITE)
space = blend([(116,58,214),(44,30,120),(22,120,200)]); d = ImageDraw.Draw(space); rng = random.Random(4)
for _ in range(46):
    x,y,r = rng.uniform(6,42)*K, rng.uniform(6,56)*K, rng.choice([.45,.6,1.0])*K; d.ellipse([x-r,y-r,x+r,y+r],fill=(255,250,235))
save("GalaxyArrow",arrow,space,(214,196,255))
save("NeonArrow",poly(SLIM),blend([(60,255,240),(80,120,255)]),(8,20,40))
def hand(d):
    r = lambda a,b,c,e,q: d.rounded_rectangle([a*K,b*K,c*K,e*K],radius=q*K,fill=255)
    r(19,4,27,42,4); r(27,20,35,42,4); r(35,22,42.5,42,3.7); r(42.5,25,49,44,3.2); r(19,32,49,58,9); d.polygon([(x*K,y*K) for x,y in [(20,36),(12,30),(8,34),(22,54)]],fill=255)
save("Hand",mask(hand),flat(WHITE),DARK)
def sword(d):
    d.polygon([(x*K,y*K) for x,y in [(5,4),(13,7),(41,35),(36,40),(8,12)]],fill=255)
blade = mask(sword)
hilt = mask(lambda d: (d.line([(31*K,45*K),(46*K,30*K)],fill=255,width=5*K), d.line([(40*K,39*K),(52*K,51*K)],fill=255,width=5*K), d.ellipse([49*K,48*K,57*K,56*K],fill=255)))
both = Image.composite(Image.new("L",(N,N),255),blade,hilt); fill = blend([(240,248,255),(130,190,235)]); fill.paste(flat((214,150,54)),(0,0),hilt)
save("Sword",both,fill,DARK)
save("Dot",ball(6),flat(WHITE),DARK)
ring = minus(ball(14),ball(10.5)); ring.paste(255,(0,0),ball(3)); save("Ring",ring,flat(WHITE),DARK,1.5)
save("Star",poly([(32+(15 if i%2==0 else 6.6)*math.sin(i*math.pi/5),32-(15 if i%2==0 else 6.6)*math.cos(i*math.pi/5)) for i in range(10)]),blend([(255,236,130),(255,176,40)]),DARK,1.5)
heart = poly([(32+14*(math.sin(t)**3),32-(13*math.cos(t)-5*math.cos(2*t)-2*math.cos(3*t)-math.cos(4*t))*.86) for t in [i*math.pi/60 for i in range(120)]])
save("Heart",heart,blend([(255,130,160),(232,32,84)]),WHITE,1.5)
