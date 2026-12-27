#include <metal_stdlib>
using namespace metal;

// The view on the card of today, from code alone: a lake in front of a forest and snowy mountains, drawn by following each
// ray of light back from the eye. The shape never changes; the light follows the sun (DaySky in BuddyDayLight.swift).
// Read and compiled when the app runs (BuddyDayPainter.swift), so building the app needs no Metal tools.
struct Sky { float4 sun; float4 glow; float4 lamp; float4 set; };
// sun.xyz where the light of the air comes from, sun.w its height in degrees; glow.xyz where the disc stands in the picture, glow.w 1 = moon;
// lamp.xyz where the land is lit from; set.x night, set.y cover of clouds, set.z fog, set.w sample

static float hash(float2 p) { float3 q = fract(float3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
static float2 hash2(float2 p) { return float2(hash(p), hash(p + 71.7)); }
static float hash3(float3 p) { p = fract(p * .1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
static float noise(float2 p) { float2 i = floor(p), f = fract(p), u = f*f*f*(f*(f*6-15)+10); return mix(mix(hash(i), hash(i+float2(1,0)), u.x), mix(hash(i+float2(0,1)), hash(i+1), u.x), u.y); }
static float3 noised(float2 p) {   // value and slope
    float2 i = floor(p), f = fract(p), u = f*f*f*(f*(f*6-15)+10), du = 30*f*f*(f*(f-2)+1);
    float a = hash(i), b = hash(i+float2(1,0)), c = hash(i+float2(0,1)), d = hash(i+1);
    return float3(a+(b-a)*u.x+(c-a)*u.y+(a-b-c+d)*u.x*u.y, du*(float2(b-a, c-a)+(a-b-c+d)*u.yx));
}
static float noise(float3 p) {
    float3 i = floor(p), f = fract(p); f = f*f*(3-2*f);
    return mix(mix(mix(hash3(i), hash3(i+float3(1,0,0)), f.x), mix(hash3(i+float3(0,1,0)), hash3(i+float3(1,1,0)), f.x), f.y),
               mix(mix(hash3(i+float3(0,0,1)), hash3(i+float3(1,0,1)), f.x), mix(hash3(i+float3(0,1,1)), hash3(i+1), f.x), f.y), f.z);
}
constant float2x2 turn = float2x2(.8, .6, -.6, .8);
static float fbm(float2 p, int n) { float a = .5, s = 0; for (int i = 0; i < n; i++) { s += a*noise(p); p = turn*p*2.03; a *= .5; } return s; }
// Eroded mountains: detail dies out on steep ground.
static float eroded(float2 p, int n) { float a = 0, b = 1; float2 d = 0; for (int i = 0; i < n; i++) { float3 k = noised(p); d += k.yz; a += b*k.x/(1+dot(d,d)); b *= .5; p = turn*p*2.; } return a; }

static float ridge(float2 p, int n) { float a = .5, s = 0, was = 1; for (int i = 0; i < n; i++) { float v = 1-abs(2*noise(p)-1); v *= v; s += a*v*was; was = clamp(v*1.6, 0., 1.); p = turn*p*2.07+1.7; a *= .5; } return s; }
static float shoreline(float x) { return 116 - .0042*x*x + 9*(noise(float2(x*.035, 3.7))-.5) + 3*(noise(float2(x*.16, 9.1))-.5); }
static float bankline(float x) { return 11.6 - .52*x + 1.6*(noise(float2(x*.35, 1.3))-.5) + .5*(noise(float2(x*1.7, 5.3))-.5); }

static float ground(float2 p, int n) {
    if (p.y < 40) { float d = bankline(p.x) - p.y; return d > -2 ? 1.15*smoothstep(-.4, 7., d) - .06 + (d > 0 ? .16*(fbm(p*1.3, 3)-.45) : -.1) : -3; }
    float d = p.y - shoreline(p.x);
    if (d < 0) return max(-3., d*.3);
    float h = 1.1*smoothstep(0., 5., d) + .05*d*smoothstep(0., 90., d) + 26*smoothstep(30., 420., d)*fbm(p*.011+4.1, 3);
    float far = smoothstep(420., 1350., p.y);
    if (far > 0) {
        float e = eroded(p*float2(.00235, .0021)+float2(7.31, 2.18), n);
        // two shoulders and a saddle between them
        float frame = .4 + .34*exp(-pow((p.x+300)/210, 2)) + .26*exp(-pow((p.x-330)/230, 2)) - .06*exp(-pow((p.x-40)/150, 2));
        float2 q = p + 70*float2(noise(p*.005+3.)-.5, noise(p*.005+9.)-.5); float v = ridge(q*float2(.0034, .0026)+float2(21.7, 3.3), n+1); h += far*(frame*(335*pow(v, 1.12) + 95*e) + 6);
        h *= 1 - .75*smoothstep(1700., 2300., p.y);
    }
    return h;
}
// Conifers: cones with ragged branches standing in a loose grid.
static float woods(float2 p, float y, float g, thread float &which) {
    float d = p.y - shoreline(p.x); which = 0;
    if (d < 1.5 || p.y > 520) return -1e3;
    float best = -1e3, cell = 2.7; float2 c = floor(p/cell);
    for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        float2 k = c + float2(i, j), r = hash2(k), at = (k + .15 + .7*r)*cell;
        float dd = at.y - shoreline(at.x), keep = noise(at*.05+2.2);
        if (dd < 2.5 || keep < .22 || hash(k+9.7) < .12) continue;
        if (length(at - float2(-38., shoreline(-38.)+4)) < 7.5) continue;   // a clearing for the house
        float tall = mix(3.6, 8.2, hash(k+3.1)) * (.75 + .5*keep), wide = tall*mix(.15, .22, r.x);
        float q = length(p - at)/wide; if (q > 1.25) continue;
        float ang = atan2(p.y-at.y, p.x-at.x);
        float rag = .82 + .26*noise(float2(ang*2.6 + r.y*40, y*3.2)) ;
        float top = tall*(1 - q/rag);
        if (top > best) { best = top; which = r.y; }
    }
    return best > 0 ? g + best : -1e3;
}
static float solid(float3 p, thread float &tree, thread float &which) {
    float g = ground(p.xz, 7); tree = 0; which = 0;
    if (p.z > 60 && p.z < 520) { float w = woods(p.xz, p.y, g, which); if (w > g) { tree = 1; return w; } }
    return g;
}
// The house: a box and a roof. Returns distance along the ray, or -1.
constant float3 houseAt = float3(-38., 1.1, 119.);
static float house(float3 o, float3 d, thread float3 &n, thread int &part) {
    o -= houseAt; float best = -1; part = 0;
    float3 half_ = float3(3.1, 1.5, 2.); float3 q = o - float3(0, 1.5, 0);
    float3 m = 1/d, k = abs(m)*half_, t1 = -m*q-k, t2 = -m*q+k; float a = max(max(t1.x, t1.y), t1.z), b = min(min(t2.x, t2.y), t2.z);
    if (a < b && a > 0) { best = a; n = -sign(d)*step(t1.yzx, t1.xyz)*step(t1.zxy, t1.xyz); part = 1; }
    for (int s = -1; s <= 1; s += 2) {   // two slopes
        float3 rn = normalize(float3(0, 1, s*.85)); float t = (dot(float3(0, 4.9, 0), rn) - dot(o, rn))/dot(d, rn); float3 h = o + d*t;
        if (t > 0 && (best < 0 || t < best) && abs(h.x) < 3.7 && h.y > 2.55 && h.y < 4.92 && h.z*s > -.02) { best = t; n = rn; part = 2; }
    }
    return best;
}

struct Hit { float t; float3 p, n; int kind; float tree, which; int part; };   // kind 0 sky, 1 land, 2 water, 3 house
static Hit trace(float3 o, float3 d, bool water, int steps, float jitter) {
    Hit h; h.kind = 0; h.t = 1e6; h.tree = 0; h.which = 0; h.part = 0; h.n = float3(0,1,0); h.p = 0;
    float tw = water && d.y < 0 ? -o.y/d.y : 1e6, t = .5 + jitter*.05, last = t; float tr, wh; bool in_ = false;
    for (int i = 0; i < steps && t < 2400; i++) {
        float3 p = o + d*t; if (t > tw) break; if (d.y > 0 && p.y > 420) break;
        if (p.z > 34 && p.z < 78 && d.y > -.03) { t += 6; last = t; continue; }
        float s = p.y - solid(p, tr, wh);
        if (s < .0006*t) { in_ = true; break; } if (i == steps-1 && p.y < 40) { in_ = true; last = t; break; }
        last = t; float zone = p.z > 90 && p.z < 520 && p.y < 60 ? .22 : .42;
        t += max(s*zone, .0011*t);
    }
    if (in_) {
        for (int i = 0; i < 6; i++) { float m = .5*(last+t); float3 p = o+d*m; if (p.y < solid(p, tr, wh)) t = m; else last = m; }
        h.kind = 1; h.t = t; h.p = o + d*t; (void)solid(h.p, h.tree, h.which);
        float e = max(.02, .0011*t); float a, b;
        if (h.tree > 0) { e = .12; }
        h.n = normalize(float3(solid(h.p-float3(e,0,0),a,b)-solid(h.p+float3(e,0,0),a,b), 2*e, solid(h.p-float3(0,0,e),a,b)-solid(h.p+float3(0,0,e),a,b)));
        if (h.tree > 0) h.n = normalize(h.n + float3(0, .25, 0));
    } else if (tw < 1e5) { h.kind = 2; h.t = tw; h.p = o + d*tw; }
    float3 n; int part; float th = house(o, d, n, part);
    if (th > 0 && th < h.t) { h.kind = 3; h.t = th; h.p = o + d*th; h.n = n; h.part = part; h.tree = 0; }
    return h;
}
static float shadow(float3 p, float3 l, float far) {
    float t = .25, r = 1, a, b; for (int i = 0; i < 46; i++) { float3 q = p + l*t; float s = q.y - solid(q, a, b); if (s < 0) return 0; r = min(r, 14*s/t); t += max(.35*s, .02*t + .12); if (q.y > 380 || t > far) break; } return clamp(r, 0., 1.);
}

// MARK: The air: light scattered on its way in, so that noon is blue and evening is red by itself.
constant float3 rayB = float3(5.8e-3, 13.5e-3, 33.1e-3); constant float mieB = 5e-3; constant float3 ozoB = float3(.65e-3, 1.881e-3, .085e-3);
constant float Rg = 6360, Rt = 6420;
static float ball(float3 o, float3 d, float r) { float b = dot(o, d), c = dot(o, o)-r*r, h = b*b-c; return h < 0 ? -1 : -b+sqrt(h); }
static float3 depth(float h) { return rayB*exp(-h/8.) + mieB*1.1*exp(-h/1.2) + ozoB*max(0., 1-abs(h-25)/15); }
static float3 through(float3 p, float3 l) {   // what is left of the sun's light at p
    float b = dot(p, l), c = dot(p, p)-Rg*Rg; float edge = 1; if (b < 0) { float low = sqrt(max(0., dot(p,p)-b*b)) - Rg; edge = smoothstep(-6., 3., low); if (c < 0) edge = 0; }
    float t = ball(p, l, Rt), ds = t/8; float3 s = 0; for (int i = 0; i < 8; i++) s += depth(max(0., length(p + l*ds*(i+.5))-Rg))*ds; return exp(-s)*edge;
}
static float3 air(float3 d, float3 l) {
    d.y = max(d.y, .004); d = normalize(d); float3 o = float3(0, Rg+.4, 0); float t = ball(o, d, Rt), last = 0; float3 od = 0, R = 0, M = 0, D = 0;
    for (int i = 0; i < 20; i++) { float f = (i+1)/20., now = t*f*f, ds = now-last; float3 p = o + d*(last+.5*ds); last = now; float h = max(0., length(p)-Rg);
        float3 k = depth(h)*ds; float3 T = exp(-od-.5*k)*through(p, l); od += k; float rr = exp(-h/8.)*ds, mm = exp(-h/1.2)*ds; R += T*rr; M += T*mm; D += exp(-od)*rr*(.25+.75*through(p, float3(0,1,0)))*smoothstep(-.16, .25, l.y); }
    float mu = dot(d, l), g = .76; float pr = .0597*(1+mu*mu), pm = .1194*((1-g*g)*(1+mu*mu))/((2+g*g)*pow(1+g*g-2*g*mu, 1.5));
    return 20*(R*rayB*pr + M*mieB*pm + D*rayB*.018);
}

static float clouds3(float3 p, int n) { float a = .5, s = 0; for (int i = 0; i < n; i++) { s += a*noise(p); p = p*2.07 + 3.1; a *= .5; } return s; }
static float puff(float3 p, float cover, int n) {
    float h = (p.y-1.5)/1.3; if (h < 0 || h > 1) return 0;
    float big = noise(p*float3(.33, .2, .33)+float3(4.6, 0, 1.9)); float shape = clouds3(p*float3(1.25, 1.7, 1.25), n);
    float fill = mix(.78, .2, cover);
    return clamp((shape*.72 + big*.45 - fill - .16*h*h - .1*(1-smoothstep(0., .12, h)))*6.5, 0., 1.);
}
static float4 cloudy(float3 d, float3 l, float3 lit, float3 amb, float cover, float jitter, bool moonlit) {
    if (d.y < .025) return 0; float a = 1.5/d.y, b = min(2.8/d.y, a+16), ds = (b-a)/34, T = 1; float3 c = 0; if (a > 60) return 0;
    float mu = dot(d, l), ph = mix(.55, 1.9, pow(max(0., .5+.5*mu), 8.));
    for (int i = 0; i < 34 && T > .02; i++) { float3 p = d*(a+ds*(i+jitter)); p.x += 1.7; float k = puff(p, cover, 6); if (k < .01) continue;
        float s = 0; for (int j = 1; j <= 4; j++) s += puff(p + l*.16*j*j*.5, cover, 3)*.16*j; float x = exp(-k*ds*5.5);
        float3 e = lit*ph*(exp(-s*7)+.22*exp(-s*1.6))*(1-.6*exp(-k*6)) + amb*(.55+.45*(p.y-1.5)/1.3)*(moonlit ? .5 : 1.); c += T*(1-x)*e; T *= x; }
    float fade = smoothstep(60., 16., a); return float4(c*fade, (1-T)*fade);
}
static float3 stars(float3 d, float night) {
    if (night < .02) return 0; float2 p = float2(atan2(d.x, d.z), asin(d.y))*62; float3 s = 0;
    for (int k = 0; k < 2; k++) { float2 q = p*(k ? 2.3 : 1.), c = floor(q); for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) { float2 g = c + float2(i, j); float r = hash(g+k*17.3); if (r < (k ? .62 : .86)) continue; float2 at = g + .15+.7*hash2(g+4.4); float m = pow(hash(g+8.8), 7.); float dd = length(q-at); s += (k ? .05 : .1)*(.12+m*3.)*exp(-dd*dd*(k ? 34 : 60))*mix(float3(1,.82,.66), float3(.72,.84,1), hash(g+1.9)); } }
    float band = exp(-pow((d.y*1.05-.27-.42*d.x)*5.2, 2)); float dust = fbm(p*.11, 6); s += band*float3(.5,.55,.8)*.028*pow(dust*1.6, 3.);
    return s*night*smoothstep(.03, .2, d.y);
}

static float3 heaven(float3 d, constant Sky &k, float3 lit, float3 amb, float jitter, bool full) {
    float night = k.set.x, cover = k.set.y; bool moon = k.glow.w > .5;
    if (cover > .9) {   // a closed sky: folds of low cloud, seen from below
        float2 q = d.xz/(d.y+.16); float w = fbm(q*.55+float2(fbm(q*.8+3., 4), fbm(q*.8+8., 4))*1.3, 7), f = smoothstep(.3, .74, w);
        return mix(amb*mix(.42, 1.02, f)*mix(1., .74, smoothstep(.12, .4, d.y)), amb*1.05, max(smoothstep(.2, .02, d.y)*.8, min(1., k.set.z*1.6)));
    }
    float3 c = air(d, k.sun.xyz);
    c += float3(.0045, .0075, .017)*night*(1.4-d.y) ;
    float mu = max(0., dot(d, k.glow.xyz)); float3 g = k.glow.xyz;
    if (full && !moon) { c += lit*(.55*pow(mu, 900.) + .11*pow(mu, 90.) + .035*pow(mu, 14.))*(1-.85*cover); if (cover < .9) c += lit*22*smoothstep(.99972, .99982, mu); }
    if (moon) { c += float3(.35,.45,.7)*(.05*pow(mu, 420.) + .012*pow(mu, 40.))*night*(1-.7*cover); }
    if (full) c += stars(d, night)*(1-cover);
    if (full && moon && mu > .9995 && d.y > 0) { float3 u = normalize(cross(float3(0,1,0), g)), v = cross(g, u); float2 q = float2(dot(d,u), dot(d,v))/.0245; float r = dot(q,q); if (r < 1) { float3 n = float3(q, sqrt(1-r)); float maria = smoothstep(.42, .62, fbm(q*1.9+5.2, 5)); c = mix(c, float3(.95,.93,.86)*(.62-.27*maria+.06*noise(q*9))*(.55+.45*n.z)*.62, smoothstep(1., .9, r)*night*(1-.6*cover)+0); } }
    float4 w = cloudy(d, moon ? g : normalize(mix(k.sun.xyz, g, .35)), lit, amb, cover, jitter, moon && night > .3); c = c*(1-w.a) + w.rgb;
    return c;
}

static float3 paint(Hit h, float3 d, constant Sky &k, float3 lit, float3 amb, float jitter) {
    float night = k.set.x; float3 l = k.lamp.xyz, n = h.n, p = h.p, alb; float gloss = 0; float3 own = 0;
    if (h.kind == 3) {
        if (h.part == 2) alb = float3(.085, .06, .05)*(.8+.4*noise(p.xz*float2(6,1.5))); else {
            alb = float3(.23, .115, .062)*(.7+.35*step(.12, fract(p.y*2.6)))*(.85+.3*noise(p.xy*4)); float3 q = p - houseAt;
            if (n.z < -.5) { float2 w = float2(abs(q.x)-1.45, q.y-1.6); if (abs(w.x) < .5 && abs(w.y) < .55) { alb = .03; own = float3(1., .52, .17)*k.lamp.w*(abs(w.x) < .05 || abs(w.y) < .05 ? .12 : 1.); } }
        }
    } else if (h.tree > 0) { alb = mix(float3(.018, .04, .02), float3(.05, .075, .028), h.which)*(.7+.6*noise(p.xz*2.+p.y)); }
    else if (p.z < 40) {   // the bank: grass, a little earth at the water
        float w = fbm(p.xz*2.3, 4), blade = noise(p.xz*float2(26, 9)); alb = mix(float3(.055,.085,.022), float3(.17,.155,.06), smoothstep(.35, .7, w))*(.5+.9*blade); alb = mix(float3(.075,.06,.045), alb, smoothstep(.1, .34, p.y+.1*w));
        float2 c = floor(p.xz*2.1); float2 at = (c+.2+.6*hash2(c))/2.1; if (hash(c+2.6) > .83 && length(p.xz-at) < .045 && p.y > .4) alb = mix(float3(.85,.83,.75), float3(.8,.55,.1), step(.6, hash(c+5.5)));
        n = normalize(n + .5*float3(noise(p.xz*19)-.5, 0, noise(p.xz*19+7)-.5));
    } else {
        float steep = n.y, big = fbm(p.xz*.02, 4), far = smoothstep(480., 800., p.z);
        float3 rock = mix(float3(.115,.105,.1), float3(.2,.185,.17), fbm(p.xz*float2(.05,.05)+p.y*.06, 5)); float3 grass = mix(float3(.05,.075,.022), float3(.1,.105,.04), big);
        float line = 46 + 40*big; float wood = (1-smoothstep(line, line+26, p.y))*smoothstep(.5, .68, steep)*far;
        alb = mix(grass, rock, max(smoothstep(.82, .6, steep), smoothstep(45., 95., p.y)));
        alb = mix(alb, float3(.02,.036,.02)*(.65+.8*noise(p.xz*.55)), wood);
        float snow = smoothstep(70., 128., p.y + 60*(big-.5) + 24*(noise(p.xz*.11)-.5))*smoothstep(.46, .72, steep + .34*(fbm(p.xz*.06, 5)-.5)); alb = mix(alb, float3(.86,.89,.94), snow);
        alb = mix(float3(.1,.085,.065), alb, smoothstep(0., 2.6, p.z-shoreline(p.x)));
    }
    float dif = max(0., dot(n, l)); float sh = dif > 0 ? shadow(p + n*.12, l, h.p.z > 480 ? 500 : 130) : 0; if (k.set.y > .9) sh *= .25;
    float occ = h.tree > 0 ? clamp(.25+.16*(p.y - ground(p.xz, 4)), .2, 1.) : h.kind == 1 && p.z > 100 && p.z < 480 ? .6 : 1.;
    float3 c = alb*(lit*3.1*dif*sh + amb*occ*(1.3+.9*n.y) + amb*.22*max(0., -n.z));
    if (h.tree > 0) c += alb*lit*.9*pow(max(0., dot(d, k.glow.xyz)), 6.)*sh;
    c += own;
    if (night > .02 && h.kind != 3) { float3 q = houseAt + float3(0, 1.5, -3.2) - p; float r = dot(q, q); if (r < 900) c += alb*float3(1.,.5,.16)*night*9*max(0., dot(n, normalize(q))+.2)/(r+4); }
    // Air between here and there.
    float dist = h.t; float3 haze = mix(air(normalize(float3(d.x, .05, d.z)), k.sun.xyz), amb*1.2, .25+.45*smoothstep(4., -4., k.sun.w)) + float3(.0045,.0075,.017)*night*.6; if (k.set.y > .9) haze = amb*1.05;
    float low = exp(-max(0., p.y)*.012); float f = 1-exp(-dist*(.00007 + .00013*low + k.set.z*.0075*(.25+.75*low)));
    return mix(c, haze, f);
}

kernel void view(texture2d<float, access::read_write> out [[texture(0)]], constant Sky &k [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 size = float2(out.get_width(), out.get_height()); int s = int(k.set.w); float2 j = float2(fract(.5+s*.7549), fract(.5+s*.5698));
    float2 px = (float2(id)+j)/size; float2 q = float2((px.x-.5)*220, 86-px.y*128)/183; float3 o = float3(0, 2.5, 0), d = normalize(float3(q.x, q.y, 1)); float jit = fract(hash(float2(id))+s*.618);
    // The colour of the light on the land, and what comes from the whole sky.
    bool moon = k.glow.w > .5; float night = k.set.x, cover = k.set.y; float3 at = float3(0, Rg+.6, 0);
    float3 lit = through(at, normalize(float3(k.sun.x, max(k.sun.y, .012), k.sun.z)))*smoothstep(-2.5, 2., k.sun.w)*1.25; if (moon) lit += float3(.035,.05,.085)*night;
    float3 amb = (air(normalize(float3(0,.9,-.4)), k.sun.xyz)*.5 + air(normalize(float3(.8,.35,-.4)), k.sun.xyz)*.3 + air(normalize(float3(-.8,.35,.3)), k.sun.xyz)*.3)*.95 + float3(.0055,.0085,.018)*night + float3(.004,.0075,.018)*smoothstep(2., -4., k.sun.w)*(1-night);
    if (cover > .9) { float g = dot(amb, float3(.25,.6,.15)) + dot(lit, float3(.3,.6,.1))*.16; amb = g*float3(.93,.98,1.06); lit *= .1; }
    Hit h = trace(o, d, true, 420, jit); float3 c;
    if (h.kind == 0) c = heaven(d, k, lit, amb, jit, true);
    else if (h.kind == 2) {
        float2 w = h.p.xz; float far = 1/(1+h.t*.02); float2 e = float2(.02, 0); 
        #define WAVE(P) (.6*noise((P)*float2(.55,1.5)+3.) + .3*noise((P)*float2(1.5,3.9)) + .12*noise((P)*float2(4.1,9.7)))
        float a0 = WAVE(w), calm = .35+.9*smoothstep(.35, .7, noise(w*float2(.012,.05)+8.)); float2 g = float2(WAVE(w+e.xy)-a0, WAVE(w+e.yx)-a0)/.02;
        float3 n = normalize(float3(-g.x*.013*calm, 1, -g.y*.02*calm*(.35+.65*far))); float3 r = reflect(d, n); r.y = abs(r.y); 
        Hit m = trace(h.p+float3(0,.03,0), r, false, 170, jit); float3 up = m.kind == 0 ? heaven(r, k, lit, amb, jit, true) : paint(m, r, k, lit, amb, jit);
        up = min(up, 2.6); float fr = .03+.97*pow(1-max(0., -dot(d, n)), 5.); fr = mix(fr, 1., .18);
        float3 deep = (amb*float3(.10,.2,.2)+lit*float3(.006,.02,.019)); c = mix(deep, up*float3(.9,.95,.97), clamp(fr*1.12, 0., .95));
        float haze = 1-exp(-h.t*(.0004+k.set.z*.006)); c = mix(c, cover > .9 ? amb*1.05 : mix(air(normalize(float3(d.x,.05,d.z)), k.sun.xyz), amb, .5), haze);
    } else c = paint(h, d, k, lit, amb, jit);
    float4 was = s == 0 ? float4(0) : out.read(id); out.write(was + float4(min(c, 30.), 1), id);
}

static float3 film(float3 x) {   // ACES by Stephen Hill
    x = float3x3(float3(.59719,.076,.0284), float3(.35458,.90834,.13383), float3(.04823,.01566,.83777))*x; x = (x*(x+.0245786)-.000090537)/(x*(.983729*x+.4329510)+.238081);
    return clamp(float3x3(float3(1.60475,-.10208,-.00327), float3(-.53108,1.10813,-.07276), float3(-.07367,-.00605,1.07602))*x, 0., 1.);
}
kernel void develop(texture2d<float, access::read> in [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], constant float4 &e [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float4 v = in.read(id); float3 c = v.rgb/v.a; int2 size = int2(in.get_width(), in.get_height()); float3 b = 0; float w = 0;   // bright things bleed a little
    for (int j = -4; j <= 4; j++) for (int i = -4; i <= 4; i++) { int2 q = clamp(int2(id)+int2(i,j)*3, int2(0), size-1); float4 u = in.read(uint2(q)); float k = exp(-(i*i+j*j)*.13); b += k*min(max(u.rgb/u.a-.55/e.x, 0.), 4./e.x); w += k; }
    c = film((c + b/w*.35)*e.x); float l = dot(c, float3(.3,.59,.11)); c = mix(float3(l), c, e.y); c = pow(clamp(c, 0., 1.), 1/2.2);
    c += (hash(float2(id))-.5)/255; out.write(float4(c, 1), id);
}
