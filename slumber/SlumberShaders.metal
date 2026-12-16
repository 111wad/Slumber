#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

static inline float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static inline float valueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static inline float gaussEllipse(float2 p, float2 center, float2 invRadius) {
    float2 d = (p - center) * invRadius;
    return fast::exp(-dot(d, d));
}

/// Campo escalar orgánico 2D optimizado (4 `valueNoise` + 1 sola evaluación por píxel con `dfdx`/`dfdy`).
static inline float lavaHeight(float2 q, float t) {
    float wx = valueNoise(q * 1.45 + float2(t * 0.11, -t * 0.08)) - 0.5;
    float wy = valueNoise(q * 1.45 + float2(-t * 0.09 + 5.2, t * 0.10 + 1.7)) - 0.5;
    float2 warp = float2(wx, wy);

    float2 dp = q * 1.85 + warp * 0.95 + float2(0.0, -t * 0.06);
    float n1 = valueNoise(dp);
    float n2 = valueNoise(float2x2(0.80, -0.60, 0.60, 0.80) * dp * 2.02 + float2(17.1, 31.7));
    float detail = (n1 * 0.68 + n2 * 0.32) - 0.5;

    float2 qw = q + warp * 0.22;

    // Meseta cálida principal (centro y zona inferior-izquierda) con bordes profundos índigo arriba-izq y derecha
    float h = -0.05;
    h += 0.96 * gaussEllipse(
        qw,
        float2(-0.18 + 0.05 * fast::sin(t * 0.21), 0.24 + 0.035 * fast::cos(t * 0.17)),
        float2(1.315, 2.00)
    );
    h += 0.80 * gaussEllipse(
        qw,
        float2(0.30 + 0.045 * fast::cos(t * 0.19), 0.08 + 0.04 * fast::sin(t * 0.23)),
        float2(2.17, 1.92)
    );
    h += 0.44 * gaussEllipse(
        qw,
        float2(-0.62 + 0.04 * fast::cos(t * 0.16), 0.02 + 0.03 * fast::sin(t * 0.20)),
        float2(2.77, 3.84)
    );

    h += detail * 0.40;

    // Isla cálida superior flotando sobre el mar índigo
    h += 0.92 * gaussEllipse(
        qw,
        float2(0.02 + 0.055 * fast::cos(t * 0.20 + 0.7), -0.34 + 0.03 * fast::sin(t * 0.22)),
        float2(5.55, 6.66)
    );

    // Cráteres profundos (índigo/magenta) que flotan, se deforman y se funden suavemente
    h -= 1.06 * gaussEllipse(
        qw,
        float2(-0.56 + 0.05 * fast::sin(t * 0.23), 0.25 + 0.04 * fast::cos(t * 0.18)),
        float2(5.26, 5.55)
    );
    h -= 0.88 * gaussEllipse(
        qw,
        float2(0.23 + 0.045 * fast::cos(t * 0.21), 0.09 + 0.04 * fast::sin(t * 0.25)),
        float2(9.52, 11.36)
    );
    h -= 0.86 * gaussEllipse(
        qw,
        float2(0.05 + 0.055 * fast::sin(t * 0.19 + 1.4), 0.35 + 0.03 * fast::cos(t * 0.24)),
        float2(8.33, 13.33)
    );
    h -= 0.46 * gaussEllipse(
        qw,
        float2(-0.24 + 0.04 * fast::cos(t * 0.24 + 2.2), -0.02 + 0.035 * fast::sin(t * 0.19)),
        float2(6.25, 15.38)
    );

    return h;
}

[[ stitchable ]] half4 indigoLava(float2 position, half4 currentColor, float2 size, float time) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float invH = 1.0 / safeSize.y;
    float2 q = (position - safeSize * 0.5) * invH;
    float t = time * 0.55;

    float h = lavaHeight(q, t);

    // Derivadas hardware por píxel: antialiasing exacto + sombra papercut direccional analítica sin muestreos extra.
    float2 gradPx = float2(dfdx(h), dfdy(h));
    float gradPxLen = max(length(gradPx), 1e-5);
    float aa = clamp(gradPxLen * 1.15, 0.0012, 0.020);

    const float3 c0 = float3(0.106, 0.039, 0.247); // #1B0A3F índigo profundo
    const float3 c1 = float3(0.114, 0.169, 0.549); // #1D2B8C cobalto
    const float3 c2 = float3(0.376, 0.039, 0.510); // #600A82 morado
    const float3 c3 = float3(0.796, 0.035, 0.486); // #CB097C magenta
    const float3 c4 = float3(0.976, 0.435, 0.455); // #F96F74 coral
    const float3 c5 = float3(0.988, 0.620, 0.220); // #FC9E38 mandarina
    const float3 c6 = float3(0.988, 0.824, 0.275); // #FCD246 dorado
    const float3 c7 = float3(0.996, 0.965, 0.608); // #FEF69B crema solar

    const float t1 = 0.14;
    const float t2 = 0.22;
    const float t3 = 0.30;
    const float t4 = 0.38;
    const float t5 = 0.47;
    const float t6 = 0.56;
    const float t7 = 0.66;

    float3 col = c0;
    col = mix(col, c1, smoothstep(t1 - aa, t1 + aa, h));
    col = mix(col, c2, smoothstep(t2 - aa, t2 + aa, h));
    col = mix(col, c3, smoothstep(t3 - aa, t3 + aa, h));
    col = mix(col, c4, smoothstep(t4 - aa, t4 + aa, h));
    col = mix(col, c5, smoothstep(t5 - aa, t5 + aa, h));
    col = mix(col, c6, smoothstep(t6 - aa, t6 + aa, h));
    col = mix(col, c7, smoothstep(t7 - aa, t7 + aa, h));

    int layerIdx;
    float prevT;
    float nextT;
    if (h < t1)      { layerIdx = 0; prevT = -9.0; nextT = t1; }
    else if (h < t2) { layerIdx = 1; prevT = t1;   nextT = t2; }
    else if (h < t3) { layerIdx = 2; prevT = t2;   nextT = t3; }
    else if (h < t4) { layerIdx = 3; prevT = t3;   nextT = t4; }
    else if (h < t5) { layerIdx = 4; prevT = t4;   nextT = t5; }
    else if (h < t6) { layerIdx = 5; prevT = t5;   nextT = t6; }
    else if (h < t7) { layerIdx = 6; prevT = t6;   nextT = t7; }
    else             { layerIdx = 7; prevT = t7;   nextT = 9.0; }

    // Sombra papercut continua basada en la distancia normalizada al siguiente escalón (cero banding, cero blur)
    if (layerIdx < 7) {
        float gradUV = max(gradPxLen * safeSize.y, 0.35);
        float distToUpper = max(0.0, (nextT - h) / gradUV);
        float2 normalDir = gradPx / gradPxLen;
        float facing = smoothstep(-0.35, 0.90, dot(normalDir, float2(0.55, -0.83)));
        float shadowRadius = mix(0.008, 0.026, facing);
        float falloff = 1.0 - smoothstep(0.0, shadowRadius, distToUpper);
        float shadow = falloff * falloff * mix(0.18, 0.44, facing);
        col *= (1.0 - shadow);
    }

    // Bisel luminoso fino en el borde superior del papel recortado
    if (layerIdx > 0) {
        float edge = 1.0 - smoothstep(0.0, max(aa * 2.0, 0.0035), h - prevT);
        col += float3(0.055, 0.05, 0.065) * edge;
    }

    return half4(half3(col), 1.0h);
}
