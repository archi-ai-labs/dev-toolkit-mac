#include <metal_stdlib>
using namespace metal;

// Draws the cat (Creature.swift) flat: its bones melt into one black shape with an even white edge, like a sticker. Only the
// distance to the shape matters, so the edge is as wide round the tail as round the head, at any angle.

struct Bone { float4 a, b, skin; };          // x, y, nearness, radius; how softly it melts in, whether it is the head
struct Spot { float4 place, way, look; };    // x, y, radius, how much is seen; lean, kind; glad, shut, turning, angle
struct Scene { float side; uint bones, spots; float pixel; };
struct Corner { float4 at [[position]]; float2 p; };

vertex Corner creatureCorner(uint i [[vertex_id]], constant Scene &s [[buffer(0)]]) {
    float2 c = float2(i == 1 ? 3 : -1, i == 2 ? 3 : -1);
    return { float4(c, 0, 1), float2(c.x + 1, 1 - c.y) * s.side * 0.5 };
}

static float melt(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * 0.25; }

fragment float4 creatureColour(Corner in [[stage_in]], constant Scene &s [[buffer(0)]], constant Bone *bones [[buffer(1)]], constant Spot *spots [[buffer(2)]]) {
    float2 p = in.p;
    float part[2] = { 1e3, 1e3 }, near[2] = { 0, 0 };
    for (uint i = 0; i < s.bones; i++) {
        constant Bone &q = bones[i];
        float2 ab = q.b.xy - q.a.xy, ap = p - q.a.xy;
        float t = saturate(dot(ap, ab) / max(dot(ab, ab), 1e-4));
        float d = length(ap - ab * t) - mix(q.a.w, q.b.w, t);
        int g = q.skin.y > 0.5 ? 1 : 0;
        part[g] = part[g] > 500 ? d : melt(part[g], d, q.skin.x);
        if (i == 1 || g == 1) near[g] = max(near[g], q.b.z);
    }
    float d = melt(part[0], part[1], 2.4), soft = s.pixel;
    float black = saturate(0.5 - d / soft), sticker = saturate(0.5 - (d - 2.4) / soft);
    float rim = 0.30 * saturate(1 - (d - 2.4) / 1.3);                     // a thin shade, so the white edge shows on white pages
    float3 ink = float3(0.07, 0.066, 0.078);
    // A faint line where the head is before the body, or the body before the head.
    float over = near[1] >= near[0] ? part[1] : part[0], under = near[1] >= near[0] ? part[0] : part[1];
    ink += 0.20 * saturate(1 - abs(over) / 0.55) * smoothstep(-1.5, -4.0, under);

    float3 colour = mix(float3(1), ink, black);
    for (uint i = 0; i < s.spots; i++) {
        constant Spot &q = spots[i];
        float2 lean = normalize(q.way.xy + float2(1e-4, 0)), v = p - q.place.xy;
        v = lean * (dot(v, lean) / max(q.place.w, 0.25)) + (v - lean * dot(v, lean));    // round on the head, narrow at an angle
        float r = q.place.z, l = length(v), c; float3 tint;
        if (q.way.z > 0.5) {
            c = saturate(0.5 - (length(v * float2(1, 0.9)) - r) / soft);
            tint = mix(float3(0.94, 0.30, 0.44), float3(1.0, 0.62, 0.70), smoothstep(0.1, 0.5, v.y / r));
        } else {
            float glad = q.look.x, shut = q.look.y;
            v.y -= glad * 1.4 - shut * 1.2; l = length(v);
            c = saturate(0.5 - (abs(l - r) - 0.85) / soft);
            c *= saturate(0.5 - (v.y - mix(r + 2, -0.2, glad)) / soft);                  // glad: only the upper arc
            c *= saturate(0.5 + (v.y - mix(-r - 2, 0.2, shut)) / soft);                  // shut: only the lower one
            float a = fract((atan2(v.y, v.x) - q.look.w) / (2 * M_PI_F));
            c *= 1 - q.look.z * smoothstep(0.66, 0.70, a);                               // waiting: an arc that turns
            if (q.way.w > 0.5) {                                                         // dizzy: a spiral that turns
                float2 w = p - q.place.xy; float far = length(w), at = fract(far / 2.3 - (atan2(w.y, w.x) + q.look.w) / (2 * M_PI_F));
                c = saturate(0.5 - (abs(at - 0.5) * 2.3 - 0.5) / soft) * saturate(0.5 - (far - 4.6) / soft);
            }
            tint = float3(0.96, 0.63, 0.235);
        }
        c *= smoothstep(0.05, 0.22, q.place.w) * black;
        colour = mix(colour, tint, c);
    }
    float a = max(sticker, rim * step(0.0, d));
    float3 shown = mix(float3(0.05) * rim, colour, sticker);
    return float4(shown, max(a, sticker));
}

