// Compiled at runtime, like the Halo Pass shader, so no Metal Toolchain download is needed.
let heavyLightShaderSource = #"""
#include <metal_stdlib>
using namespace metal;

// Lengths: hits 16 places then 16 colours, lights 7 places, 7 colours, 7 dents.
#define HITS 16
#define LIGHTS 7

struct Uniforms {
    float4x4 viewProjection;
    float4 eye, right, up;
    float4 well;        // depth, width, pleats, sway
    float4 flowerA, flowerB;
    float4 morph;       // from A to B, how strongly the silk takes the shape, turn, number of hits
    float4 dust;        // cloud, gathering, spin, pulled in
    float4 burst;       // seconds since the drop or -1, going back, brightness, point scale
    float4 beat;        // time, kick, voice, sparkle
    float4 colorA, colorB, gold, haze, ambient;
    float4 dustIn, dustOut;
    float4 lens;        // focal length, aspect, colour split, flash
};

static float h1(float n) { return fract(sin(n * 127.1) * 43758.5453); }
static float h2(float2 p) { float3 q = fract(float3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
static float n2(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3 - 2 * f);
    return mix(mix(h2(i), h2(i + float2(1, 0)), f.x), mix(h2(i + float2(0, 1)), h2(i + float2(1, 1)), f.x), f.y);
}
static float2 turned(float2 p, float a) { float c = cos(a), s = sin(a); return float2(c * p.x - s * p.y, s * p.x + c * p.y); }

// Waves crossing from several sides; where they cancel out, the dust settles into a flower.
static float flower(float2 p, float4 c) {
    float f = 0;
    for (float i = 0; i < c.x; i++) {
        float b = i * M_PI_F / c.x;
        f += cos(c.y * dot(p, float2(cos(b), sin(b))) + c.w * sin(i * 2.4));
    }
    return f / sqrt(c.x) - c.z;
}

static float height(float2 p, constant Uniforms &u, constant float4 *hits, constant float4 *lights) {
    float r = length(p), T = u.beat.x;
    float y = -u.well.x / sqrt(1 + r * r / (u.well.y * u.well.y));
    if (u.well.z > .001) {
        float a = atan2(p.y, p.x), q = r / u.well.y;
        y += u.well.z * (sin(a * 17 + 2.2 * sin(a * 3 + 1) + q * .5) + .5 * sin(a * 29 + 1.7 * sin(a * 2) - q * .4)) * q * q * exp(-q * 1.55) * 1.75;
    }
    y += u.well.w * (sin(p.x * .52 + T * .7) * cos(p.y * .43 - T * .55) + .5 * sin(p.x * .9 - p.y * .7 + T * .9));
    for (int i = 0; i < int(u.morph.w); i++) {
        float4 e = hits[i];
        float d = length(p - e.xy), s = d - e.z * 6.2;
        y += e.w * (sin(s * 2.5) * exp(-s * s * .42) * .42 * exp(-e.z * 1.25) * smoothstep(0.0, .10, e.z)
                    - .75 * exp(-d * d * 1.1) * exp(-e.z * 6) * cos(e.z * 15));
    }
    for (int i = 0; i < LIGHTS; i++) {
        float4 d = lights[2 * LIGHTS + i];
        float2 q = p - d.xy;
        y -= d.z * exp(-dot(q, q) * d.w);
    }
    if (u.morph.y > .001) {
        float2 q = turned(p, -u.morph.z);
        y += u.morph.y * mix(flower(q, u.flowerA), flower(q, u.flowerB), u.morph.x) * exp(-r * r * .012);
    }
    return y;
}

// The silk is worked out once per frame on a round grid, finer towards the middle, and everything reads it from there.
constant int RINGS = 440, SPOKES = 720;
constant float EDGE = 34;

static float2 gridPlace(int ring, int spoke) {
    float a = float(spoke) / SPOKES * 2 * M_PI_F;
    return float2(cos(a), sin(a)) * EDGE * pow(float(ring) / RINGS, 1.75);
}

kernel void shapeSilk(uint2 id [[thread_position_in_grid]], texture2d<float, access::write> silk [[texture(0)]], texture2d<float, access::write> shine [[texture(1)]],
                      constant Uniforms &u [[buffer(0)]], constant float4 *hits [[buffer(1)]], constant float4 *lights [[buffer(2)]]) {
    if (int(id.x) >= SPOKES || int(id.y) > RINGS) return;
    float2 p = gridPlace(id.y, id.x);
    silk.write(float4(height(p, u, hits, lights)), id);

    // Each hit runs outward along the gold, and the flower glows faintly through the silk.
    float3 rings = 0;
    for (int i = 0; i < int(u.morph.w); i++) {
        float4 k = hits[i];
        float s = length(p - k.xy) - k.z * 6.2;
        rings += hits[HITS + i].rgb * exp(-s * s * (s > 0 ? 9.0 : 1.1)) * exp(-k.z * 1.5) * min(k.w, 1.1) * step(.001, k.z);
    }
    float glow = 0;
    if (u.morph.y > .001) {
        float2 t = turned(p, -u.morph.z);
        float f = mix(flower(t, u.flowerA), flower(t, u.flowerB), u.morph.x);
        glow = exp(-f * f * 42) * .035 * smoothstep(0.0, .05, u.morph.y) * exp(-dot(p, p) * .012) * (1 + 2 * u.beat.y);
    }
    shine.write(float4(rings, glow), id);
}

static float silkAt(texture2d<float> silk, int ring, int spoke) {
    return silk.read(uint2((spoke + SPOKES) % SPOKES, clamp(ring, 0, RINGS))).x;
}

static float silkHeight(texture2d<float> silk, float2 p) {
    float ring = pow(min(length(p) / EDGE, 1.0), 1 / 1.75) * RINGS, spoke = (atan2(p.y, p.x) / (2 * M_PI_F) + 1) * SPOKES;
    int r = int(ring), s = int(spoke);
    float2 f = float2(spoke - s, ring - r);
    return mix(mix(silkAt(silk, r, s), silkAt(silk, r, s + 1), f.x), mix(silkAt(silk, r + 1, s), silkAt(silk, r + 1, s + 1), f.x), f.y);
}

// ---- silk

struct SilkOut { float4 position [[position]]; float3 world; float3 normal; float4 shine; };

static float3 silkPoint(texture2d<float> silk, int ring, int spoke) {
    float2 p = gridPlace(clamp(ring, 0, RINGS), spoke);
    return float3(p.x, silkAt(silk, ring, spoke), p.y);
}

vertex SilkOut silkVertex(uint id [[vertex_id]], texture2d<float> silk [[texture(0)]], texture2d<float> shine [[texture(1)]], constant Uniforms &u [[buffer(0)]]) {
    int ring = id / SPOKES, spoke = id % SPOKES;
    SilkOut out;
    out.world = silkPoint(silk, ring, spoke);
    out.shine = shine.read(uint2(spoke, ring));
    // Around the middle the grid is too fine to compare neighbours, so it looks a little further.
    int r = max(ring, 14), reach = ring < 60 ? 10 : 1, around = ring < 60 ? 24 : ring < 150 ? 3 : 1;
    float3 out1 = silkPoint(silk, r + reach, spoke) - silkPoint(silk, r - reach, spoke);
    float3 side = silkPoint(silk, r, spoke + around) - silkPoint(silk, r, spoke - around);
    float3 n = normalize(cross(side, out1));
    out.normal = mix(n, float3(0, 1, 0), smoothstep(14.0, 4.0, float(ring)));
    out.position = u.viewProjection * float4(out.world, 1);
    return out;
}

static float sheen(float3 t, float3 h, float p) { float d = dot(t, h); return pow(max(1 - d * d, 0.0), p); }

fragment float4 silkFragment(SilkOut in [[stage_in]], constant Uniforms &u [[buffer(0)]], constant float4 *lights [[buffer(2)]]) {
    float3 w = in.world, ca = u.colorA.rgb, cb = u.colorB.rgb, gold = u.gold.rgb, amb = u.ambient.rgb;
    float2 p = w.xz;
    float far = length(w - u.eye.xyz), h = w.y, r = length(p);
    float3 n = normalize(in.normal), v = normalize(u.eye.xyz - w);
    if (dot(n, v) < 0) n = normalize(n - 1.02 * dot(n, v) * v);
    float3 tx = normalize(float3(1, 0, 0) - n * n.x), tz = normalize(float3(0, 0, 1) - n * n.z);
    tx = normalize(tx + tz * .6);
    tz = cross(n, tx);

    // Shot silk: one colour across, another along.
    float shot = smoothstep(-.55, .75, dot(v, tx) * .9 + dot(n, float3(.35, .1, -.5)));
    float3 base = mix(ca, cb, shot);
    float slub = n2(p * float2(1.3, 34)) * .5 + n2(p.yx * float2(1.1, 41)) * .5;
    base *= .82 + .36 * slub * exp(-far * .05);
    float3 L = normalize(float3(-.55, .62, -.75)), hv = normalize(L + v);
    float df = max(dot(n, L) * .72 + .28, 0.0);
    float sp = (sheen(tx, hv, 46) * .75 + sheen(tz, hv, 70) * .5) * smoothstep(-.1, .5, dot(n, L));
    float deep = smoothstep(-7.0, -.4, h);
    float2 kp = p - float2(-5, -7);
    float key = .16 + 1.25 * exp(-dot(kp, kp) / 150);
    df *= key;
    sp *= key;
    float3 col = base * amb * (df * 1.35 + .04) * mix(.25, 1.0, deep) + mix(base * 3.4, float3(.42, .46, .62), .10) * sp * amb * 1.25 * deep;
    col += cb * pow(1 - max(dot(n, v), 0.0), 4.0) * amb * .9 * deep;

    // Gold thread in fine pairs, with a small motif between them.
    float2 q = float2x2(float2(.7071, .7071), float2(-.7071, .7071)) * p * 1.35;
    float2 fw = fwidth(q) + 1e-4;
    float sx = abs(fract(q.x) - .5);
    float line = (1 - smoothstep(.007, .007 + fw.x * 1.2, abs(.5 - sx - .045))) * min(1.0, .03 / fw.x + .12);
    float2 m = abs(fract(q) - .5);
    float fm = max(fw.x, fw.y);
    float motif = 1 - smoothstep(.040, .040 + fm, length(m * float2(1, .62)));
    motif = max(motif, .8 * (1 - smoothstep(.014, .014 + fm, length(m - float2(.11, .13)))));
    motif *= min(1.0, .04 / fm) * step(.5, fract((floor(q.x) + floor(q.y)) * .5 + .25));
    float zari = clamp(line * .75 + motif * .8, 0.0, 1.0) * exp(-r * .035);
    float gl = sheen(tx, hv, 14) * .5 + .12;
    col = mix(col, gold * amb * (gl * 1.2 * key + df * .30) * mix(.35, 1.0, deep), zari * .40);

    // Light from the pearls, soaking into the silk.
    for (int i = 0; i < LIGHTS; i++) {
        float4 pearl = lights[i];
        if (pearl.w <= 0) continue;
        float3 l = pearl.xyz - w, lc = lights[LIGHTS + i].rgb;
        float d2 = dot(l, l), reach = i == 0 ? 1 : saturate(1 - d2 / 36);
        if (reach <= 0) continue;
        l /= sqrt(d2);
        float a = reach * reach / (1 + d2 * (i == 0 ? .30 : 1.1));
        float3 hh = normalize(l + v);
        col += (base * 2.2 + .012) * lc * max(dot(n, l) * .8 + .2, 0.0) * a * 1.15;
        col += lc * (sheen(tx, hh, 60) + .6 * sheen(tz, hh, 90)) * a * max(dot(n, l) + .15, 0.0) * .13;
        col += gold * lc * zari * a * .55;
        if (i > 0) {
            float s = length(p - pearl.xz);
            col *= 1 - .55 * exp(-s * s / (pearl.w * pearl.w) * 1.6) * smoothstep(1.6, .2, pearl.y - h);
        }
    }
    col += in.shine.rgb * (zari * 1.5 + .018) + gold * in.shine.a;
    col += float3(1, .9, .7) * step(.93, h2(floor(q))) * motif * u.beat.w * exp(-r * .06) * .9;
    col = mix(u.haze.rgb, col, exp(-pow(r * .052, 3.4) - max(far - 14, 0.0) * .018));
    return float4(col, 1);
}

// ---- dust

// Each grain walks to the nearest line of the flower. Done once per flower, not once per frame.
kernel void settleDust(uint id [[thread_position_in_grid]], const device float4 *grains [[buffer(0)]],
                       device float2 *settled [[buffer(1)]], constant float4 &shape [[buffer(2)]]) {
    float4 s = grains[id], c = shape;
    float a = s.y * 6.2832, level = h1(s.z * 5.3 + s.w);
    float2 p = float2(cos(a), sin(a)) * (.5 + 11 * sqrt(s.x));
    if (level <= .90) {
        c.z += step(.58, level) * .62;
        for (int i = 0; i < 4; i++) {
            float e = .02, f = flower(p, c);
            float2 g = float2(flower(p + float2(e, 0), c) - f, flower(p + float2(0, e), c) - f) / e;
            p -= clamp(f * g / (dot(g, g) + .25), -.45, .45);
        }
    }
    settled[id] = p;
}

struct DustOut { float4 position [[position]]; float size [[point_size]]; float4 color; };

vertex DustOut dustVertex(uint id [[vertex_id]], const device float4 *grains [[buffer(3)]],
                          const device float2 *settledA [[buffer(4)]], const device float2 *settledB [[buffer(5)]], texture2d<float> silk [[texture(0)]],
                          constant Uniforms &u [[buffer(0)]], constant float4 *hits [[buffer(1)]], constant float4 *lights [[buffer(2)]]) {
    float4 s = grains[id];
    float T = u.beat.x, a0 = s.y * 6.2832, g = s.z;

    // A loose spiral on the silk.
    float r = 1.5 + 9.5 * pow(s.x, .72);
    float arm = floor(s.y * 3) * 2.0944 + (s.w + h1(s.w * 31 + g) + h1(g * 17 + s.y) - 1.5) * .50 - log(r) * 2.5;
    float a = mix(a0 + u.dust.z * 2.3 * pow(r, -1.1), arm + u.dust.z * .55, step(.3, h1(g + s.x)));
    r *= 1 + .14 * (h1(s.w * 19 + s.x) + h1(g * 23) - 1);
    r *= mix(1.0, .035 + .16 * g, u.dust.w);
    a += u.dust.w * u.dust.w * (5 + 4 * g);
    float2 spiral = float2(cos(a), sin(a)) * r;
    float3 p = float3(spiral.x, 0, spiral.y);
    float lift = 0, bright = 1, age = u.burst.x, back = u.burst.y;

    if (age >= 0) {
        float f = clamp(age / (.7 + 1.1 * s.w), 0.0, 1.0);
        float2 A = settledA[id];
        if (u.morph.x > 0) {
            float m = smoothstep(g * .35, .6 + g * .4, u.morph.x);
            A = mix(A, settledB[id], m);
            lift = 2.2 * m * (1 - m) * (.3 + s.w);
        }
        A = turned(A, u.morph.z);
        float ease = 1 - pow(1 - f, 2.2);
        A += float2(cos(a0 * 7), sin(a0 * 5)) * (1 - f) * (1.2 + 1.6 * h1(g * 9 + s.x));
        float2 b = mix(float2(cos(a0 + 1.4 * (1 - ease)), sin(a0 + 1.4 * (1 - ease))) * length(A) * ease, A, smoothstep(.45, 1.0, f));
        b += (float2(h1(s.x * 91 + g), h1(s.w * 77 + s.y)) - .5) * (.16 + .5 * pow(h1(g * 51), 5.0)) * f;
        p.xz = mix(b, spiral, smoothstep(g * .4, .6 + g * .4, back));
        lift += (1.6 + 5.2 * s.w * s.w * (1 - .55 * sqrt(s.x))) * 4 * f * (1 - f) * (1 - back);
        bright = (1 + .5 * (1 - f)) * smoothstep(.02, .6, f) * (h1(g * 5.3 + s.w) > .90 ? .9 : 1.5);
        bright = mix(bright, 1.0, back);
    }

    float hop = 0;
    float3 flash = 0;
    for (int i = 0; i < int(u.morph.w); i++) {
        float4 e = hits[i];
        float x = length(p.xz - e.xy) - e.z * 6.2;
        float b = e.w * exp(-x * x * 1.3) * exp(-e.z * 1.6);
        hop += b * (.1 + 1.5 * s.w * s.w * s.w);
        flash += hits[HITS + i].rgb * b;
    }
    p.y = silkHeight(silk, p.xz) + .03 + lift + hop;

    // The cloud above the silk before the music and after it.
    float cloud = smoothstep(g * .45, .55 + g * .45, u.dust.x), gather = u.dust.y;
    if (cloud > 0) {
        float z = s.w * 2 - 1, k = sqrt(1 - z * z), cr = pow(s.x, .45);
        float3 c = float3(cos(a0) * k, z, sin(a0) * k) * cr * float3(4.6, 1.5, 4.6);
        c += (float3(h1(s.x * 61 + g), h1(s.y * 47 + s.w), h1(g * 83 + s.x)) - .5) * 1.1;
        c += .5 * float3(sin(c.z * 1.3 + T * .4) + .5 * sin(c.y * 3.1 + c.x), .6 * sin(c.x * 1.1 - T * .3) + .4 * sin(c.z * 2.3), sin(c.x * 1.2 + T * .35) + .5 * sin(c.y * 2.7 - c.z));
        c.xz = turned(c.xz, T * .16 + 1.2 / (cr + .3) * gather * 1.8);
        c *= mix(1.0, .20 + .45 * step(.45, g), gather);
        c.y += mix(3.4, mix(lights[0].y + .1, 1.3, step(.45, g)), gather * gather);
        p = mix(p, c, cloud);
    }

    DustOut out;
    out.position = u.viewProjection * float4(p, 1);
    float depth = out.position.w;
    float size = u.burst.w * (.016 + .026 * pow(h1(s.x * 7 + g), 6.0)) / depth, fade = 1;
    if (size < 1.7) { fade = size * size / 2.89; size = 1.7; }
    out.size = min(size, 26.0);

    float warm = h1(g * 3.1 + s.y), calm = age < 0 ? 1 : back;
    float3 tc = mix(u.gold.rgb * float3(1, .94, .86), mix(u.gold.rgb, float3(1, .95, .85), .72), step(.62, warm));
    tc = mix(tc, float3(.55, .68, 1), step(.86, warm));
    if (age >= 0) {
        float level = h1(g * 5.3 + s.w);
        float3 inner = mix(u.dustIn.rgb, u.dustOut.rgb, smoothstep(3.0, 9.0, length(p.xz)));
        tc = mix(tc, inner, step(.58, level) * step(level, .90) * .72 * smoothstep(.6, 1.8, age) * (1 - back));
    }
    float twinkle = .55 + .45 * sin(T * (2 + 5 * warm) + g * 40);
    float3 lit = .55;
    for (int i = 0; i < LIGHTS; i++) {
        if (lights[i].w <= 0) continue;
        float3 l = lights[i].xyz - p;
        lit += lights[LIGHTS + i].rgb * (i == 0 ? .9 : .7) / (1 + dot(l, l) * (i == 0 ? .22 : 1.3));
    }
    float3 col = tc * lit * twinkle * bright * mix(1.0, .30, cloud * gather * gather) * mix(1.0, .55 + .9 * step(.3, h1(g + s.x)), calm);
    col += flash * 1.3 + tc * u.beat.w * step(.975, s.w) * 3;
    out.color = float4(col * u.burst.z, fade * smoothstep(.4, 2.0, depth));
    return out;
}

fragment float4 dustFragment(DustOut in [[stage_in]], float2 at [[point_coord]]) {
    float d = length(at - .5) * 2;
    return float4(in.color.rgb * exp(-d * d * 3.2) * smoothstep(1.0, .7, d) * in.color.a, 1);
}

// ---- pearls, their glow and their trails

struct PearlOut { float4 position [[position]]; float2 at; int index [[flat]]; };

static PearlOut pearlCorner(uint id, uint index, float grow, constant Uniforms &u, constant float4 *lights) {
    float2 k = float2(id & 1, id >> 1) * 2 - 1;
    float4 pearl = lights[index];
    PearlOut out;
    out.at = k * grow;
    out.index = index;
    out.position = u.viewProjection * float4(pearl.xyz + (u.right.xyz * k.x + u.up.xyz * k.y) * pearl.w * grow, 1);
    return out;
}

vertex PearlOut pearlVertex(uint id [[vertex_id]], uint index [[instance_id]], constant Uniforms &u [[buffer(0)]], constant float4 *lights [[buffer(2)]]) {
    return pearlCorner(id, index, 1.02, u, lights);
}

vertex PearlOut glowVertex(uint id [[vertex_id]], uint index [[instance_id]], constant Uniforms &u [[buffer(0)]], constant float4 *lights [[buffer(2)]]) {
    return pearlCorner(id, index, 7, u, lights);
}

struct PearlPixel { float4 color [[color(0)]]; float depth [[depth(any)]]; };

fragment PearlPixel pearlFragment(PearlOut in [[stage_in]], constant Uniforms &u [[buffer(0)]], constant float4 *lights [[buffer(2)]]) {
    float2 at = in.at;
    float d = dot(at, at), T = u.beat.x;
    if (d > 1) discard_fragment();
    float4 pearl = lights[in.index];
    float3 c = lights[LIGHTS + in.index].rgb, rt = u.right.xyz, up = u.up.xyz, f = cross(rt, up);
    float3 n = rt * at.x + up * at.y + f * sqrt(max(0.0, 1 - d)), v = normalize(u.eye.xyz - pearl.xyz);
    float fr = pow(1 - max(dot(n, v), 0.0), 2.5);
    float2 k = n.xy * 2.2 + float(in.index) * 3 + T * .25;
    float fire = n2(k + n2(k * 2 + T * .3) * 1.5) * .6 + n2(k * 3.1 - T * .4) * .4;
    float3 col;
    if (in.index == 0) {
        col = c * (.7 + 1.5 * fire * fire) * 1.7 + float3(1, .85, .6) * c.r * .5 * smoothstep(.55, .9, fire);
        col *= 1 - .35 * fr;
    } else {
        float3 r = reflect(-v, n);
        float box = smoothstep(.72, .93, dot(r, normalize(float3(-.5, .75, .1))));
        float3 ir = .5 + .5 * cos(6.283 * (fr * .9 + float3(0, .33, .67)) + float(in.index));
        col = c * c * (.35 + .75 * fire) + c * pow(max(dot(n, v), 0.0), 3.0) * .22 + mix(c, ir, .55) * fr * .9 + float3(1, .96, .9) * box * 1.2;
    }
    float4 z = u.viewProjection * float4(pearl.xyz + n * pearl.w, 1);
    PearlPixel out;
    out.color = float4(col, 1);
    out.depth = z.z / z.w;
    return out;
}

fragment float4 glowFragment(PearlOut in [[stage_in]], constant float4 *lights [[buffer(2)]]) {
    float d = length(in.at);
    return float4(lights[LIGHTS + in.index].rgb * (.020 * exp(-d * .95) + .11 * exp(-d * d * .9)) * smoothstep(7.0, 3.0, d), 1);
}

struct TrailOut { float4 position [[position]]; float3 color; float side; };

vertex TrailOut trailVertex(uint id [[vertex_id]], const device float4 *points [[buffer(3)]], constant Uniforms &u [[buffer(0)]]) {
    TrailOut out;
    out.position = u.viewProjection * float4(points[id * 2].xyz, 1);
    out.color = points[id * 2 + 1].rgb;
    out.side = points[id * 2 + 1].a;
    return out;
}

fragment float4 trailFragment(TrailOut in [[stage_in]]) { return float4(in.color * exp(-in.side * in.side * 4), 1); }

// ---- the dark behind it, bloom and film

struct ScreenOut { float4 position [[position]]; float2 uv; };

vertex ScreenOut screenVertex(uint id [[vertex_id]]) {
    float2 p = float2((id << 1) & 2, id & 2);
    ScreenOut out;
    out.position = float4(p * 2 - 1, 1, 1);
    out.uv = float2(p.x, 1 - p.y);
    return out;
}

fragment float4 darkFragment(ScreenOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float2 at = float2(in.uv.x * 2 - 1, 1 - in.uv.y * 2) * float2(u.lens.y, 1);
    float3 f = cross(u.up.xyz, u.right.xyz), d = normalize(f * u.lens.x + u.right.xyz * at.x + u.up.xyz * at.y);
    float g = n2(d.xz * 2.4 + u.beat.x * .02) * n2(d.xy * 4 + 3);
    float3 c = u.haze.rgb * (1 + 1.3 * g) * mix(1.0, .35, smoothstep(0.0, .55, d.y));
    c += (u.colorB.rgb * .22 + .004) * pow(max(dot(d, normalize(float3(-.55, .10, -.75))), 0.0), 7.0) * .55;
    return float4(c, 1);
}

constexpr sampler smooth(filter::linear, address::clamp_to_edge);

static float3 halved(texture2d<float> t, float2 uv) {
    float2 px = 1 / float2(t.get_width(), t.get_height());
    #define AT(x, y) t.sample(smooth, uv + float2(x, y) * px).rgb
    return AT(0, 0) * .25 + (AT(1, 1) + AT(-1, 1) + AT(1, -1) + AT(-1, -1)) * .125 + (AT(2, 0) + AT(-2, 0) + AT(0, 2) + AT(0, -2)) * .0625;
}

fragment float4 brightFragment(ScreenOut in [[stage_in]], texture2d<float> t [[texture(0)]]) {
    float3 c = min(halved(t, in.uv), 9.0);
    return float4(c * smoothstep(.7, 2.2, max3(c.r, c.g, c.b)), 1);
}

fragment float4 halfFragment(ScreenOut in [[stage_in]], texture2d<float> t [[texture(0)]]) { return float4(halved(t, in.uv), 1); }

fragment float4 doubleFragment(ScreenOut in [[stage_in]], texture2d<float> t [[texture(0)]]) {
    float2 px = 1 / float2(t.get_width(), t.get_height()), uv = in.uv;
    return float4((AT(0, 0) * 4 + (AT(1, 0) + AT(-1, 0) + AT(0, 1) + AT(0, -1)) * 2 + AT(1, 1) + AT(-1, 1) + AT(1, -1) + AT(-1, -1)) / 16, 1);
}

fragment float4 filmFragment(ScreenOut in [[stage_in]], constant Uniforms &u [[buffer(0)]], texture2d<float> scene [[texture(0)]], texture2d<float> bloom [[texture(1)]]) {
    float2 uv = in.uv, d = uv - .5;
    float3 c = float3(scene.sample(smooth, uv - d * u.lens.z).r, scene.sample(smooth, uv).g, scene.sample(smooth, uv + d * u.lens.z).b);
    c = (c + bloom.sample(smooth, uv).rgb * .12) * (1.05 + u.lens.w);
    c *= .45 + .55 * pow(16 * uv.x * uv.y * (1 - uv.x) * (1 - uv.y), .25);
    c = clamp((c * (2.51 * c + .03)) / (c * (2.43 * c + .59) + .14), 0.0, 1.0);
    return float4(pow(c, .4545) + (h2(in.position.xy + fract(u.beat.x) * 91) - .5) / 90, 1);
}
"""#
