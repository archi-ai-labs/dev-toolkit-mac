#include <metal_stdlib>
using namespace metal;

// Draws the animal beside the pointer (Creature.swift) in one pass: every bone is a round, lit body seen from the front.
// Where bones touch, their surfaces melt together, so joints do not show.

struct Bone { float4 a, b, colour, skin; };                 // skin: stripes, suckers, fur, gloss
struct Scene { float side, strength; uint count; float pixel; };
struct Corner { float4 at [[position]]; float2 p; };

vertex Corner creatureCorner(uint i [[vertex_id]], constant Scene &s [[buffer(0)]]) {
    float2 c = float2(i == 1 ? 3 : -1, i == 2 ? 3 : -1);
    return { float4(c, 0, 1), float2(c.x, -c.y) * s.side * 0.5 };
}

static float hash(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
static float noise(float2 p) {
    float2 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f);
    return mix(mix(hash(i), hash(i + float2(1, 0)), f.x), mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), f.x), f.y);
}

fragment float4 creatureColour(Corner in [[stage_in]], constant Scene &s [[buffer(0)]], constant Bone *bones [[buffer(1)]]) {
    float2 p = in.p;
    float total = 0, cover = 0, near = 1e3;
    float3 normal = 0, colour = 0; float gloss = 0;
    for (uint i = 0; i < s.count; i++) {
        constant Bone &q = bones[i];
        float2 ab = q.b.xy - q.a.xy, ap = p - q.a.xy;
        float t = dot(ab, ab) > 0.0001 ? saturate(dot(ap, ab) / dot(ab, ab)) : 0;
        float r = mix(q.a.w, q.b.w, t);
        float2 d = p - mix(q.a.xy, q.b.xy, t);
        float away = length(d);
        if (away - r > 7) continue;
        float2 along = dot(ab, ab) > 0.0001 ? normalize(ab) : float2(0, 1), across = float2(-along.y, along.x);
        float hair = 0;
        if (q.skin.z > 0) {   // fur: fine streaks along the bone, and an uneven edge
            hair = noise(float2(dot(p - q.a.xy, across) * 2.6, dot(p - q.a.xy, along) * 0.7) + q.a.zz) - 0.5;
            r += hair * 0.9 * q.skin.z * min(r / 4, 1.0);
        }
        float gap = away - r;
        if (q.colour.a > 0.95) near = min(near, gap);
        float c = saturate(0.5 - gap / s.pixel) * q.colour.a;
        if (c <= 0) continue;
        float2 flat = d / max(r, 0.001);
        float bulge = sqrt(max(1 - dot(flat, flat), 0.0));
        float z = mix(q.a.z, q.b.z, t) + bulge * r;
        float w = c * exp(clamp((z - 10) * 1.1, -60.0, 60.0));
        float3 tint = q.colour.rgb * (1 + hair * 0.42 * q.skin.z);
        if (q.skin.x > 0) {   // a tabby's stripes
            float run = dot(p - q.a.xy, along);
            tint = mix(tint, float3(0.70, 0.31, 0.09), 0.75 * smoothstep(0.25, 0.75, sin(run * 1.25 + abs(dot(d, across)) * 0.35 + q.a.x * 0.0)) * smoothstep(0.1, 0.7, bulge));
        }
        if (q.skin.y > 0) {   // suckers along one edge of an arm
            float edge = dot(flat, across) * sign(q.a.x + q.b.x + 0.001);
            float ring = length(float2((fract(t * max(1.0, round(length(ab) / 3.2))) - 0.5) * 2.2, (edge - 0.45) * 2.0));
            tint = mix(tint, float3(1.0, 0.86, 0.95), 0.8 * smoothstep(0.75, 0.45, ring));
        }
        total += w; normal += w * float3(flat, bulge); colour += w * tint; gloss += w * q.skin.w;
        cover = max(cover, c);
    }
    // A dark line and a soft shadow keep it readable on any background.
    float line = saturate(0.5 - (near - 0.75) / s.pixel) * 0.62, shade = 0.26 * exp(-max(near, 0.0) * 0.42);
    float back = near < 100 ? max(line, shade) : 0;
    if (cover <= 0.001) return float4(0.09, 0.05, 0.08, 1) * float4(float3(back), back) * s.strength;
    colour /= total; gloss /= total;
    float3 n = normalize(normal / total + float3(0, 0, 0.001));
    float3 sun = normalize(float3(-0.55, -0.75, 0.75));
    float lit = saturate(dot(n, sun) * 0.62 + 0.42), below = saturate(n.y) * 0.2;
    float3 out = colour * (mix(float3(0.42, 0.34, 0.50), float3(1.10, 1.05, 0.98), lit) + below * float3(0.9, 0.6, 0.7));
    out += pow(1 - saturate(n.z), 3.0) * saturate(-n.y + 0.3) * 0.28 * colour;                       // light round the edge
    out += gloss * pow(saturate(dot(reflect(float3(0, 0, -1), n), sun)), 26.0) * 0.75;                // wet skin
    out = saturate(out);
    float a = cover + back * (1 - cover);
    return float4(out * cover + float3(0.09, 0.05, 0.08) * back * (1 - cover), a) * s.strength;
}
