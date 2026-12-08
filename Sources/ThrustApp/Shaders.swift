// Metal shader source, compiled at launch.
let shaderSource = #"""
#include <metal_stdlib>
using namespace metal;

struct FSOut {
    float4 position [[position]];
    float2 uv;
};

vertex FSOut fullscreenVertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    FSOut o;
    o.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    o.uv = float2(p.x, 1.0 - p.y);
    return o;
}

// ---------------------------------------------------------------- noise

float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float vnoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float a = hash21(i);
    float b = hash21(i + float2(1, 0));
    float c = hash21(i + float2(0, 1));
    float d = hash21(i + float2(1, 1));
    float2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(float2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 5; i++) {
        v += a * vnoise(p);
        p = p * 2.03 + float2(17.1, 9.7);
        a *= 0.5;
    }
    return v;
}

float ridge(float2 p) {
    float n = vnoise(p) * 0.6 + vnoise(p * 2.1 + 3.7) * 0.4;
    return 1.0 - abs(n * 2.0 - 1.0);
}

// ---------------------------------------------------------------- terrain + backdrop

struct TerrainU {
    float4 cam;        // xy centre, zw view size in world units
    float4 params;     // x time, y ambient, z world units per pixel, w seed
    float4 level;      // xy level size, z planet x, w grid top y
    float4 rockA;
    float4 rockB;
    float4 rockC;
    float4 edge;
    float4 skyTop;
    float4 skyBottom;
    float4 cave;
    float4 planet;     // rgb planet tint, w ring tilt
    float4 lightPos[6];  // xy position, z radius, w intensity
    float4 lightCol[6];
};

float sdfAt(texture2d<float> t, sampler s, float2 w, float2 size) {
    return t.sample(s, w / size).r;
}

float3 stars(float2 p, float density, float t) {
    float2 cell = floor(p);
    float2 f = fract(p);
    float h = hash21(cell);
    if (h > density) { return float3(0); }
    float2 c = float2(hash21(cell + 7.1), hash21(cell + 3.3)) * 0.8 + 0.1;
    float d = length(f - c);
    float tw = 0.65 + 0.35 * sin(t * (1.0 + h * 4.0) + h * 40.0);
    float b = smoothstep(0.08, 0.0, d) * tw;
    float hue = hash21(cell + 1.7);
    float3 col = mix(float3(0.7, 0.8, 1.0), float3(1.0, 0.85, 0.7), hue);
    return col * b * (0.6 + 1.6 * h / density);
}

