// Compiled at runtime, like the Multiverse shader, so no Metal Toolchain download is needed.
let haloPassShaderSource = #"""
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float4x4 viewProjection;
    float4 right, up;
    float4 colorA, colorB, colorC, colorD;   // low to high, linear light
    float time, travel, kick, hit, level, pixelScale, burst, unused;
};

struct PostUniforms {
    float2 size;
    float bloom, ca, warp, time, blur, bars;
};

#define TAU 6.28318530718

struct Out {
    float4 position [[position]];
    float3 world;
    float3 color;
    float2 uv;
    float depth;
    float value;
    float pointSize [[point_size]];
};

constexpr sampler history(filter::linear, s_address::clamp_to_edge, t_address::repeat);

// Travel wraps after this distance; every pattern tied to it repeats a whole number of times within it.
constant float lap = 25600.0 / 9.0;
constant float rowLength = lap / (256.0 * 11.0);

static float live(constant float *bands, float x) {
    float f = clamp(x, 0.0, 1.0) * 63.0;
    int i = int(f);
    return mix(bands[i], bands[min(i + 1, 63)], fract(f));
}
// Sound laid down in the distance and carried towards the viewer, so shapes glide instead of flickering in place.
static float carried(texture2d<float> spec, constant Uniforms &u, float x, float back) {
    float2 at = float2(clamp(x, 0.0, 1.0) * 0.984 + 0.008, ((u.travel - max(back, 3.0)) / rowLength + 0.5) / 256.0);
    return spec.sample(history, at, level(0)).r;
}

static float hash(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}
static float noise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float y0 = i.y - 256.0 * floor(i.y / 256.0), y1 = i.y + 1.0 - 256.0 * floor((i.y + 1.0) / 256.0);
    return mix(mix(hash(float2(i.x, y0)), hash(float2(i.x + 1.0, y0)), f.x),
               mix(hash(float2(i.x, y1)), hash(float2(i.x + 1.0, y1)), f.x), f.y);
}
static float rnd(float i) { return fract(sin(i * 12.9898) * 43758.5453); }

static float3 palette(constant Uniforms &u, float x) {
    x = clamp(x, 0.0, 1.0);
    if (x < 0.4) return mix(u.colorA.rgb, u.colorB.rgb, x / 0.4);
    if (x < 0.78) return mix(u.colorB.rgb, u.colorC.rgb, (x - 0.4) / 0.38);
    return mix(u.colorC.rgb, u.colorD.rgb, (x - 0.78) / 0.22);
}
static float3 ringColor(constant Uniforms &u, float x) {
    x = clamp(x, 0.0, 1.0);
    return x < 0.5 ? mix(u.colorA.rgb, u.colorB.rgb, x * 2.0) : mix(u.colorB.rgb, u.colorC.rgb, x * 2.0 - 1.0);
}

constant float2 corners[6] = { {0,0}, {1,0}, {0,1}, {0,1}, {1,0}, {1,1} };
// One triangle strip per row.
static float2 gridUV(uint id, uint row, uint columns, uint rows) {
    return float2(float(id / 2) / float(columns), float(row + (id & 1)) / float(rows));
}

constant float3 sunCentre = float3(0.0, 26.0, -170.0);

// Mountains built from the last few seconds of sound.
vertex Out landVertex(uint id [[vertex_id]], uint row [[instance_id]], constant Uniforms &u [[buffer(0)]], constant float *bands [[buffer(1)]], texture2d<float> spec [[texture(0)]]) {
    float2 uv = gridUV(id, row, 300, 300);
    float q = uv.x - 0.5;
    float x = sign(q) * pow(abs(q) * 2.0, 1.35) * 150.0;
    float z = -uv.y * 230.0 + 8.0;
    float b = pow(clamp((abs(x) - 5.0) / 120.0, 0.0, 1.0), 0.62);
    float pitch = 0.05 + 0.9 * abs(fract(b * 0.95 + noise(float2(b * 9.0, 1.0)) * 0.1) * 2.0 - 1.0);
    float s = mix(carried(spec, u, pitch, z + 226.0), live(bands, pitch), 0.35);
    float h = pow(s, 1.5);
    float valley = smoothstep(4.0, 30.0, abs(x));
    float y = h * (4.0 + 46.0 * valley) * (0.35 + 0.65 * noise(float2(x * 0.09, (z - u.travel) * 0.09))) + valley * 2.0;
    Out out;
    out.world = float3(x, y - 3.0, z);
    out.depth = -z;
    out.position = u.viewProjection * float4(out.world, 1.0);
    return out;
}

