// Compiled together with haloPassShaderSource, which holds the shared helpers.
let palaceShaderSource = #"""

// Must match PalaceUniforms and PalaceMotion in PalaceMotion.swift.
struct Palace {
    float4 figure;          // x, y, roll, lean
    float4 turn;            // axis x and y, angle, lift
    float4 cross;           // way the other shaft leads off, how far this one has parted
    float2 bend;
    float travel, speed;
    float stream, firstLevel, scatter, distance;
    float pivot, crossPivot, wind, grow;
};
// Turn, push towards the shaft, how many storeys it has grown, seed.
constant int roomColumns = 12;      // four sides, three deep
constant int roomLevels = 20;
constant int roomParts = 24;
constant float roomSize = 14.0;
constant float storey = 3.3;
constant float shaftLength = 280.0;

struct RoomOut {
    float4 position [[position]];
    float3 normal;
    float3 room;            // position inside the room
    float3 light;           // from this point to the room's lamp
    float2 face;            // position on the face, in units
    float depth;
    float glow [[flat]];
    float tint [[flat]];
    int material [[flat]];  // 0 dark wood, 1 mat, 2 walls with windows, 3 lantern, 4 roof
};

constant float3 cubeNormals[6] = { {1,0,0}, {-1,0,0}, {0,1,0}, {0,-1,0}, {0,0,1}, {0,0,-1} };

static float3 cubeCorner(uint id, thread float3 &normal, thread float2 &face) {
    normal = cubeNormals[id / 6];
    float2 c = corners[id % 6] * 2.0 - 1.0;
    face = c;
    if (id < 12) return float3(normal.x, c.x, c.y);
    if (id < 24) return float3(c.x, normal.y, c.y);
    return float3(c.x, c.y, normal.z);
}

// The shaft curves with the direction of the fall; near the camera it stays put.
static float3 curved(float3 p, constant Palace &palace) {
    float d = max(0.0, -p.z);
    return float3(p.xy + palace.bend * d * d, p.z);
}

static float3 warmth(constant Uniforms &u, float tint) {
    return tint < 0.5 ? mix(u.colorB.rgb, u.colorC.rgb, tint * 2.0) : mix(u.colorC.rgb, u.colorD.rgb, tint * 2.0 - 1.0);
}

static float bandGlow(constant float *bands, float depth, float seed) {
    float s = live(bands, clamp(1.0 - depth / 170.0, 0.0, 1.0) * 0.8 + seed * 0.2);
    return 0.3 + 1.9 * s * s;
}

struct Part { float3 centre, half_; int material; };

// A tower block: walls, an eave under every storey, corner posts, a stepped roof and a few lanterns.
static Part roomPart(int k, float3 h, float seed) {
    float s = k % 2 ? 1.0 : -1.0;
    if (k == 0) return { float3(0), h, 2 };
    if (k == 1) return { float3(0, h.y + 0.3, 0), float3(h.x + 1.5, 0.3, h.z + 1.5), 4 };
    if (k == 2) return { float3(0, h.y + 1.6, 0), float3(h.x * 0.66, 1.1, h.z * 0.66), 0 };
    if (k == 3) return { float3(0, h.y + 2.9, 0), float3(h.x * 0.66 + 1.2, 0.25, h.z * 0.66 + 1.2), 4 };
    if (k == 4) return { float3(0, -h.y - 0.3, 0), float3(h.x + 0.8, 0.35, h.z + 0.8), 0 };
    if (k < 9) return { float3((k < 7 ? 1.0 : -1.0) * h.x, 0, s * h.z), float3(0.32, h.y, 0.32), 0 };
    if (k < 16) {
        float y = -h.y + float(k - 8) * storey;
        return { float3(0, y, 0), y < h.y - 1.0 ? float3(h.x + 0.75, 0.13, h.z + 0.75) : float3(0), 0 };
    }
    float y = -h.y + (floor(rnd(seed * 91.0 + float(k)) * floor(h.y * 2.0 / storey)) + 0.72) * storey;
    float x = (rnd(seed * 57.0 + float(k) * 3.1) * 2.0 - 1.0) * (h.x - 0.8);
    return { float3(x, y, h.z + 0.6), rnd(seed * 23.0 + float(k)) < 0.55 ? float3(0.24, 0.4, 0.24) : float3(0), 3 };
}

static float3 turned(float3 v, constant Palace &palace) {
    float3 axis = float3(palace.turn.xy, 0.0);
    float c = cos(palace.turn.z), s = sin(palace.turn.z);
    return v * c + cross(axis, v) * s + axis * dot(axis, v) * (1.0 - c);
}
// The bend of the shaft, then the quarter turn of the whole palace about the runner.
static float3 placed(float3 p, constant Palace &palace) {
    p = curved(p, palace);
    if (palace.turn.z == 0.0 && palace.turn.w == 0.0) return p;
    return turned(p - float3(0, 0, palace.pivot), palace) + float3(0, 0, palace.pivot + palace.turn.w);
}
// Blocks standing in the other shaft shrink out of its way.
static float room(float3 centre, float seed, constant Palace &palace) {
    float grown = smoothstep(0.5 * seed, 0.5 * seed + 0.5, palace.grow);
    if (palace.cross.w <= 0.0) return grown;
    float3 from = centre - float3(0, 0, palace.crossPivot), way = palace.cross.xyz;
    float t = dot(from, way);
    float aside = max(abs(from.z), abs(dot(from, float3(-way.y, way.x, 0.0))));
    float inside = (1.0 - smoothstep(24.0, 34.0, aside)) * smoothstep(-18.0, -9.0, t);
    return grown * (1.0 - palace.cross.w * inside);
}