float3 backdrop(float2 w, constant TerrainU& u, float depth) {
    float t = u.params.x;
    float2 cam = u.cam.xy;
    // Sky: gradient, two star layers and a ringed giant planet, all with parallax.
    float above = w.y - u.level.w;
    float sk = clamp(above / 900.0 + 0.5, 0.0, 1.0);
    float3 sky = mix(u.skyBottom.rgb, u.skyTop.rgb, sk);
    float2 sp1 = (w - cam * 0.85) / 26.0;
    float2 sp2 = (w - cam * 0.93) / 14.0;
    sky += stars(sp1, 0.05, t) * 1.6;
    sky += stars(sp2, 0.09, t * 1.3) * 0.6;
    // Nebula wisps
    float neb = fbm((w - cam * 0.9) * 0.0018 + float2(u.params.w, 0));
    sky += u.planet.rgb * 0.05 * smoothstep(0.45, 0.9, neb);

    float2 anchor = cam + float2(u.cam.z * 0.27, u.cam.w * 0.2);
    float2 pc = anchor - (cam - float2(u.level.z, u.level.w)) * 0.04;
    float2 pp = w - pc;
    float pr = u.cam.w * 0.15;
    float pd = length(pp);
    float3 planet = float3(0);
    float planetMask = smoothstep(pr + 1.5, pr - 1.5, pd);
    if (pd < pr * 1.3) {
        float2 q = pp / pr;
        float bands = fbm(float2(q.y * 6.0 + fbm(q * 3.0) * 1.5, q.x * 0.7 + t * 0.004));
        float3 base = mix(u.planet.rgb * 0.45, u.planet.rgb * 1.05, bands);
        float3 n = float3(q, sqrt(max(0.0, 1.0 - dot(q, q))));
        float lit = clamp(dot(n, normalize(float3(-0.6, 0.5, 0.45))), 0.0, 1.0);
        planet = base * (0.06 + 0.95 * lit);
        float rim = smoothstep(pr * 1.25, pr, pd) * (1.0 - planetMask);
        sky += u.planet.rgb * rim * 0.18;
    }
    // Ring: an ellipse band, in front of the lower half of the planet.
    float2 rq = float2(pp.x, (pp.y + pp.x * u.planet.w) * 3.4);
    float rd = length(rq);
    float ring = smoothstep(pr * 1.35, pr * 1.42, rd) * smoothstep(pr * 2.05, pr * 1.95, rd);
    ring *= 0.55 + 0.45 * vnoise(float2(rd * 0.06, 0.0));
    float front = step(0.0, -(pp.y + pp.x * u.planet.w)) ;
    float3 ringCol = mix(u.planet.rgb, float3(0.9, 0.85, 0.8), 0.4) * 0.55;
    sky = mix(sky, planet, planetMask * (1.0 - ring * front * 0.8));
    sky = mix(sky, sky + ringCol, ring * (front + (1.0 - planetMask) * (1.0 - front)) * 0.5);

    // Caves: dark, with a dim parallax back wall of rock.
    float2 bp = w - cam * 0.35;
    float back = fbm(bp * 0.004) * 0.7 + ridge(bp * 0.011) * 0.3;
    float3 cave = u.cave.rgb * (0.35 + 0.9 * back);
    float strata = sin(bp.y * 0.02 + fbm(bp * 0.003) * 6.0) * 0.5 + 0.5;
    cave *= 0.8 + 0.3 * strata;
    // Floating dust catching the light
    float2 dp = (w - cam * 0.6) / 40.0 + float2(0.0, t * 0.05);
    cave += stars(dp, 0.04, t) * u.edge.rgb * 0.12;

    float underground = smoothstep(-30.0, 140.0, depth);
    return mix(sky, cave, underground);
}