fragment float4 landFragment(Out in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float along = (in.world.z - u.travel) * 0.36;
    float lz = abs(fract(along) - 0.5) * 2.0, fz = fwidth(along) * 2.0;
    float line = 1.0 - smoothstep(0.0, fz * 1.6 + 0.05, 1.0 - lz);
    float lx = abs(fract(in.world.x * 0.16) - 0.5) * 2.0, fx = fwidth(in.world.x * 0.16) * 2.0;
    line = max(line, (1.0 - smoothstep(0.0, fx * 1.4 + 0.02, 1.0 - lx)) * 0.4);
    float height = clamp((in.world.y + 3.0) / 24.0, 0.0, 1.0);
    float3 c = palette(u, height * 1.15 + 0.04);
    float3 o = c * (0.012 + 0.09 * height) + c * line * (0.4 + 3.2 * height + 1.1 * u.kick * exp(-in.depth * 0.02));
    o *= exp(-in.depth * 0.0085);
    o += u.colorB.rgb * (1.0 - exp(-in.depth * 0.006)) * 0.08;
    return float4(o, 1.0);
}

vertex Out ringVertex(uint id [[vertex_id]], uint row [[instance_id]], constant Uniforms &u [[buffer(0)]]) {
    float2 uv = gridUV(id, row, 220, 20);
    float a = uv.x * TAU, t = uv.y * TAU;
    float3 p = float3(cos(a) * (26.0 + 1.9 * cos(t)), sin(a) * (26.0 + 1.9 * cos(t)), 1.9 * sin(t));
    Out out;
    out.world = p;
    out.position = u.viewProjection * float4(sunCentre + p * (1.0 + 0.05 * u.kick), 1.0);
    return out;
}

fragment float4 ringFragment(Out in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float x = 0.5 + (in.world.x - in.world.y) / 74.0;
    return float4(ringColor(u, x) * (3.2 + 3.2 * u.kick), 1.0);
}

vertex Out barVertex(uint id [[vertex_id]], uint bar [[instance_id]], constant Uniforms &u [[buffer(0)]], constant float *bands [[buffer(1)]]) {
    float a = float(bar) / 180.0 * TAU + u.time * 0.12;
    float m = abs(fract(float(bar) / 60.0) - 0.5) * 2.0;
    float s = live(bands, 0.06 + 0.84 * m);
    float len = 1.0 + 27.0 * s * s;
    float2 outward = float2(cos(a), sin(a)), across = float2(-outward.y, outward.x);
    float2 c = corners[id];
    float2 p = outward * (30.0 + c.y * len) + across * (c.x - 0.5) * 0.62;
    Out out;
    out.position = u.viewProjection * float4(sunCentre + float3(p * (1.0 + 0.05 * u.kick), 0.0), 1.0);
    out.color = ringColor(u, (sin(a - 0.8) + 1.0) / 2.0) * (0.7 + 2.6 * s);
    return out;
}

fragment float4 solidFragment(Out in [[stage_in]]) { return float4(in.color, 1.0); }

// Soft backlight behind the ring, then the eight orbiting orbs.
vertex Out sunVertex(uint id [[vertex_id]], uint index [[instance_id]], constant Uniforms &u [[buffer(0)]]) {
    float2 c = corners[id] - 0.5;
    float3 centre;
    float size;
    Out out;
    if (index == 0) {
        centre = sunCentre + float3(0.0, 0.0, -20.0);
        size = 190.0;
        out.color = u.colorB.rgb * (0.35 + 0.4 * u.kick + 0.5 * u.level);
        out.value = 0.0;
    } else {
        float i = float(index - 1);
        float a = i / 8.0 * TAU + u.time * 0.5, r = 63.0 + 5.0 * u.hit;   // clear of the longest spike, which ends at 58
        centre = sunCentre + float3(cos(a) * r, sin(a) * r, 0.0);
        size = (index % 2 ? 3.6 : 5.0) * (1.0 + 0.5 * u.kick);
        out.color = ringColor(u, i / 7.0) * 2.4;
        out.value = 1.0;
    }
    out.uv = c * 2.0;
    out.position = u.viewProjection * float4(centre + (u.right.xyz * c.x + u.up.xyz * c.y) * size, 1.0);
    return out;
}

