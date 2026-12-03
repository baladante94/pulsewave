// Compiled at runtime so building the app doesn't need the separate Metal Toolchain download.
let multiverseShaderSource = #"""
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float2 size;
    float time, travel, bass, mid, treble, pulse;
    float jump;      // 0..1 progress of the current dimension jump, 1 = finished
    float flash;
    float kick;      // 1 on the instant of a beat, gone within a quarter second
    float roll;
    int world, previousWorld;
    int beat, snare;
    float snap;      // like kick, for claps and snares
    float melody;    // swell of vocals and lead lines
    float unused0, unused1;
    float4 colorA, colorB, colorC;
    float bands[28];
};

#define TAU 6.28318530718

static float hash(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}
static float noise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + float2(1, 0)), f.x),
               mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), f.x), f.y);
}
static float fbm(float2 p) {
    float v = 0.0, a = 0.5;
    for (int i = 0; i < 4; i++) { v += a * noise(p); p = p * 2.03 + 11.7; a *= 0.5; }
    return v;
}
static float2x2 rot(float a) { return float2x2(cos(a), sin(a), -sin(a), cos(a)); }

static float3 palette(float t, constant Uniforms &u) {
    t = fract(t) * 3.0;
    if (t < 1.0) return mix(u.colorA.rgb, u.colorB.rgb, t);
    if (t < 2.0) return mix(u.colorB.rgb, u.colorC.rgb, t - 1.0);
    return mix(u.colorC.rgb, u.colorA.rgb, t - 2.0);
}
static float3 rainbow(float t) { return 0.5 + 0.5 * cos(TAU * (t + float3(0.0, 0.33, 0.67))); }

static float band(float x, constant Uniforms &u) {
    float f = clamp(x, 0.0, 1.0) * 27.0;
    int i = int(f);
    return mix(u.bands[i], u.bands[min(i + 1, 27)], fract(f));
}

// Hyperspace: layers of light shards ripping outward through a nebula.
static float3 worldWarp(float2 p, constant Uniforms &u) {
    float r = length(p) + 1e-4;
    float a = atan2(p.y, p.x) / TAU + 0.5;
    float3 col = float3(0.0);
    for (int l = 0; l < 4; l++) {
        float fl = float(l);
        float cells = 60.0 + fl * 46.0;
        float x = a * cells + sin(r * 2.0 - u.time) * (0.6 + u.mid);
        float id = fmod(floor(x), cells);
        float h = hash(float2(id, fl * 7.31));
        float z = fract(0.22 / r + u.travel * (0.5 + h * 0.8) + h * 9.0);
        float tail = pow(z, 5.0 - u.bass * 2.5);
        float thin = smoothstep(0.5, 0.0, abs(fract(x) - 0.5));
        col += mix(palette(h + fl * 0.2, u), rainbow(h + u.time * 0.1), 0.35)
             * tail * thin * step(0.35, h) * smoothstep(0.02, 0.35, r) * (1.2 + band(h, u) * 2.0);
    }
    float2 q = float2(cos(a * TAU), sin(a * TAU)) * 1.6 + float2(0.35 / r + u.travel * 0.8);
    float cloud = pow(fbm(q + fbm(q * 1.7 - u.time * 0.2)), 3.0);
    col += palette(cloud * 2.0 + r - u.time * 0.07, u) * cloud * 2.2 * smoothstep(0.0, 0.5, r);
    return col;
}

// Mirror dimension: the world folds into itself and recedes forever.
static float3 worldMirror(float2 p, constant Uniforms &u) {
    float r = length(p) + 1e-4;
    float a = atan2(p.y, p.x);
    float sector = TAU / 10.0;
    a = abs(fmod(a + u.time * 0.12 + 40.0 * sector + sin(log(r) * 3.0 - u.time) * 0.25, sector) - sector * 0.5);
    float depth = log(r) * 1.1 - u.travel * 0.7;
    float2 q = float2(fract(depth), a * 2.4);
    q = abs(fract(q) - 0.5) * 2.0;
    float3 col = float3(0.0);
    for (int i = 0; i < 4; i++) {
        float fi = float(i);
        q = abs(q * 1.32 - float2(0.72, 0.58 + u.bass * 0.18));
        q = rot(0.5 + sin(u.time * 0.23) * 0.35 + fi * 0.12) * q;
        float edge = abs(max(q.x, q.y) - 0.55);
        float line = 0.045 / (edge + 0.035);
        col += palette(fi * 0.19 + floor(depth) * 0.13 + u.time * 0.05, u) * pow(line, 2.4) * (0.4 + band(fi / 4.0, u) * 1.1);
    }
    return col * smoothstep(0.0, 0.18, r) * 0.9;
}