static RoomOut roomOut(float3 world, float3 normal, constant Uniforms &u, constant Palace &palace) {
    RoomOut out;
    world = placed(world, palace);
    out.position = u.viewProjection * float4(world, 1.0);
    out.normal = normal;
    out.depth = palace.turn.z == 0.0 ? max(0.0, -world.z) : length(world);
    return out;
}

vertex RoomOut roomVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Uniforms &u [[buffer(0)]],
                          constant float *bands [[buffer(1)]], constant Palace &palace [[buffer(2)]], constant float4 *rooms [[buffer(3)]]) {
    int index = int(instance) / roomParts, k = int(instance) % roomParts;
    // Nearest level first, so what it hides is never shaded.
    int column = index % roomColumns, level = (index / roomColumns + int(palace.firstLevel)) % roomLevels;
    float4 block = rooms[level * roomColumns + column];
    float z = palace.travel - float(level) * roomSize;
    z -= shaftLength * ceil((z - roomSize * 1.5) / shaftLength);

    // Far off, eaves, posts and lanterns are smaller than a pixel; the walls and roof carry the block.
    if ((k > 3 && z < -150.0) || (k > 8 && z < -95.0)) {
        RoomOut none = {};
        none.position = float4(0, 0, -1, 1);
        return none;
    }

    // Sizes come in whole storeys, so every block is a building of its own.
    float seed = block.w, layer = float(column / 4);
    float3 h = float3(4.0 + floor(rnd(seed * 311.0) * 4.0) * 1.1, storey * (2.0 + floor(rnd(seed * 173.0) * 2.0) + block.z), 4.0 + 4.0 * rnd(seed * 97.0));
    float a = float(column % 4) * TAU / 4.0;
    float3 inward = float3(-cos(a), -sin(a), 0.0), along = float3(-sin(a), cos(a), 0.0);
    float3 up = cos(block.x) * float3(0, 0, 1) + sin(block.x) * along;
    float3 side = cross(up, inward);
    float away = 22.0 + layer * 21.0 + 9.0 * rnd(seed * 41.0) + h.z - block.y;
    float3 centre = -inward * away + along * (rnd(seed * 67.0) - 0.5) * (60.0 + layer * 52.0) + float3(0, 0, z + 6.0 * rnd(seed * 29.0));

    // Leave out blocks that are out of the picture; a turn has twice as many of them.
    float4 middle4 = u.viewProjection * float4(placed(centre, palace), 1.0);
    float reach = length(h) + 5.0;
    float2 widen = float2(length(float3(u.viewProjection[0].x, u.viewProjection[1].x, u.viewProjection[2].x)),
                          length(float3(u.viewProjection[0].y, u.viewProjection[1].y, u.viewProjection[2].y)));
    if (middle4.w < -reach || any(abs(middle4.xy) > middle4.w + reach * (widen + 1.0))) {
        RoomOut none = {};
        none.position = float4(0, 0, -1, 1);
        return none;
    }

    Part part = roomPart(k, h, seed);
    float3 normal; float2 face;
    float3 c = cubeCorner(id, normal, face);
    float3 local = part.centre + c * part.half_;
    float size = room(centre, fract(seed * 5.7), palace);
    float3 facing = side * normal.x + up * normal.y + inward * normal.z;
    RoomOut out = roomOut(centre + (side * local.x + up * local.y + inward * local.z) * size, facing, u, palace);
    // Faces turned away are never seen on closed boxes.
    float3 middle = part.centre + normal * part.half_;
    float3 spot = centre + (side * middle.x + up * middle.y + inward * middle.z) * size;
    facing.z += 2.0 * max(0.0, -spot.z) * dot(palace.bend, facing.xy);
    if (size < 0.02 || dot(placed(spot, palace), turned(facing, palace)) > 3.0) out.position = float4(0, 0, -1, 1);
    out.room = local;
    out.light = normal * 2.4;
    // Across the wall, then up it.
    out.face = id < 12 ? float2(face.y, face.x) * part.half_.zy : id < 24 ? face * part.half_.xz : face * part.half_.xy;
    out.normal = normal;
    out.material = part.material;
    out.tint = fract(block.w * 7.31);
    out.glow = bandGlow(bands, -z, fract(block.w * 3.7));
    return out;
}