// The robot (CreatureRobot.swift): flat pieces, one painted over the other, each with a thin dark line; the same white edge round all.
struct Piece { float4 corners[8]; float4 more, colour, place; };

static float2 corner(constant Piece &q, int i) { float4 c = q.corners[i / 2]; return i % 2 ? c.zw : c.xy; }

fragment float4 pieceColour(Corner in [[stage_in]], constant Scene &s [[buffer(0)]], constant Piece *pieces [[buffer(1)]]) {
    float2 p = in.p;
    float whole = 1e3, soft = s.pixel;
    float3 colour = float3(1), ink = float3(0.25, 0.15, 0.11);
    for (uint i = 0; i < s.bones; i++) {
        constant Piece &q = pieces[i];
        if (length(p - q.place.xy) > q.place.z + 6) continue;
        int n = int(q.more.x);
        float d;
        if (n < 3) {
            float2 a = corner(q, 0), ab = corner(q, 1) - a, ap = p - a;
            float t = saturate(dot(ap, ab) / max(dot(ab, ab), 1e-4));
            d = length(ap - ab * t) - mix(q.more.y, q.more.z, t);
        } else {
            float near = 1e6, side = 1;
            for (int k = 0, j = n - 1; k < n; j = k, k++) {
                float2 a = corner(q, k), b = corner(q, j), e = b - a, w = p - a, v = w - e * saturate(dot(w, e) / max(dot(e, e), 1e-6));
                near = min(near, dot(v, v));
                bool3 c = bool3(p.y >= a.y, p.y < b.y, e.x * w.y > e.y * w.x);
                if (all(c) || all(!c)) side = -side;
            }
            d = side * sqrt(near) - q.more.y;
        }
        float line = q.more.w;
        if (line > 0) { colour = mix(colour, ink, saturate(0.5 - (d - line) / soft)); whole = min(whole, d - line); }
        colour = mix(colour, q.colour.rgb, saturate(0.5 - d / soft) * q.colour.a);
    }
    float sticker = saturate(0.5 - (whole - 2) / soft), rim = 0.30 * saturate(1 - (whole - 2) / 1.3) * step(0.0, whole);
    return float4(mix(float3(0.05) * rim, colour, sticker), max(sticker, rim));
}

// A picture of Archi or its golem (ArchiAlbum.swift) with the fire round it, which burns by the clock: behind it what clings to the
// stones, before it the small fires. Units of the model, y up. The picture lies pixel on pixel.