// Liquid cosmos: space melting in bands of colour.
static float3 worldLiquid(float2 p, constant Uniforms &u) {
    float r = length(p) + 1e-4;
    p = rot(0.9 / (r + 0.35) + u.time * 0.15) * p;
    p *= 1.0 - u.bass * 0.25;
    float2 q = p * 1.8 + float2(0.0, u.travel * 0.6);
    float2 w = float2(fbm(q + u.travel * 0.35), fbm(q + 5.2 - u.time * 0.17));
    float2 v = float2(fbm(q + 3.5 * w + 1.7), fbm(q + 3.5 * w + 9.2 + u.travel * 0.25));
    float f = fbm(q + 4.0 * v);
    float stripes = pow(0.5 + 0.5 * sin(f * 26.0 - u.travel * 7.0 + r * 5.0), 3.0 - u.mid * 1.5);
    float3 col = mix(rainbow(f * 2.2 + r * 0.4 - u.time * 0.12), palette(v.x * 2.0 + u.time * 0.08, u), 0.55);
    return col * (0.12 + stripes * 1.25) * (0.55 + w.y);
}

// Sorcerer's gate: spinning rune circles stacked into an endless shaft.
static float3 worldMandala(float2 p, constant Uniforms &u) {
    float3 col = float3(0.0);
    float travel = u.travel * 0.55;
    for (int i = 0; i < 7; i++) {
        float z = fract(float(i) / 7.0 - travel);
        float id = floor(float(i) / 7.0 - travel);
        float scale = 0.08 + z * z * 3.2;
        float2 q = rot(u.time * (fmod(float(i), 2.0) < 0.5 ? 0.7 : -0.7) + id) * (p + float2(sin(id * 2.4), cos(id * 1.7)) * 0.12 * (1.0 - z)) / scale;
        float r = length(q), a = atan2(q.y, q.x);
        float g = 0.0;
        g += 0.006 / (abs(r - 0.62) + 0.006);
        g += 0.004 / (abs(r - 0.55) + 0.004);
        g += 0.003 / (abs(r - 0.36) + 0.004);
        float runes = step(0.52, hash(float2(floor((a / TAU + 0.5) * 72.0), floor(r * 90.0) + id)));
        g += runes * smoothstep(0.012, 0.0, abs(r - 0.585) - 0.022) * 0.9;
        for (int s = 0; s < 3; s++) {
            float2 sq = rot(float(s) * TAU / 12.0 + u.time * 0.3) * q;
            g += 0.003 / (abs(max(abs(sq.x), abs(sq.y)) - 0.39) + 0.004);
        }
        float spoke = abs(sin(a * 12.0)) * r;
        g += 0.004 / (spoke + 0.01) * smoothstep(0.02, 0.0, abs(r - 0.46) - 0.09) * (0.4 + band(abs(a) / 3.1416, u));
        float fade = smoothstep(0.0, 0.25, z) * smoothstep(1.0, 0.65, z);
        float3 tint = mix(float3(1.0, 0.36, 0.02), palette(id * 0.17, u), 0.12);
        col += tint * g * fade * (0.4 + u.bass * 0.55);
    }
    float r = length(p);
    float dust = fbm(float2(atan2(p.y, p.x) * 3.0, 0.5 / (r + 0.05) + u.travel * 2.0));
    return col + palette(dust + u.time * 0.1, u) * pow(dust, 4.0) * 1.6 * r;
}