// Walkways crossing the shaft, always clear of the falling runner.
vertex RoomOut bridgeVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Uniforms &u [[buffer(0)]],
                            constant float *bands [[buffer(1)]], constant Palace &palace [[buffer(2)]], constant float4 *rooms [[buffer(3)]]) {
    int level = int(instance) / 24, k = int(instance) % 24;
    float seed = rooms[level * roomColumns].w;
    float z = palace.travel - float(level) * roomSize - 7.0;
    z -= shaftLength * ceil((z - roomSize) / shaftLength);
    float a = floor(seed * 4.0) * TAU / 4.0;
    float3 along = float3(cos(a), sin(a), 0), side = float3(-sin(a), cos(a), 0), up = float3(0, 0, 1);

    float3 at, h;
    int material = 0;
    if (k == 0) { at = float3(0); h = float3(23, 1.7, 0.22); material = 1; }
    else if (k < 3) { at = float3(0, k == 1 ? 1.7 : -1.7, 1.9); h = float3(23, 0.12, 0.12); }
    else if (k < 5) { at = float3(0, k == 3 ? 1.7 : -1.7, -0.35); h = float3(23, 0.22, 0.22); }
    else if (k < 21) { at = float3((float((k - 5) / 2) - 3.5) * 5.6, k % 2 ? 1.7 : -1.7, 0.9); h = float3(0.14, 0.14, 1.1); }
    else { at = float3((float(k) - 22.0) * 11.0, 1.7, 2.7); h = float3(0.42, 0.42, 0.65); material = 3; }
    if (fract(seed * 5.3) > 0.28) h = float3(0);
    h *= palace.grow * (1.0 - palace.cross.w * (1.0 - smoothstep(30.0, 45.0, abs(z - palace.crossPivot))));

    float3 normal; float2 face;
    float3 local = at + cubeCorner(id, normal, face) * h;
    float shift = (fract(seed * 9.1) < 0.5 ? -1.0 : 1.0) * (14.0 + 4.5 * fract(seed * 17.0));
    RoomOut out = roomOut(along * local.x + side * (local.y + shift) + up * local.z + float3(0, 0, z), normal, u, palace);
    out.room = local;
    out.light = float3(round(local.x / 11.0) * 11.0, 1.7, 3.2) - local;
    out.face = id < 12 ? face * h.yz : id < 24 ? face * h.xz : face * h.xy;
    out.material = material;
    out.tint = 0.5;
    out.glow = bandGlow(bands, -z, 0.5) * 0.12;
    return out;
}

// One minus the coverage of thin repeating bars, kept even at any distance.
static float bars(float x, float spacing, float width) {
    float p = x / spacing, w = fwidth(p);
    float d = abs(fract(p - 0.5) - 0.5);
    float line = 1.0 - smoothstep(width - w, width + w, d);
    return 1.0 - mix(line, width * 2.0, smoothstep(0.25, 0.7, w));
}

static float3 abyss(constant Uniforms &u) { return u.colorB.rgb * (0.05 + 0.08 * u.level + 0.07 * u.kick); }

fragment float4 roomFragment(RoomOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float3 lamp = u.colorA.rgb;
    float3 n = normalize(in.normal);
    float reach = length(in.light);
    float lit = (0.25 + 0.75 * max(0.0, dot(n, in.light / max(reach, 0.01)))) * 26.0 / (12.0 + reach * reach);
    float glow = in.glow * (1.0 + 0.25 * u.kick);
    float3 c;
    if (in.material == 2) {
        float3 wood = float3(0.115);
        if (abs(n.y) > 0.5) {
            c = wood * 0.05;
        } else {
            // Rows of square windows, some lit, each with its own cross bars.
            float2 g = float2(in.face.x / 1.9 + 40.5, in.room.y / storey + 40.0);
            float2 cell = floor(g), w = abs(fract(g) - 0.5), soft = fwidth(g) + 0.01;
            float far = smoothstep(0.25, 0.8, max(soft.x, soft.y));
            float2 pane = 1.0 - smoothstep(float2(0.36, 0.27), float2(0.36, 0.27) + soft, w);
            float2 bar = smoothstep(float2(0.018, 0.03), float2(0.018, 0.03) + soft, w);
            float inside = pane.x * pane.y * mix(1.0, bar.x * bar.y, 0.85);
            float key = rnd(cell.x * 3.1 + cell.y * 17.7 + in.tint * 531.0 + dot(n, float3(3.0, 0.0, 7.0)));
            float lit_ = step(0.52, key);
            // Lit windows flare with their own part of the sound.
            float3 warm = key > 0.93 ? u.colorC.rgb : mix(u.colorA.rgb, u.colorD.rgb, 0.25 * fract(key * 19.0));
            c = warm * glow * (0.9 + 2.0 * fract(key * 7.0)) * mix(inside * lit_, 0.17, far);
            c += wood * (u.colorC.rgb * (0.45 + 0.35 * glow) + u.colorA.rgb * 0.12 * glow) * (1.0 - inside) * (0.6 + 0.4 * abs(n.z));
        }
    } else if (in.material == 3) {
        float ribs = 0.65 + 0.35 * bars(in.face.y, 0.3, 0.12);
        c = u.colorA.rgb * (0.9 + 1.3 * glow) * ribs * (0.75 + 0.5 * abs(n.z));
    } else {
        if (in.material == 4) lamp = mix(u.colorD.rgb, u.colorC.rgb, 0.5) * 0.55;
        float3 base = float3(0.15, 0.145, 0.14);
        if (in.material == 1) {
            base = float3(0.40, 0.39, 0.36) * (0.35 + 0.65 * bars(in.face.x, 4.6, 0.02) * bars(in.face.y, 6.5, 0.014));
        } else if (in.material == 4) {
            base = float3(0.21) * (0.35 + 0.65 * bars(in.face.x, 0.62, 0.12));
        } else {
            base *= 0.8 + 0.4 * noise(float2(in.face.x * 1.5, in.face.y * 1.5));
        }
        c = base * lamp * (0.06 + 0.45 * glow) * lit * 1.5 + base * u.colorD.rgb * (0.05 + 0.05 * u.kick);
    }
    float fog = 1.0 - exp(-in.depth * 0.0105 - in.depth * in.depth * 0.00003);
    c = mix(c, abyss(u), fog);
    // Rooms swing past the lens; let them fade instead of popping.
    return float4(c * smoothstep(-2.0, 6.0, in.depth + 4.0), 1.0);
}