fragment float4 terrainFragment(FSOut in [[stage_in]],
                                constant TerrainU& u [[buffer(0)]],
                                texture2d<float> sdfTex [[texture(0)]],
                                sampler s [[sampler(0)]]) {
    float2 w = float2(u.cam.x + (in.uv.x - 0.5) * u.cam.z, u.cam.y + (0.5 - in.uv.y) * u.cam.w);
    float4 size_and_pad = u.level;
    float2 size = size_and_pad.xy;
    float2 sd = sdfTex.sample(s, w / size).rg;
    float d = sd.r;
    float depth = sd.g;
    float px = u.params.z;
    float ambient = u.params.y;
    float t = u.params.x;

    // Mask wide screens outside the 4:3 active arcade playfield cleanly
    if (u.cave.w > 0.01 && u.cave.w < 0.999) {
        float halfW = u.cave.w * 0.5;
        float dx = abs(in.uv.x - 0.5) - halfW;
        if (dx > 0.0) {
            float3 railGlow = u.edge.rgb * exp(-dx * 140.0) * 0.35;
            return float4(float3(0.012, 0.016, 0.032) + railGlow, 1.0);
        }
    }

    float3 bg = backdrop(w, u, depth);
    // Darkness swallows the caves (but not the sky) on unlit worlds.
    float underground = smoothstep(-30.0, 140.0, depth);
    bg *= mix(1.0, ambient * 0.6 + 0.04, underground);

    // ---- Rock
    float e = 2.0;
    float2 g = float2(sdfAt(sdfTex, s, w + float2(e, 0), size) - sdfAt(sdfTex, s, w - float2(e, 0), size),
                      sdfAt(sdfTex, s, w + float2(0, e), size) - sdfAt(sdfTex, s, w - float2(0, e), size));
    float gl = length(g);
    float2 nrm = gl > 1e-4 ? g / gl : float2(0, 1);

    float warp = fbm(w * 0.003 + u.params.w);
    float strata = sin(w.y * 0.035 + warp * 6.0 + sin(w.x * 0.004) * 1.5) * 0.5 + 0.5;
    float broad = fbm(w * 0.012);
    float fine = fbm(w * 0.09);
    float3 rock = mix(u.rockA.rgb, u.rockB.rgb, smoothstep(0.2, 0.8, strata));
    rock = mix(rock, u.rockC.rgb, smoothstep(0.62, 0.82, broad) * 0.35);
    rock *= 0.72 + 0.42 * broad + 0.14 * (fine - 0.5);
    // Thin fracture lines
    float cr = ridge(w * 0.009 + warp * 1.7);
    rock *= 1.0 - smoothstep(0.982, 0.998, cr) * 0.3;
    // Pebbled grain
    float peb = vnoise(w * 0.08);
    rock *= 0.93 + 0.14 * smoothstep(0.55, 0.78, peb);
    // Glinting mineral flecks
    float2 mc = floor(w / 7.0);
    float mh = hash21(mc + 31.0);
    float fleck = step(0.992, mh) * smoothstep(0.35, 0.0, length(fract(w / 7.0) - 0.5));
    fleck *= 0.5 + 0.5 * sin(t * 2.0 + mh * 60.0);

    // Bevel: the outermost band of rock tilts towards the edge.
    float inside = -d;
    float bevel = 1.0 - smoothstep(0.0, 11.0, inside);
    float3 N = normalize(float3(nrm * bevel * 1.6, 1.0));
    float3 L = normalize(float3(-0.55, 0.75, 0.55));
    float diffuse = clamp(dot(N, L), 0.0, 1.0);
    float deep = smoothstep(8.0, 110.0, inside);
    float3 lit = rock * (0.35 + 0.85 * diffuse) * (1.0 - 0.6 * deep) * ambient;

    // Dynamic lights: ship engine, lamp, explosions, reactor glow.
    float3 dyn = float3(0);
    float3 bgDyn = float3(0);
    for (int i = 0; i < 6; i++) {
        float4 lp = u.lightPos[i];
        if (lp.w <= 0.0) { continue; }
        float2 toL = lp.xy - w;
        float dist = length(toL);
        if (dist > lp.z) { continue; }
        float att = 1.0 - dist / lp.z;
        att *= att;
        float3 Ld = normalize(float3(toL, 45.0));
        float nl = clamp(dot(N, Ld), 0.0, 1.0);
        // Soft shadow: march through the distance field towards the light.
        float shadow = 1.0;
        if (i < 3) {
            float2 dir = toL / max(dist, 1e-3);
            float tt = 12.0;
            for (int k = 0; k < 10; k++) {
                if (tt >= dist - 6.0) { break; }
                float sdv = sdfAt(sdfTex, s, w + dir * tt, size);
                shadow = min(shadow, clamp((sdv + 3.0) / 8.0, 0.0, 1.0));
                tt += max(6.0, abs(sdv) * 0.8);
            }
        }
        float surfaceBand = exp(-inside / 45.0);
        dyn += lp.w * u.lightCol[i].rgb * att * (0.3 + nl) * surfaceBand * shadow;
        bgDyn += lp.w * u.lightCol[i].rgb * att * shadow;
    }
    lit += rock * dyn * (ambient < 0.5 ? 3.0 : 1.4);
    lit += u.edge.rgb * fleck * (0.4 * ambient + length(dyn) * 0.5);

    // Glowing outline, the planet's signature colour.
    float rim = smoothstep(-2.2, -0.5, d) * smoothstep(0.4, -0.4, d);
    float rimLight = max(ambient, 0.08) + length(dyn) * 0.9;
    float3 rimCol = u.edge.rgb * rim * 2.1 * rimLight;

    float coverage = smoothstep(px, -px, d);
    float3 col = mix(bg + bgDyn * underground * (u.cave.rgb * 2.5 + 0.015), lit, coverage) + rimCol;
    // Soft halo hugging the rock outside.
    float halo = exp(-max(d, 0.0) / 5.5) * (1.0 - coverage);
    col += u.edge.rgb * halo * 0.16 * rimLight;
    if (u.cave.w > 0.01 && u.cave.w < 0.999) {
        float halfW = u.cave.w * 0.5;
        float borderDist = abs(abs(in.uv.x - 0.5) - halfW);
        float rail = smoothstep(0.0028, 0.0, borderDist);
        col = mix(col, max(col, u.edge.rgb * 1.15), rail * 0.72);
    }
    return float4(col, 1.0);
}

