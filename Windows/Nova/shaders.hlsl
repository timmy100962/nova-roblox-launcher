// The Mac app's looks (Sources/GameShaders.swift), for Direct3D. Keep the two the same.
cbuffer Uniforms : register(b0) { float2 pixel; float mode; float strength; float4 page; float4 extra; float4 cards[4]; };
SamplerState smooth : register(s0);
SamplerState wide : register(s1);
Texture2D game : register(t0);
Texture2D t1 : register(t1);
Texture2D t2 : register(t2);
Texture2D t3 : register(t3);
struct Vertex { float4 position : SV_Position; float2 uv : TEXCOORD0; };
Vertex corner(uint id) {
    float2 p = float2((id << 1) & 2, id & 2);
    Vertex v; v.position = float4(p * 2.0 - 1.0, 0, 1); v.uv = float2(p.x, 1.0 - p.y); return v;
}
Vertex gameVertex(uint id : SV_VertexID) { return corner(id); }
float3 at(float2 uv) { return game.SampleLevel(smooth, uv, 0).rgb; }
float luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }
float2 spiral(int i, float count, float radius) {
    float a = float(i) * 2.399963;
    return float2(cos(a), sin(a)) * sqrt((float(i) + 0.5) / count) * radius;
}
float vignette(float2 uv, float amount) { return 1.0 - amount * smoothstep(0.35, 0.85, length(uv - 0.5)); }
float3 glow(float2 uv, float2 px, float radius) {
    float3 sum = 0;
    [unroll] for (int i = 0; i < 16; i++) { float3 c = at(uv + spiral(i, 16, radius) * px); sum += c * smoothstep(0.55, 1.0, luma(c)); }
    return sum / 16.0;
}
float most(float3 c) { return max(c.r, max(c.g, c.b)); }
float contrast(float2 uv, float2 px) {
    float3 low = 1, high = 0;
    [unroll] for (int y = -1; y <= 1; y++) [unroll] for (int x = -1; x <= 1; x++) { float3 c = at(uv + float2(x, y) * px); low = min(low, c); high = max(high, c); }
    return most(high - low);
}
// Evenly spread pixels of the page, so Nova can find its colors.
float4 gridFragment(Vertex v) : SV_Target {
    float2 size; game.GetDimensions(size.x, size.y);
    return game.Load(int3(int2(v.uv * size), 0));
}
// Menus stay in place while the game moves behind them. The first pass finds edges and which of them changed. t1 is the past.
float4 changeFragment(Vertex v) : SV_Target {
    float edge = step(0.10, contrast(v.uv, pixel));
    float changed = step(0.03, most(abs(at(v.uv) - t1.SampleLevel(smooth, v.uv, 0).rgb)));
    return float4(edge * changed, edge, 0, 0);
}
// The second remembers, for every spot, how sure Nova is that it's a menu (now.a). A spot counts as one until it has moved with the game.
// For the latest change it also keeps the color from before it, how many frames changed (clock.r, 1 when the whole view moved) and how recent it is (clock.g).
struct Moving { float4 position : SV_Position; float2 uv : TEXCOORD0; nointerpolation float spread : TEXCOORD1; };
// How much of the screen has movement in it: nearly all of it when the player looks around, a little when someone walks by. game is the first pass here.
Moving memoryVertex(uint id : SV_VertexID) {
    Vertex v = corner(id);
    float2 size; game.GetDimensions(size.x, size.y);
    float detail = log2(max(1.0, size.x / 12.0)), moved = 0, all = 0;
    [unroll] for (int i = 0; i < 96; i++) {
        float2 tile = game.SampleLevel(wide, (float2(i % 12, i / 12) + 0.5) / float2(12, 8), detail).rg;
        float edges = step(0.004, tile.g);
        all += edges; moved += edges * step(0.08, tile.r / max(tile.g, 0.0001));
    }
    Moving m; m.position = v.position; m.uv = v.uv; m.spread = moved / max(all, 1.0); return m;
}
struct Memory { float4 now : SV_Target0; float4 before : SV_Target1; float4 clock : SV_Target2; };
Memory memoryFragment(Moving v) { // t1 is the past, t2 the colors before it, t3 the clocks.
    Memory m;
    float3 c = at(v.uv);
    if (mode > 0.5) { m.now = float4(c, 1); m.before = float4(c, 0); m.clock = 0; return m; }
    float4 old = t1.SampleLevel(smooth, v.uv, 0), before = t2.SampleLevel(smooth, v.uv, 0);
    float2 clock = t3.SampleLevel(smooth, v.uv, 0).rg;
    float edge = contrast(v.uv, pixel), sure = old.a, apart = most(abs(c - old.rgb));
    bool turning = v.spread > 0.35, turned = clock.r > 0.995 && clock.g > 0.0; // The view moves now, or did a moment ago.
    [branch] if (apart > 0.03) {
        if (turning) clock = float2(1.0, 0.06);
        else if (turned) { before.rgb = old.rgb; clock = float2(0.98, 0.4); } // The view is coming to a stop.
        else {
            if (clock.g == 0.0) { before.rgb = old.rgb; clock.r = 0.0; }
            clock = float2(min(0.98, clock.r + 0.025), 1.0);
        }
        if (turning) sure *= 0.5; // It moved with the game, so it isn't a menu.
    } else {
        clock.g = max(0.0, clock.g - 0.004);
        if (turning) {
            // Flat parts of a panel belong to the edges around them.
            float beside = max(max(t1.SampleLevel(smooth, v.uv + float2(3, 0) * pixel, 0).a, t1.SampleLevel(smooth, v.uv - float2(3, 0) * pixel, 0).a),
                               max(t1.SampleLevel(smooth, v.uv + float2(0, 3) * pixel, 0).a, t1.SampleLevel(smooth, v.uv - float2(0, 3) * pixel, 0).a));
            bool settled = !turned && clock.g < 0.9;
            sure = !settled ? sure * 0.97 : edge > 0.16 ? min(1.0, sure + 0.04) : max(sure * 0.97, beside * 0.94);
        } else if (edge > 0.4 && min(c.r, min(c.g, c.b)) > 0.75) sure = max(sure, 0.7); // White letters on a still picture.
    }
    // While the view is still, a part that changed and stopped is a popup. If its old picture came back or it keeps changing, it's the game:
    // someone walked by, or water.
    if (!turning && !turned && clock.g > 0.0 && sure <= 0.905) {
        bool same = most(abs(c - before.rgb)) < 0.06;
        if (same || clock.r > 0.6) sure = 0; else if (apart <= 0.03) sure = 0.9;
    }
    m.now = float4(lerp(old.rgb, c, apart > 0.15 ? 1.0 : 0.35), sure); m.before = before; m.clock = float4(clock, 0, 0); // Slow, so a slow drift adds up to a change.
    return m;
}
float menu(float2 uv) {
    return max(smoothstep(0.05, 0.13, t1.SampleLevel(wide, uv, 3.0).a), smoothstep(0.05, 0.12, t1.SampleLevel(wide, uv, 4.5).a));
}
// Swaps the home page's flat color and keeps the text, cards and pictures on it.
float3 repaint(float3 c, float3 fresh, float2 uv) {
    float3 flat = page.rgb;
    float2 px = pixel;
    float side = luma(flat) > 0.5 ? -1.0 : 1.0, apart = most(abs(c - flat)), top = 0, near = 0, even = 0, bright = luma(fresh);
    // Dark enough for white text, or light enough for black text in Roblox's light theme.
    fresh = side > 0.0 ? fresh * min(1.0, 0.45 / max(bright, 0.001)) : lerp(fresh, float3(1, 1, 1), max(0.0, 0.72 - bright) / max(1.0 - bright, 0.001));
    // Most of the page is plain, so settle that quickly.
    [branch] if (apart < 0.012 && most(abs(at(uv + float2(5, 0) * px) - flat)) < 0.012 && most(abs(at(uv - float2(5, 0) * px) - flat)) < 0.012 && most(abs(at(uv + float2(0, 5) * px) - flat)) < 0.012)
        return c + fresh - flat;
    float3 last = c;
    [unroll] for (int i = 0; i < 16; i++) {
        float3 s = at(uv + spiral(i, 16, i < 8 ? 2.0 : 7.0) * px), off = s - flat;
        float d = most(abs(off));
        if (i < 8) top = max(top, d);
        // Cards have a color Nova knows or are perfectly flat. Dark pictures are neither, so they're left alone.
        float known = step(d, 0.012);
        [unroll] for (int k = 0; k < 4; k++) known = max(known, cards[k].a * step(most(abs(s - cards[k].rgb)), 0.006));
        near += known;
        even += max(step(0.05, most(flat) - min(flat.r, min(flat.g, flat.b))), step(d - min(abs(off.r), min(abs(off.g), abs(off.b))), 0.02)) *
                step(most(abs(s - last)), 0.003) * step(d, 0.13) * step(-0.02, min(min(off.r * side, off.g * side), off.b * side));
        last = s;
    }
    float text = 1.0 - apart / max(max(top, apart), 0.0001) * smoothstep(0.10, 0.16, max(top, apart));
    return c + (fresh - flat) * text * max(smoothstep(0.1, 0.3, near / 16.0), smoothstep(0.9, 1.0, even / 16.0));
}
float4 homeFragment(Vertex v) : SV_Target { // t2 is the art to show behind the page.
    float4 source = game.SampleLevel(smooth, v.uv, 0);
    float3 o = repaint(source.rgb, t2.SampleLevel(smooth, (v.uv - 0.5) * extra.xy + 0.5, 0).rgb, v.uv);
    return float4(clamp(o, 0.0, source.a), source.a);
}
float4 gameFragment(Vertex v) : SV_Target { // t1 is what Nova remembers.
    float4 source = game.SampleLevel(smooth, v.uv, 0);
    float3 c = source.rgb, o = c;
    float2 uv = v.uv, px = pixel;
    int look = int(mode);
    bool watching = extra.z > 0.5;
    int i;
    [branch] if (look == 1) {            // Deep Shadows
        float here = luma(c), crease = 0, cast = 0;
        [unroll] for (i = 0; i < 12; i++) crease += smoothstep(0.03, 0.35, luma(at(uv + spiral(i, 12, 26) * px)) - here);
        [unroll] for (i = 1; i <= 10; i++) {
            float2 spot = uv - float2(0.62, 0.78) * float(i) * 3.1 * px;
            float shade = smoothstep(0.10, 0.28, abs(luma(at(spot)) - here)) * (1.0 - float(i) / 11.0);
            [branch] if (watching && shade > cast) shade *= 1.0 - menu(spot); // Menus cast no shadow.
            cast = max(cast, shade);
        }
        o = c * (1.0 - 0.6 * crease / 12.0) * (1.0 - 0.42 * cast);
        o = lerp(o, o * o * (3.0 - 2.0 * o), 0.55) * vignette(uv, 0.38);
    } else if (look == 2) {     // Everything Glass
        // Each spot takes its color mostly from its calmest corner, which melts detail into smooth shapes with clean edges.
        float3 near[9], calm = 0, around = 0;
        [unroll] for (i = 0; i < 9; i++) near[i] = at(uv + float2(i % 3 - 1, i / 3 - 1) * 2.0 * px);
        float total = 0;
        [unroll] for (int q = 0; q < 4; q++) {
            int k = q / 2 * 3 + q % 2;
            float3 a = near[k], b = near[k + 1], d = near[k + 3], e = near[k + 4], mean = (a + b + d + e) / 4.0;
            float spread = dot((a * a + b * b + d * d + e * e) / 4.0 - mean * mean, float3(1, 1, 1));
            float weight = 1.0 / pow(0.002 + max(0.0, spread), 2.0);
            calm += mean * weight; total += weight;
        }
        calm /= total;
        [unroll] for (i = 0; i < 8; i++) around += at(uv + spiral(i, 8, 9.0) * px) / 8.0;
        float2 slope = float2(luma(near[5]) - luma(near[3]), luma(near[7]) - luma(near[1]));
        float3 normal = normalize(float3(-slope * 3.5, 1.0));
        float shine = pow(max(0.0, dot(normal, normalize(float3(-0.45, -0.65, 0.62)))), 9.0);
        float rim = smoothstep(0.02, 0.22, luma(calm) - luma(around));
        o = calm + (calm - around) * 0.55;                                   // Bright outlines and deep edges.
        o = lerp(o, o * o * (3.0 - 2.0 * o), 0.25);
        o = lerp(luma(o).xxx, o, 1.06) * float3(1.05, 1.0, 0.95);
        o += float3(1.0, 0.96, 0.9) * (shine * 0.30 + rim * 0.12);           // Polished highlights.
    } else if (look == 3) {     // Cinematic
        o = lerp(c * float3(0.86, 1.02, 1.12), c * float3(1.14, 1.02, 0.86), smoothstep(0.15, 0.75, luma(c)));
        o = lerp(o, o * o * (3.0 - 2.0 * o), 0.6) * vignette(uv, 0.42);
    } else if (look == 4) {     // Golden Hour
        o = (c * float3(1.16, 1.0, 0.76) + glow(uv, px, 30) * float3(1.0, 0.72, 0.36) * 0.7) * vignette(uv, 0.2);
    } else if (look == 5) {     // Moonlight
        o = (lerp(luma(c).xxx, c, 0.45) * float3(0.50, 0.66, 1.0) + glow(uv, px, 24) * float3(0.35, 0.5, 0.9) * 0.6) * vignette(uv, 0.45);
    } else if (look == 6) {     // Vivid
        float3 soft = 0;
        [unroll] for (i = 0; i < 8; i++) soft += at(uv + spiral(i, 8, 2.5) * px);
        o = c + (c - soft / 8.0) * 0.9;
        o = lerp(luma(o).xxx, o, 1.42);
    }
    float amount = watching ? strength * (1.0 - menu(uv)) : strength;
    // Never brighter than the window's own transparency, so its rounded corners stay clear.
    return float4(clamp(lerp(c, o, amount), 0.0, source.a), source.a);
}