// Light at the bottom that never gets closer.
vertex Out abyssVertex(uint id [[vertex_id]], constant Uniforms &u [[buffer(0)]], constant Palace &palace [[buffer(2)]]) {
    float2 c = corners[id] * 2.0 - 1.0;
    float3 centre = float3(0, 0, -262.0);
    Out out;
    out.uv = c;
    out.position = u.viewProjection * float4(placed(centre + float3(c * 95.0 * palace.grow, 0.0), palace), 1.0);
    return out;
}
fragment float4 abyssFragment(Out in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float r = length(in.uv);
    if (r > 1.0) discard_fragment();
    // A lit courtyard at the bottom of the fall, with its haze.
    float2 q = abs(in.uv);
    float court = (1.0 - smoothstep(0.17, 0.18, max(q.x, q.y))) * (0.45 + 0.55 * step(0.012, abs(fract(in.uv.x * 11.0) - 0.5) * 0.09) * step(0.012, abs(fract(in.uv.y * 11.0) - 0.5) * 0.09));
    float haze = exp(-r * r * 9.0) * (1.0 - r);
    float3 light = mix(u.colorD.rgb, u.colorA.rgb, 0.5);
    return float4(light * (court * 2.6 + haze * 1.3) * (0.6 + 0.8 * u.level + 0.8 * u.kick), 1.0);
}

// Strings of small gold lights hung down the walls, drawn out by the speed.
vertex Out lightVertex(uint id [[vertex_id]], uint index [[instance_id]], constant Uniforms &u [[buffer(0)]],
                       constant float *bands [[buffer(1)]], constant Palace &palace [[buffer(2)]]) {
    float string = float(index / 40), k = float(index % 40);
    float a = floor(rnd(string) * 4.0) * TAU / 4.0;
    float2 outward = float2(cos(a), sin(a)), along = float2(-sin(a), cos(a));
    float2 at = outward * (15.0 + 34.0 * rnd(string + 0.7)) + along * (rnd(string + 1.9) - 0.5) * 60.0;
    float z = palace.travel - (k + rnd(string + 3.1)) * shaftLength / 40.0;
    z -= shaftLength * ceil((z - 4.0) / shaftLength);
    float2 c = corners[id];
    float size = 0.32 + 0.0022 * -z;
    Out out;
    out.position = u.viewProjection * float4(placed(float3(at + along * (c.x - 0.5) * size, z - (c.y - 0.5) * (size + palace.speed * 0.012)), palace), 1.0);
    out.uv = c;
    float s = live(bands, fract(string * 0.377));
    out.color = mix(u.colorA.rgb, u.colorD.rgb, step(0.8, rnd(string + 5.3)) * 0.8) * (0.7 + 3.2 * s + 1.2 * u.kick) * palace.grow * exp(z * 0.006) * smoothstep(2.0, 12.0, -z);
    return out;
}
fragment float4 lightFragment(Out in [[stage_in]]) {
    float2 p = in.uv * 2.0 - 1.0;
    float f = max(0.0, 1.0 - p.x * p.x) * max(0.0, 1.0 - p.y * p.y);
    return float4(in.color * f * f, 1.0);
}

// Dust and embers rushing past; they are what makes the fall felt.
vertex Out windVertex(uint id [[vertex_id]], uint index [[instance_id]], constant Uniforms &u [[buffer(0)]], constant Palace &palace [[buffer(2)]]) {
    float i = float(index);
    float a = rnd(i) * TAU, r = 2.5 + 17.0 * sqrt(rnd(i + 1.7));
    float z = 4.0 - fract(rnd(i + 2.3) - palace.wind / shaftLength * 2.0) * shaftLength * 0.5;
    float2 c = corners[id];
    float length_ = palace.speed * 0.045 * (0.5 + rnd(i + 5.1));
    float2 across = float2(-sin(a), cos(a)) * (c.x - 0.5) * 0.05;
    Out out;
    out.position = u.viewProjection * float4(curved(float3(float2(cos(a), sin(a)) * r + across, z - c.y * length_), palace), 1.0);
    out.uv = c;
    out.color = mix(u.colorD.rgb, float3(1.0), 0.3) * (0.15 + 0.9 * pow(rnd(i + 3.9), 3.0)) * smoothstep(112.0, 60.0, -z) * smoothstep(0.0, 8.0, -z);
    return out;
}
fragment float4 windFragment(Out in [[stage_in]]) {
    return float4(in.color * (1.0 - abs(in.uv.x * 2.0 - 1.0)) * sin(in.uv.y * 3.14159), 1.0);
}

// ---- The Lantern Runner ----