// ---------------------------------------------------------------- sprites

struct SpriteInst {
    float4 posSize;   // centre xy, size zw
    float4 uv;        // u0 vTop u1 vBottom
    float4 color;     // premultiplied; alpha 0 = additive
    float4 extra;     // x rotation
};

struct SpriteU {
    float4 xform;     // xy camera, zw scale to NDC
};

struct SVOut {
    float4 position [[position]];
    float2 uv;
    float4 color;
};

vertex SVOut spriteVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                          const device SpriteInst* inst [[buffer(0)]],
                          constant SpriteU& u [[buffer(1)]]) {
    SpriteInst s = inst[iid];
    float2 corner = float2(vid & 1, vid >> 1);
    float2 local = (corner - 0.5) * s.posSize.zw;
    float c = cos(s.extra.x), sn = sin(s.extra.x);
    float2 p = float2(local.x * c - local.y * sn, local.x * sn + local.y * c) + s.posSize.xy;
    SVOut o;
    o.position = float4((p.x - u.xform.x) * u.xform.z, (p.y - u.xform.y) * u.xform.w, 0.0, 1.0);
    o.uv = float2(mix(s.uv.x, s.uv.z, corner.x), mix(s.uv.w, s.uv.y, corner.y));
    o.color = s.color;
    return o;
}

fragment float4 spriteFragment(SVOut in [[stage_in]], texture2d<float> tex [[texture(0)]], sampler s [[sampler(0)]]) {
    return tex.sample(s, in.uv) * in.color;
}

fragment float4 retroBlitFragment(FSOut in [[stage_in]],
                                  texture2d<float> retro [[texture(0)]],
                                  sampler s [[sampler(0)]],
                                  constant float4& aspectParams [[buffer(0)]]) {
    float viewRatio = aspectParams.x;
    float targetRatio = aspectParams.y;
    float2 uv = in.uv;
    if (viewRatio > targetRatio) {
        float fracW = targetRatio / viewRatio;
        float pad = (1.0 - fracW) * 0.5;
        if (uv.x < pad || uv.x > 1.0 - pad) { return float4(0, 0, 0, 1); }
        uv.x = (uv.x - pad) / fracW;
    } else {
        float fracH = viewRatio / targetRatio;
        float pad = (1.0 - fracH) * 0.5;
        if (uv.y < pad || uv.y > 1.0 - pad) { return float4(0, 0, 0, 1); }
        uv.y = (uv.y - pad) / fracH;
    }
    return float4(retro.sample(s, uv).rgb, 1.0);
}

// ---------------------------------------------------------------- bloom

fragment float4 bloomPrefilter(FSOut in [[stage_in]], texture2d<float> src [[texture(0)]],
                               sampler s [[sampler(0)]], constant float4& p [[buffer(0)]]) {
    float2 t = p.zw;
    float3 c = src.sample(s, in.uv + t * float2(-0.5, -0.5)).rgb
             + src.sample(s, in.uv + t * float2(0.5, -0.5)).rgb
             + src.sample(s, in.uv + t * float2(-0.5, 0.5)).rgb
             + src.sample(s, in.uv + t * float2(0.5, 0.5)).rgb;
    c *= 0.25;
    float br = max(c.r, max(c.g, c.b));
    float knee = p.y;
    float soft = clamp(br - p.x + knee, 0.0, 2.0 * knee);
    soft = soft * soft / (4.0 * knee + 1e-4);
    float contrib = max(soft, br - p.x) / max(br, 1e-4);
    return float4(min(c * contrib, float3(60.0)), 1.0);
}

