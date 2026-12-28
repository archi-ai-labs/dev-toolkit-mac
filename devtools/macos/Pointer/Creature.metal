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