static float2x2 turn(float a) { return float2x2(cos(a), sin(a), -sin(a), cos(a)); }
static float softMin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}
static float limb(float3 p, float3 a, float3 b, float ra, float rb) {
    float3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - mix(ra, rb, h);
}

constant float3 lanternAt = float3(1.02, -0.62, -0.1);
constant float3 swordHand = float3(-0.96, -0.68, 0.0);

// Body frame: head towards -y, feet towards +y, back towards +z. Returns distance and what was hit:
// 0 cloak, 1 skin, 2 hair, 3 trousers, 4 ribbon, 5 lantern, 6 lining.
static float2 runner(float3 p, float t, float stream) {
    float2 hit = float2(1e3, 0.0);
    float flutter = sin(t * 9.0);
    #define ADD(d, m) { float dd = (d); if (dd < hit.x) hit = float2(dd, m); }

    float head = length((p - float3(0, -0.80, 0.0)) * float3(1.08, 0.92, 1.0)) - 0.155;
    ADD(head, 1.0);
    // Short dark hair with a tied tail blown back.
    float hair = length((p - float3(0, -0.79, 0.05)) * float3(1.0, 0.95, 1.0)) - 0.175;
    hair = softMin(hair, limb(p, float3(0, -0.74, 0.2), float3(0.05 * flutter, -0.30, 0.42), 0.075, 0.015), 0.05);
    ADD(hair, 2.0);

    float body = limb(p, float3(0, -0.52, 0), float3(0, 0.05, 0), 0.17, 0.13);
    body = softMin(body, limb(p, float3(-0.2, -0.52, 0), float3(0.2, -0.52, 0), 0.09, 0.09), 0.08);
    // Arms spread against the wind, the right one holding the lantern out.
    float wave = 0.05 * sin(t * 5.0);
    body = softMin(body, limb(p, float3(-0.22, -0.52, 0), float3(-0.56, -0.36, -0.08), 0.08, 0.075), 0.05);
    body = softMin(body, limb(p, float3(-0.56, -0.36, -0.08), float3(-0.90, -0.62 + wave, 0.0), 0.085, 0.10), 0.04);
    body = softMin(body, limb(p, float3(0.22, -0.52, 0), float3(0.58, -0.44, -0.08), 0.08, 0.075), 0.05);
    body = softMin(body, limb(p, float3(0.58, -0.44, -0.08), float3(0.92, -0.74, -0.06), 0.085, 0.10), 0.04);
    ADD(body, 0.0);
    ADD(length(p - float3(-0.96, -0.68 + wave, 0.0)) - 0.055, 1.0);
    ADD(length(p - float3(0.98, -0.80, -0.06)) - 0.055, 1.0);

    // Legs: one trailing straight, one bent.
    float legs = limb(p, float3(-0.09, 0.08, 0), float3(-0.17, 0.52, 0.05), 0.115, 0.095);
    legs = min(legs, limb(p, float3(-0.17, 0.52, 0.05), float3(-0.13, 0.98 + 0.03 * flutter, 0.16), 0.095, 0.055));
    legs = min(legs, limb(p, float3(0.09, 0.08, 0), float3(0.24, 0.46, -0.14), 0.115, 0.095));
    legs = min(legs, limb(p, float3(0.24, 0.46, -0.14), float3(0.17, 0.80, 0.16), 0.095, 0.055));
    ADD(legs, 3.0);
    ADD(limb(p, float3(-0.13, 1.0 + 0.03 * flutter, 0.16), float3(-0.12, 1.14, 0.12), 0.06, 0.04), 2.0);
    ADD(limb(p, float3(0.17, 0.82, 0.16), float3(0.18, 0.96, 0.14), 0.06, 0.04), 2.0);

    // Split cloak streaming from the shoulders.
    float y = clamp((p.y + 0.52) / 1.75, 0.0, 1.0);
    float width = mix(0.24, 0.62, y);
    float ripple = (0.03 + 0.11 * y) * sin(p.y * 6.5 - t * 13.0 + p.x * 3.0) + 0.05 * y * sin(p.x * 14.0 + t * 7.0);
    float3 q = float3(p.x, p.y - 0.355, p.z - 0.16 - 0.30 * y * stream - ripple);
    float slit = 0.10 * smoothstep(0.35, 1.0, y);
    float hem = 0.875 - 0.10 * abs(sin(p.x * 9.0));
    float3 e = abs(q) - float3(width, hem, 0.012);
    float cloak = max(length(max(e, 0.0)) + min(max(e.x, max(e.y, e.z)), 0.0) - 0.014, slit - abs(p.x));
    ADD(cloak * 0.55, p.z > 0.16 + 0.30 * y * stream + ripple ? 0.0 : 6.0);

    // Scarf ribbons.
    for (int i = 0; i < 2; i++) {
        float side = i ? 1.0 : -1.0;
        float s = clamp((p.y + 0.60) / 2.3, 0.0, 1.0);
        float2 path = float2(side * (0.07 + 0.30 * s) + 0.17 * s * sin(s * 9.0 - t * 8.0 + side), 0.18 + 0.62 * s + 0.12 * s * cos(s * 8.0 - t * 7.0 + side * 2.0));
        float2 r = abs(p.xz - path) - float2(0.045 * (1.0 - 0.5 * s), 0.008);
        float d = max(length(max(r, 0.0)) - 0.01, abs(p.y - 0.55) - 1.15);
        ADD(d * 0.5, 4.0);
    }
    float scarf = length(float2(length(p.xz) - 0.12, p.y + 0.62)) - 0.05;
    ADD(scarf, 4.0);

    float3 w = p - swordHand - float3(0.0, wave, 0.0);
    w.xy = turn(-0.38) * w.xy;
    float taper = 0.055 * (1.0 - smoothstep(1.15, 1.62, w.y));
    float3 b = abs(w - float3(0.0, 0.86, 0.0)) - float3(taper, 0.76, 0.006);
    ADD(length(max(b, 0.0)) + min(max(b.x, max(b.y, b.z)), 0.0) - 0.006, 7.0);
    ADD(limb(w, float3(0, -0.24, 0), float3(0, 0.06, 0), 0.035, 0.035), 2.0);
    // Crescent guard.
    float2 g = float2(length(w.xy - float2(0.0, 0.2)) - 0.14, w.z);
    ADD(max(length(g) - 0.028, w.y - 0.2), 8.0);

    float3 l = p - lanternAt;
    l.xy = turn(0.15 * sin(t * 4.0)) * l.xy;
    float bulb = length(l * float3(1.0, 0.82, 1.0)) - 0.17;
    ADD(bulb, 5.0);
    ADD(max(length(l.xz) - 0.085, abs(l.y) - 0.225), 2.0);
    #undef ADD
    return hit;
}