fragment float4 sunFragment(Out in [[stage_in]]) {
    float r = length(in.uv);
    if (r > 1.0) discard_fragment();
    float glow = in.value > 0.5 ? smoothstep(1.0, 0.85, r) : exp(-r * r * 9.0) * 0.7 + pow(1.0 - r, 2.0) * 0.18;
    return float4(in.color * glow, 1.0);
}

vertex Out starVertex(uint id [[vertex_id]], constant Uniforms &u [[buffer(0)]]) {
    float i = float(id);
    float z = -fract(rnd(i) - u.travel * 7.0 / lap) * lap / 7.0;
    float3 p = float3((rnd(i + 1.3) - 0.5) * 460.0, 8.0 + rnd(i + 2.7) * 190.0, z);
    float b = (0.25 + 1.6 * pow(rnd(i + 3.1), 4.0)) * (1.0 + u.kick);
    Out out;
    out.position = u.viewProjection * float4(p, 1.0);
    out.color = float3(b * 0.8, b * 0.7, b * 1.3);
    float size = (0.25 + 0.5 * rnd(i + 4.9)) * u.pixelScale / max(0.01, out.position.w);
    out.color *= min(1.0, size * size / 4.0);
    out.pointSize = clamp(size, 2.0, 120.0);
    return out;
}

vertex Out burstVertex(uint id [[vertex_id]], constant Uniforms &u [[buffer(0)]]) {
    float i = float(id);
    float e = 1.0 - pow(2.0, -10.0 * clamp(u.burst / 2.0, 0.0, 1.0));
    float a = rnd(i) * TAU, r = 26.0 + (pow(rnd(i + 1.3), 2.0) * 130.0 + 4.0) * e;
    float3 p = sunCentre + float3(cos(a + e * 0.5) * r, sin(a + e * 0.5) * r, (rnd(i + 2.7) - 0.3) * 110.0 * e);
    float fade = 1.0 - clamp(u.burst / 1.8, 0.0, 1.0);
    Out out;
    out.position = u.viewProjection * float4(p, 1.0);
    out.color = ringColor(u, (sin(a - 0.8) + 1.0) / 2.0) * fade * (0.4 + 2.4 * pow(rnd(i + 3.1), 3.0)) * 1.6;
    float size = (0.3 + 0.7 * rnd(i + 4.9)) * u.pixelScale / max(0.01, out.position.w);
    out.color *= min(1.0, size * size / 4.0);
    out.pointSize = clamp(size, 2.0, 120.0);
    return out;
}

fragment float4 pointFragment(Out in [[stage_in]], float2 at [[point_coord]]) {
    float r = length(at - 0.5) * 2.0;
    if (r > 1.0) discard_fragment();
    return float4(in.color * exp(-r * r * 4.0), 1.0);
}

// Inside the ring: a tunnel of sound.
vertex Out tunnelVertex(uint id [[vertex_id]], uint row [[instance_id]], constant Uniforms &u [[buffer(0)]], constant float *bands [[buffer(1)]], texture2d<float> spec [[texture(0)]]) {
    float2 uv = gridUV(id, row, 360, 420);
    float z = -uv.y * 260.0 + 6.0;
    float m = abs(fract(uv.x * 3.0) - 0.5) * 2.0;
    float s = mix(carried(spec, u, 0.04 + 0.86 * m, z + 254.0), live(bands, 0.04 + 0.86 * m), 0.4);
    float h = s * s;
    float a = uv.x * TAU + z * 0.012 + u.time * 0.35;
    float r = 15.0 - h * 9.5;
    float2 bend = float2(sin(z * 0.021 + u.time * 0.8), cos(z * 0.017 + u.time * 0.66)) * (-z) * 0.05;
    Out out;
    out.position = u.viewProjection * float4(cos(a) * r + bend.x, sin(a) * r + bend.y, z, 1.0);
    out.uv = uv;
    out.depth = -z;
    out.value = h;
    return out;
}

fragment float4 tunnelFragment(Out in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float q = fract((u.travel + in.depth) * 0.45);
    float ring = smoothstep(0.0, 0.07, q) * smoothstep(0.34, 0.2, q);
    float s = fract(in.uv.x * 108.0);
    float slot = smoothstep(0.0, 0.12, s) * smoothstep(1.0, 0.88, s);
    float h = in.value;
    float3 c = palette(u, h * 1.25 + 0.08 + 0.18 * sin(in.depth * 0.03 - u.time * 2.0));
    float3 o = c * (ring * slot) * (0.18 + 5.2 * h * h + 0.9 * u.kick * exp(-in.depth * 0.03)) + c * 0.012;
    o *= smoothstep(0.0, 14.0, in.depth) * exp(-in.depth * 0.0065);
    o += mix(u.colorC.rgb, float3(1.0), 0.3) * smoothstep(150.0, 260.0, in.depth) * 1.6;
    return float4(o, 1.0);
}