// Shattered reality: broken glass tunnel, every shard its own universe.
static float3 worldShatter(float2 p, constant Uniforms &u) {
    float r = length(p) + 1e-4;
    float a = atan2(p.y, p.x) / TAU + 0.5;
    float2 q = float2(a * 14.0, log(r) * 3.2 - u.travel * 2.2);
    float2 cell = floor(q), f = fract(q);
    float d1 = 9.0, d2 = 9.0;
    float2 best = float2(0.0);
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float2 o = float2(x, y), n = cell + o;
            n.x = fmod(n.x + 14.0, 14.0);
            float2 jitter = 0.5 + 0.42 * sin(u.time * 0.8 + TAU * float2(hash(n), hash(n + 31.4)));
            float2 diff = o + jitter - f;
            float d = dot(diff, diff);
            if (d < d1) { d2 = d1; d1 = d; best = n; } else if (d < d2) { d2 = d; }
        }
    }
    float edge = sqrt(d2) - sqrt(d1);
    float h = hash(best + 3.7);
    float2 shard = rot(h * TAU + u.time * 0.2) * p * (2.0 + h * 4.0) + h * 20.0 + u.travel * 0.4;
    float inner = fbm(shard + fbm(shard * 2.0));
    float3 col = mix(palette(h + inner, u), rainbow(h * 2.0 + inner + u.time * 0.1), 0.4) * pow(inner, 2.0) * (0.5 + band(h, u) * 2.2);
    col += mix(float3(1.0), palette(h, u), 0.4) * (0.025 / (edge + 0.025)) * (0.7 + u.pulse);
    return (col * col * 0.6 + col * 0.85) * smoothstep(0.0, 0.2, r);
}

static float3 world(int w, float2 p, constant Uniforms &u) {
    if (w == 0) return worldWarp(p, u);
    if (w == 1) return worldMirror(p, u);
    if (w == 2) return worldLiquid(p, u);
    if (w == 3) return worldMandala(p, u);
    return worldShatter(p, u);
}

static float3 scene(float2 p, constant Uniforms &u) {
    if (u.jump >= 1.0) return world(u.world, p, u);

    // The next dimension tears open from the centre inside a ring of sparks.
    float r = length(p), a = atan2(p.y, p.x);
    float radius = pow(u.jump, 1.7) * 2.4;
    float ragged = radius + (fbm(float2(a * 5.0 + u.time * 3.0, u.time * 2.0)) - 0.5) * 0.12;
    float d = r - ragged;
    float3 col = d < 0.0
        ? world(u.world, p * (1.0 + (1.0 - u.jump) * 1.5), u)
        : world(u.previousWorld, rot(u.jump * 0.9 * exp(-d * 3.0)) * p * (1.0 - 0.35 * exp(-d * 5.0)), u);
    float sparkNoise = noise(float2(a * 60.0 - u.time * 25.0, d * 40.0 - u.time * 8.0));
    float ring = 0.018 / (abs(d) + 0.012);
    float sparks = pow(sparkNoise, 5.0) * exp(-abs(d) * 14.0) * 7.0;
    col += float3(1.0, 0.55, 0.12) * (ring + sparks) * (1.0 - u.jump * 0.6);
    return col;
}

// Claps and snares: forked lightning and a spray of embers thrown from the centre.
static float3 snareBurst(float2 p, constant Uniforms &u) {
    if (u.snap < 0.02) return float3(0.0);
    float r = length(p) + 1e-4, a = atan2(p.y, p.x) / TAU + 0.5;
    float age = 1.0 - u.snap;
    float seed = float(u.snare % 97);
    float3 col = float3(0.0);

    for (int i = 0; i < 5; i++) {
        float fi = float(i);
        float home = hash(float2(seed, fi * 3.1));
        float jag = (fbm(float2(r * 7.0 + seed, fi * 9.0 + floor(u.time * 30.0))) - 0.47) * 0.16;
        float d = abs(fract(a - home - jag + 0.5) - 0.5) * TAU * r;
        float reach = smoothstep(age * 5.0 + 0.5, age * 5.0 + 0.2, r) * smoothstep(0.06, 0.25, r);
        col += mix(float3(0.7, 0.85, 1.0), rainbow(home + 0.55), 0.45) * (0.006 / (d + 0.004)) * reach;
    }

    float cells = 90.0;
    float id = floor(a * cells);
    float h = hash(float2(id, seed + 13.0));
    float across = abs(fract(a * cells) - 0.5) * r * TAU / cells;
    float along = r - (0.12 + age * (1.4 + h * 2.6));
    float tail = along < 0.0 ? exp(along * 16.0) : exp(-along * 90.0);
    col += mix(float3(1.0, 0.6, 0.15), float3(1.0, 0.95, 0.8), h) * tail * smoothstep(0.012, 0.0, across) * step(0.45, h) * 3.5;

    return col * u.snap;
}