static float3x3 pose(constant Palace &palace) {
    float cr = cos(palace.figure.z), sr = sin(palace.figure.z);
    float tilt = 0.80 + palace.figure.w;
    float ct = cos(tilt), st = sin(tilt);
    // Roll in the picture, then tip the head away into the fall.
    float3x3 roll = float3x3(float3(cr, sr, 0), float3(-sr, cr, 0), float3(0, 0, 1));
    float3x3 tip = float3x3(float3(1, 0, 0), float3(0, ct, st), float3(0, -st, ct));
    return roll * tip;
}

struct FigureOut {
    float4 position [[position]];
    float2 at;
    float3 origin;
    float3 ray [[flat]];
    float2 lantern [[flat]];
};

constant float figureScale = 1.55;

static FigureOut figureOut(uint id, constant Uniforms &u, constant Palace &palace) {
    float2 c = (corners[id] * 2.0 - 1.0) * 2.35;
    FigureOut out;
    out.at = c;
    float3x3 toBody = transpose(pose(palace));
    out.origin = toBody * float3(c, 2.6);
    out.ray = toBody * float3(0, 0, -1);
    out.lantern = (pose(palace) * lanternAt).xy;
    float3 centre = float3(palace.figure.xy, -palace.distance);
    out.position = u.viewProjection * float4(centre + (u.right.xyz * c.x + u.up.xyz * c.y) * figureScale, 1.0);
    return out;
}


fragment float4 figureFragment(FigureOut in [[stage_in]], constant Uniforms &u [[buffer(0)]], constant Palace &palace [[buffer(2)]]) {
    float3x3 toView = pose(palace);
    float3 origin = in.origin, ray = in.ray;
    float wind = palace.stream;
    // March only through a shell that fits the runner; most of the square never enters it.
    float3 shell = 1.0 / float3(2.62, 2.45, 1.0);
    float3 o = (origin - float3(0, 0, 0.18)) * shell, d = ray * shell;
    float A = dot(d, d), B = dot(o, d), C = dot(o, o) - 1.0, D = B * B - A * C;
    float t = u.time, along = D > 0.0 ? max(0.0, (-B - sqrt(D)) / A) : 0.0, leave = D > 0.0 ? (-B + sqrt(D)) / A : -1.0, nearest = 1e3, pixel = fwidth(in.at.x);
    float2 h = 0.0;
    bool found = false;
    for (int i = 0; i < 44 && along < leave; i++) {
        h = runner(origin + ray * along, t, wind);
        nearest = min(nearest, h.x);
        // Closer than half a pixel is a hit.
        if (h.x < max(0.002, pixel * 0.5)) { found = true; break; }
        along += h.x * 0.95;
    }
    float3 lampColor = mix(u.colorA.rgb, float3(1.0, 0.75, 0.4), 0.45);
    // Halo around the lantern, laid over whatever is behind.
    float2 lantern = in.lantern;
    float halo = exp(-dot(in.at - lantern, in.at - lantern) * 5.0) * (0.45 + 0.6 * u.kick);
    if (!found && nearest > pixel * 1.2) return float4(lampColor * halo, 0.0);

    float3 p = origin + ray * along;
    float2 e = float2(0.003, 0.0);
    float base = runner(p, t, wind).x;
    float3 n = normalize(float3(runner(p + e.xyy, t, wind).x, runner(p + e.yxy, t, wind).x, runner(p + e.yyx, t, wind).x) - base + 1e-6);
    float3 v = toView * n;

    float3 albedo;
    int m = int(h.y + 0.5);
    if (m == 0) {
        albedo = float3(0.34, 0.12, 0.30);
        // A pale wave border near the hem.
        float wave = p.y - 0.86 - 0.05 * sin(p.x * 16.0);
        albedo = mix(albedo, float3(0.80, 0.72, 0.55), smoothstep(0.035, 0.02, abs(wave)) * step(0.1, p.z));
        albedo = mix(albedo, float3(0.80, 0.72, 0.55), smoothstep(0.02, 0.01, abs(wave - 0.09)) * step(0.1, p.z));
    }
    else if (m == 1) albedo = float3(0.75, 0.45, 0.30);
    else if (m == 2) albedo = float3(0.02, 0.018, 0.03);
    else if (m == 3) albedo = float3(0.10, 0.10, 0.13);
    else if (m == 4) albedo = float3(0.75, 0.03, 0.04);
    else if (m == 5) albedo = float3(1.0);
    else if (m == 7) albedo = float3(0.8, 0.9, 1.0);
    else if (m == 8) albedo = float3(0.8, 0.5, 0.2);
    else albedo = float3(0.05, 0.16, 0.22);

    float3 c;
    if (m == 5) {
        c = lampColor * (3.2 + 2.6 * u.kick) * (0.7 + 0.3 * abs(sin((p.y - lanternAt.y) * 46.0)));
    } else {
        float3 room = mix(u.colorC.rgb, u.colorD.rgb, 0.5);
        float side = abs(v.x), below = max(0.0, -v.z) , top = max(0.0, v.z);
        float rim = pow(1.0 - clamp(v.z, 0.0, 1.0), 2.5);
        float3 toLamp = lanternAt - p;
        float lamp = max(0.0, dot(n, normalize(toLamp))) / (0.35 + 3.0 * dot(toLamp, toLamp));
        c = albedo * (room * (0.35 + 0.9 * side + below) + float3(0.35, 0.42, 0.7) * (0.35 + 0.65 * top) + lampColor * lamp * 3.0);
        c += room * rim * (0.35 + 0.5 * u.level + 0.5 * u.kick) * (m == 2 ? 0.5 : 1.0);
    }
    if (m == 7) c += mix(u.colorD.rgb, float3(1.0), 0.4) * (0.5 + 0.6 * u.kick);
    float cover = found ? 1.0 : 1.0 - smoothstep(0.0, pixel * 1.2, nearest);
    return float4(c * cover + lampColor * halo * 0.35, cover);
}