fragment float4 bloomDown(FSOut in [[stage_in]], texture2d<float> src [[texture(0)]],
                          sampler s [[sampler(0)]], constant float4& p [[buffer(0)]]) {
    float2 t = p.zw;
    float3 a = src.sample(s, in.uv + t * float2(-1, -1)).rgb;
    float3 b = src.sample(s, in.uv + t * float2(1, -1)).rgb;
    float3 c = src.sample(s, in.uv + t * float2(-1, 1)).rgb;
    float3 d = src.sample(s, in.uv + t * float2(1, 1)).rgb;
    float3 e = src.sample(s, in.uv).rgb;
    return float4((a + b + c + d) * 0.125 + e * 0.5, 1.0);
}

fragment float4 bloomUp(FSOut in [[stage_in]], texture2d<float> src [[texture(0)]],
                        sampler s [[sampler(0)]], constant float4& p [[buffer(0)]]) {
    float2 t = p.zw * p.x;
    float3 c = src.sample(s, in.uv).rgb * 4.0;
    c += (src.sample(s, in.uv + t * float2(-1, 0)).rgb + src.sample(s, in.uv + t * float2(1, 0)).rgb
        + src.sample(s, in.uv + t * float2(0, -1)).rgb + src.sample(s, in.uv + t * float2(0, 1)).rgb) * 2.0;
    c += src.sample(s, in.uv + t * float2(-1, -1)).rgb + src.sample(s, in.uv + t * float2(1, -1)).rgb
       + src.sample(s, in.uv + t * float2(-1, 1)).rgb + src.sample(s, in.uv + t * float2(1, 1)).rgb;
    return float4(c / 16.0 * p.y, 1.0);
}

// ---------------------------------------------------------------- composite

struct CompU {
    float4 a;      // x mode, y bloom strength, z time, w fade (0 = black)
    float4 res;    // xy output pixels, zw unused
    float4 flash;  // rgb flash colour * amount
    float4 shake;  // xy uv offset
};

float3 aces(float3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

fragment float4 compositeFragment(FSOut in [[stage_in]],
                                  texture2d<float> scene [[texture(0)]],
                                  texture2d<float> bloom [[texture(1)]],
                                  sampler s [[sampler(0)]],
                                  constant CompU& u [[buffer(0)]]) {
    int mode = int(u.a.x + 0.5);
    float2 uv = in.uv;
    float2 res = u.res.xy;
    float t = u.a.z;

    if (mode == 1) {
        // Arcade CRT: barrel curve
        float2 cc = uv * 2.0 - 1.0;
        cc *= 1.0 + dot(cc, cc) * float2(0.035, 0.05);
        uv = cc * 0.5 + 0.5;
        if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) { return float4(0, 0, 0, 1); }
    }

    float2 suv = uv;
    float3 col;
    if (mode == 0) {
        float2 dir = (uv - 0.5);
        float ca = 0.0005 * dot(dir, dir) * 4.0;
        col.r = scene.sample(s, uv - dir * ca).r;
        col.g = scene.sample(s, uv).g;
        col.b = scene.sample(s, uv + dir * ca).b;
    } else {
        col = scene.sample(s, suv).rgb;
    }
    float3 bl = bloom.sample(s, suv).rgb;
    col += bl * u.a.y;
    col += u.flash.rgb;

    if (mode == 2) {
        col = clamp(col, 0.0, 1.0) * u.a.w;
        return float4(col, 1.0);
    }

    col = aces(col * 1.05);
    // Vignette
    float2 v = uv - 0.5;
    col *= 1.0 - dot(v, v) * (mode == 1 ? 0.9 : 0.55);

    if (mode == 1) {
        float line = sin(uv.y * res.y * 3.14159 / 3.0) * 0.5 + 0.5;
        col *= 0.72 + 0.28 * line;
        int m = int(floor(in.position.x)) % 3;
        float3 mask = m == 0 ? float3(1.0, 0.82, 0.82) : (m == 1 ? float3(0.82, 1.0, 0.82) : float3(0.82, 0.82, 1.0));
        col *= mask * 1.12;
    } else {
        // Fine film grain
        float gr = hash21(in.position.xy + fract(t) * 91.0) - 0.5;
        col += gr * 0.018;
    }
    col *= u.a.w;
    return float4(col, 1.0);
}
"""#