// Vocals and melody: ribbons of light that bloom around the centre and ripple with the notes.
static float3 melodyRibbons(float2 p, constant Uniforms &u) {
    if (u.melody < 0.03) return float3(0.0);
    float r = length(p), a = atan2(p.y, p.x);
    float fold = abs(fract(a / TAU * 3.0 + u.time * 0.07) * 2.0 - 1.0);
    float note = band(0.38 + fold * 0.34, u);
    float3 col = float3(0.0);
    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        float radius = 0.28 + fi * 0.17 + note * (0.2 + fi * 0.09) * u.melody
                     + sin(a * (5.0 + fi * 2.0) + u.time * (2.5 - fi) + u.travel * 3.0) * 0.045 * u.melody;
        float d = abs(r - radius);
        col += rainbow(fi * 0.27 + fold * 0.5 - u.time * 0.15) * (0.012 / (d + 0.007) + exp(-d * 18.0) * 0.22);
    }
    return col * u.melody * (0.35 + u.melody) * 0.8;
}

struct VertexOut { float4 position [[position]]; };

vertex VertexOut multiverseVertex(uint id [[vertex_id]]) {
    float2 corners[3] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
    VertexOut out;
    out.position = float4(corners[id], 0, 1);
    return out;
}

fragment float4 multiverseFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float2 p = (in.position.xy * 2.0 - u.size) / u.size.y;
    float r = length(p);

    // The camera: drifting vanishing point, rolling, and a punch plus shockwave on every beat.
    p += float2(sin(u.time * 0.43), cos(u.time * 0.31)) * 0.09;
    float2 shake = float2(hash(float2(u.beat, floor(u.time * 40.0))), hash(float2(floor(u.time * 40.0), u.beat))) - 0.5;
    p += shake * u.kick * u.kick * 0.09;
    p = rot(u.roll + sin(u.time * 0.21) * 0.5 + r * (sin(u.time * 0.37) * 0.35 + u.kick * 0.5 * (u.beat % 2 == 0 ? 1.0 : -1.0))) * p;
    p *= 1.0 - u.kick * 0.38 - u.pulse * 0.08;

    // Every fourth beat reality cracks: wedges of the view slide out of register.
    if (u.beat % 4 == 0) {
        float wedge = floor((atan2(p.y, p.x) / TAU + 0.5) * 12.0);
        p *= 1.0 + (hash(float2(wedge, u.beat)) - 0.5) * u.kick * 0.7;
    }
    float wave = (1.0 - u.pulse) * 2.2;
    p += normalize(p + 1e-4) * sin((r - wave) * 22.0) * exp(-abs(r - wave) * 7.0) * u.pulse * 0.17;

    // Snares tear the picture sideways in thin slices.
    float2 ps = p;
    float slice = floor(p.y * 14.0 + float(u.snare) * 3.7);
    float torn = step(0.62, hash(float2(slice, u.snare)));
    ps.x += (hash(float2(u.snare, slice)) - 0.5) * torn * u.snap * u.snap * 0.55;
    float side = u.snap * u.snap * (u.snare % 2 == 0 ? 0.055 : -0.055);

    // Red, green and blue are sampled at different zooms so reality splits apart on hits.
    float split = 0.004 + u.pulse * u.pulse * 0.02 + u.kick * 0.09 + (u.jump < 1.0 ? (1.0 - u.jump) * 0.05 : 0.0);
    float3 mid = scene(ps, u);
    float3 col = float3(scene(ps * (1.0 + split) + float2(side, 0.0), u).r, mid.g,
                        scene(ps * (1.0 - split) - float2(side, 0.0), u).b);

    col += palette(u.time * 0.1, u) * (0.012 + u.bass * 0.05 + u.pulse * 0.07) / (r + 0.16);
    col += float3(1.0, 0.7, 0.45) * u.flash * exp(-r * 2.6);
    float ring = abs(r - (1.0 - u.kick) * 2.4);
    col += palette(float(u.beat) * 0.31, u) * exp(-ring * 18.0) * u.kick * 0.9;
    col = mix(col, col.brg, u.beat % 3 == 0 ? u.kick * 0.8 : 0.0);
    // Stacked hits are held under a ceiling so the picture keeps its colour instead of washing out.
    col /= 1.0 + max(dot(col, float3(0.299, 0.587, 0.114)) - 0.45, 0.0) * 1.1;
    col += snareBurst(p, u) + melodyRibbons(ps, u);
    col = 1.0 - exp(-col * (0.95 + u.pulse * 0.1 + u.kick * 0.2));
    col = max(mix(float3(dot(col, float3(0.299, 0.587, 0.114))), col, 1.3), 0.0);
    col = pow(col, float3(1.3));
    col *= 1.0 - 0.28 * smoothstep(0.7, 2.1, r);
    return float4(col, 1.0);
}
"""#