// ---- Ravens ----

struct RavenOut {
    float4 position [[position]];
    float2 wing;            // along the wing, across it
    float3 normal;
    float depth;
    int part [[flat]];
};

// Sixty corners: body and head 24, two wings of two panels 24, tail 6, beak 6.
vertex RavenOut ravenVertex(uint id [[vertex_id]], uint index [[instance_id]], constant Uniforms &u [[buffer(0)]],
                            constant Palace &palace [[buffer(2)]]) {
    float i = float(index), t = u.time;
    float a1 = rnd(i + 1.1), a2 = rnd(i + 2.2), a3 = rnd(i + 3.3);
    float turnWay = a3 < 0.7 ? 1.0 : -1.0;
    float a = a1 * TAU + t * (0.55 + 0.5 * a2) * turnWay;
    float r = 5.5 + 6.5 * a2 + 1.2 * sin(t * 0.9 + i) + 3.0 * palace.scatter * (0.4 + a3);
    float3 centre = float3(cos(a) * r, sin(a) * r, -(14.0 + 24.0 * a3) + 3.0 * sin(t * 0.7 + i * 2.0));
    centre.xy += palace.figure.xy * 0.55;

    float3 ahead = normalize(float3(-sin(a), cos(a), 0.0) * turnWay * 0.9 + float3(0, 0, -0.7));
    float3 right = normalize(cross(ahead, normalize(float3(-cos(a) * 0.5, -sin(a) * 0.5, 1.0))));
    float3 up = cross(right, ahead);

    // A few strong strokes, then a glide; the beat always gets a stroke.
    float beat = sin(t * (9.0 + 3.0 * a1) + i * 1.7) * (0.35 + 0.65 * smoothstep(-0.2, 0.5, sin(t * 0.8 + i * 2.1)));
    float flap = 0.15 + 0.75 * beat - 0.7 * palace.scatter;

    float3 p; float2 wing = 0.0; float3 n = float3(0, 0, 1); int part = 0;
    if (id < 24) {
        const float3 tips[6] = { {0.16, 0.1, 0}, {0, 0.1, 0.14}, {-0.16, 0.1, 0}, {0, 0.1, -0.12}, {0, 0.78, 0.03}, {0, -0.72, 0.0} };
        int side = int(id / 3) % 4, end = id < 12 ? 4 : 5, c = int(id % 3);
        p = c == 0 ? tips[end] : tips[(side + c - 1) % 4];
        n = normalize(float3(p.x, 0.0, p.z) + float3(0, 0, 0.02));
    } else if (id < 48) {
        int k = int(id) - 24; float side = k < 12 ? -1.0 : 1.0; bool outer = (k % 12) >= 6;
        float2 c = corners[k % 6];
        float inner = 0.95, lift1 = flap, lift2 = flap * 1.5 - 0.15;
        float3 elbow = float3(cos(lift1) * inner, 0.12, sin(lift1) * inner);
        float along = c.x;
        if (!outer) p = mix(float3(0.06, 0.0, 0.05), elbow, along);
        else p = elbow + float3(cos(lift2), -0.32, sin(lift2)) * along * 1.15;
        p.y += mix(0.3, -0.52, c.y);
        p.x *= side;
        wing = float2((outer ? 1.0 : 0.0) + along, c.y);
        float lift = outer ? lift2 : lift1;
        n = float3(-sin(lift) * side, 0.0, cos(lift));
        part = 1;
    } else if (id < 54) {
        float2 c = corners[id - 48];
        p = float3((c.x - 0.5) * mix(0.16, 0.52, c.y), mix(-0.55, -1.15, c.y), 0.02);
        wing = c; part = 2;
    } else {
        float2 c = corners[id - 54];
        p = float3((c.x - 0.5) * 0.12 * (1.0 - c.y), mix(0.7, 0.98, c.y), 0.03);
        part = 3;
    }
    p *= 1.15;
    RavenOut out;
    out.position = u.viewProjection * float4(centre + right * p.x + ahead * p.y + up * p.z, 1.0);
    out.wing = wing;
    out.normal = right * n.x + ahead * n.y + up * n.z;
    out.depth = -centre.z;
    out.part = part;
    return out;
}