struct Burning { float4 frame, part, spot; float t, wind, left; uint stones, vents; };   // frame: left, top, wide, high in units; part: of the sheet; spot: where the picture is, 0...1 of the square
static float chance(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
static float cloud(float2 p) { float2 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f); return mix(mix(chance(i), chance(i + float2(1, 0)), f.x), mix(chance(i + float2(0, 1)), chance(i + float2(1, 1)), f.x), f.y); }
static float4 fire(float2 p, float t, float wind, constant float4 *stone, uint count, bool vent) {
    float3 deep = float3(0x25, 0xB8, 0x3F) / 255, mid = float3(0x86, 0xF2, 0x5A) / 255, core = float3(0xF4, 0xFF, 0xD0) / 255;
    const float size = 0.3;
    float nearest = 1e6; for (uint i = 0; i < count; i++) nearest = min(nearest, length(p - stone[i].xy) - stone[i].z);
    if (nearest > 46) return float4(0);   // nothing of it here
    // The air bends the flames as it rises.
    float2 q = p + float2(6.4 * (cloud(float2(p.x * 0.03, p.y * 0.045 - t * 1.5)) - 0.5), 0);
    float fine = vent ? 1.9 : 1, side = vent ? 1.6 : 4.5 * size, field = 0, near = 0;
    for (uint i = 0; i < count; i++) {
        float r = stone[i].z; float2 d = q - stone[i].xy; float up = max(d.y, 0.0);
        d.x += up * wind;
        float tall = vent ? r * 3.1 : 4 + r * 0.12 + 15 * size, x = d.x / (r + side), y = d.y > 0 ? d.y / (r + tall) : d.y / (r + 3.0 * size);
        x *= 1 + (vent ? 0.9 : 0.12) * saturate(y);   // narrower towards the tips
        field = 1 - (1 - field) * (1 - saturate(1.28 - sqrt(x * x + y * y)) * stone[i].w * 0.9);
        near = max(near, saturate(1 - max(length(q - stone[i].xy) - r, 0.0) / 26) * stone[i].w);
    }
    float n = cloud(float2(q.x * 0.12, q.y * 0.06) * fine - float2(0, t * 2.6)) * 0.68 + cloud(float2(q.x * 0.24 + 9, q.y * 0.12) * fine - float2(0, t * 4.4)) * 0.32;
    float v = field - (1 - n) * 0.86 + 0.12, k = smoothstep(0.02, 0.17, v) * smoothstep(0.0, 0.12, field);
    float3 c = mix(mix(deep, mid, smoothstep(0.12, 0.34, v)), core, smoothstep(0.36, 0.62, v));
    float a = k * mix(0.80, 0.97, smoothstep(0.1, 0.4, v)), halo = near * near * (vent ? 0.12 : 0.30);
    float4 out = float4(c * a + deep * halo * (1 - a), a + halo * (1 - a));
    for (uint i = 0; i < (vent ? 0u : 4u); i++) {   // embers fly off and go out
        float whole = t * (0.42 + 0.05 * (i % 4)) + i * 0.377, u = fract(whole), life = floor(whole); uint j = uint(chance(float2(i, life)) * count) % count;
        float2 e = stone[j].xy + float2((chance(float2(life, i + 3)) - 0.5) * stone[j].z * 1.8 + sin(u * 8 + i) * 4 - wind * 40 * u, stone[j].z * 0.7 + 30 * u);
        float r = (0.9 + chance(float2(i, 8))) * (1 - u) * min(1.0, u * 7) * stone[j].w, m = saturate((r - length((p - e) / float2(1, 1.3))) * 1.6 + 0.5) * step(0.05, r);
        out = out * (1 - m) + float4(mid, 1) * m;
    }
    return out * smoothstep(-106.0, -99.0, p.y);   // the ground is at -96: nothing burns under it
}
fragment float4 pictureColour(Corner in [[stage_in]], constant Scene &s [[buffer(0)]], constant Burning &b [[buffer(1)]], constant float4 *stones [[buffer(2)]], constant float4 *vents [[buffer(3)]], texture2d<float> sheet [[texture(0)]]) {
    constexpr sampler plain(filter::nearest, address::clamp_to_edge);
    float2 u = in.p / s.side; if (b.left > 0.5) u.x = 2 * -b.frame.x / b.frame.z - u.x;   // mirrored about the ground spot
    float2 p = float2(b.frame.x + u.x * b.frame.z, b.frame.y - u.y * b.frame.w), at = (u - b.spot.xy) / b.spot.zw;
    float4 out = b.stones > 0 ? fire(p, b.t, b.wind, stones, b.stones, false) : float4(0);
    if (all(at > 0) && all(at < 1)) { float4 c = sheet.sample(plain, b.part.xy + at * b.part.zw); out = c + out * (1 - c.a); }
    if (b.vents > 0) { float4 v = fire(p, b.t, b.wind, vents, b.vents, true); out = v + out * (1 - v.a); }
    return out;
}