vertex Out screenVertex(uint id [[vertex_id]]) {
    float2 uv = float2((id << 1) & 2, id & 2);
    Out out;
    out.position = float4(uv * 2.0 - 1.0, 0.0, 1.0);
    out.uv = float2(uv.x, 1.0 - uv.y);
    return out;
}

constexpr sampler smooth(filter::linear, address::clamp_to_edge);

fragment float4 brightFragment(Out in [[stage_in]], texture2d<float> scene [[texture(0)]]) {
    float2 px = 1.0 / float2(scene.get_width(), scene.get_height());
    float3 c = 0.0;
    for (int x = -1; x <= 1; x += 2)
        for (int y = -1; y <= 1; y += 2) c += scene.sample(smooth, in.uv + float2(x, y) * px).rgb * 0.25;
    float l = max(c.r, max(c.g, c.b));
    return float4(c * smoothstep(0.75, 2.4, l) / (1.0 + 0.06 * l), 1.0);
}

static float3 aces(float3 x) {
    const float3x3 i = float3x3(float3(0.59719, 0.076, 0.0284), float3(0.35458, 0.90834, 0.13383), float3(0.04823, 0.01566, 0.83777));
    const float3x3 o = float3x3(float3(1.60475, -0.10208, -0.00327), float3(-0.53108, 1.10813, -0.07276), float3(-0.07367, -0.00605, 1.07602));
    x = i * x;
    x = (x * (x + 0.0245786) - 0.000090537) / (x * (0.983729 * x + 0.432951) + 0.238081);
    return clamp(o * x, 0.0, 1.0);
}

static float3 lit(float2 uv, constant PostUniforms &p, texture2d<float> scene, texture2d<float> near, texture2d<float> far) {
    float3 c = scene.sample(smooth, uv).rgb + (near.sample(smooth, uv).rgb * 0.55 + far.sample(smooth, uv).rgb * 0.85) * p.bloom;
    float3 streak = 0.0;
    for (int i = -6; i <= 6; i++) streak += far.sample(smooth, uv + float2(float(i) * 0.022, 0.0)).rgb * exp(-float(i * i) / 14.0);
    return c + streak * 0.07 * float3(1.0, 0.5, 0.4);
}

fragment float4 compositeFragment(Out in [[stage_in]], constant PostUniforms &p [[buffer(0)]],
                                  texture2d<float> scene [[texture(0)]], texture2d<float> near [[texture(1)]], texture2d<float> far [[texture(2)]]) {
    float2 q = in.uv - 0.5;
    float r2 = dot(q, q);
    q *= 1.0 + p.warp * r2;
    float2 e = q * r2 * p.ca;
    float3 c = float3(lit(q + e + 0.5, p, scene, near, far).r, lit(q + 0.5, p, scene, near, far).g, lit(q - e + 0.5, p, scene, near, far).b);
    if (p.blur > 0.0) {
        // Speed smears the edges of the picture and leaves the middle sharp.
        float smear = p.blur * smoothstep(0.02, 0.3, r2);
        float start = hash(in.position.xy) - 0.5;
        for (int i = 1; i < 7; i++) c += lit(q * (1.0 - smear * (float(i) + start) / 6.0) + 0.5, p, scene, near, far);
        c /= 7.0;
    }
    c *= 1.05;
    c *= 1.0 - 0.8 * smoothstep(0.12, 0.62, r2 * 1.15);
    c = aces(c * 1.05);
    float l = dot(c, float3(0.2126, 0.7152, 0.0722));
    c = pow(max(mix(float3(l), c, 1.14), 0.0), float3(1.0 / 2.2));
    // Cinema bars for the big moments.
    c *= smoothstep(0.0, 0.002, 0.5 - 0.115 * p.bars - abs(in.uv.y - 0.5) + 0.002);
    float grain = hash(in.position.xy + fract(p.time * 7.13) * 917.0) - 0.5;
    return float4(c + grain * 0.03 * (1.0 - 0.6 * l), 1.0);
}
"""#