fragment float4 ravenFragment(RavenOut in [[stage_in]], constant Uniforms &u [[buffer(0)]], constant Palace &palace [[buffer(2)]]) {
    float edge = 0.0;
    if (in.part == 1) {
        // Fingered feathers at the tip, a scalloped trailing edge along the arm.
        float out_ = smoothstep(0.7, 2.0, in.wing.x);
        float finger = abs(fract(in.wing.x * 3.0) - 0.5) * 2.0;
        float limit = 1.0 - (0.04 + 0.5 * out_ * out_) * finger - 0.35 * out_ * out_;
        float lead = 0.30 * out_ * out_;
        if (in.wing.y > limit || in.wing.y < lead || in.wing.x > 1.97) discard_fragment();
        edge = smoothstep(0.14, 0.0, min(limit - in.wing.y, in.wing.y - lead));
    } else if (in.part == 2) {
        float limit = 1.0 - 0.35 * abs(in.wing.x * 2.0 - 1.0);
        if (in.wing.y > limit) discard_fragment();
        edge = smoothstep(0.12, 0.0, limit - in.wing.y);
    }
    float3 n = normalize(in.normal);
    float sheen = pow(1.0 - abs(n.z), 2.0);
    float3 c = float3(0.006, 0.008, 0.016) + mix(u.colorB.rgb, u.colorD.rgb, 0.5) * (0.10 * abs(n.z) + 0.35 * sheen);
    c += mix(u.colorC.rgb, u.colorD.rgb, 0.5) * edge * (0.12 + 0.35 * u.kick);
    if (in.part == 3) c = float3(0.05, 0.05, 0.07);
    c = mix(c, u.colorB.rgb * 0.12, 1.0 - exp(-in.depth * 0.01));
    return float4(c, 1.0);
}

vertex FigureOut figureVertex(uint id [[vertex_id]], constant Uniforms &u [[buffer(0)]], constant Palace &palace [[buffer(2)]]) {
    return figureOut(id, u, palace);
}

// Up close the runner is sculpted once at a fixed size, then laid into the scene like a picture.
vertex FigureOut portraitVertex(uint id [[vertex_id]], constant Uniforms &u [[buffer(0)]], constant Palace &palace [[buffer(2)]]) {
    FigureOut out = figureOut(id, u, palace);
    out.position = float4(corners[id] * 2.0 - 1.0, 0.5, 1.0);
    return out;
}
fragment float4 portraitFragment(FigureOut in [[stage_in]], texture2d<float> portrait [[texture(0)]]) {
    constexpr sampler smooth(filter::linear, address::clamp_to_zero);
    float2 uv = in.at / 4.7 + 0.5;
    return portrait.sample(smooth, float2(uv.x, 1.0 - uv.y));
}

// Sparks shed by the lantern, left hanging above as the runner falls away from them.
vertex Out sparkVertex(uint id [[vertex_id]], constant Uniforms &u [[buffer(0)]], constant Palace &palace [[buffer(2)]]) {
    float i = float(id);
    float age = fract(rnd(i) + u.time * (0.55 + 0.4 * rnd(i + 1.1)));
    float3 start = pose(palace) * lanternAt * figureScale + float3(palace.figure.xy, -palace.distance);
    float a = rnd(i + 2.2) * TAU;
    float3 p = start + float3(cos(a), sin(a), 0.0) * age * (0.4 + 1.6 * rnd(i + 3.3));
    p += float3(sin(u.time * 3.0 + i), cos(u.time * 2.6 + i), 0.0) * 0.35 * age;
    p.xy += u.up.xy * age * 3.4;
    p.z += age * 12.0;
    Out out;
    out.position = u.viewProjection * float4(p, 1.0);
    out.color = mix(u.colorA.rgb, float3(1.0, 0.8, 0.45), 0.5) * pow(1.0 - age, 1.5) * (1.6 + 3.0 * u.kick) * step(age * 14.0, 13.9);
    float size = (0.10 + 0.16 * rnd(i + 4.4)) * u.pixelScale / max(0.01, out.position.w);
    out.pointSize = clamp(size, 2.0, 60.0);
    return out;
}
"""#
