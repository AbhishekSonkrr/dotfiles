#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float aspect;
    float useMask;
};

layout(binding = 1) uniform sampler2D srcA;
layout(binding = 2) uniform sampler2D srcB;
layout(binding = 3) uniform sampler2D maskTex;

float hash(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash(i + vec2(0.0, 0.0)), hash(i + vec2(1.0, 0.0)), u.x),
        mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
}

float fbm(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * noise(p);
        p *= 2.03;
        a *= 0.5;
    }
    return v;
}

void main() {
    vec2 uv = qt_TexCoord0;
    float t = clamp(progress, 0.0, 1.0);

    vec2 px = vec2(1.2 / 1920.0, 1.2 / 1080.0);
    float subj = texture(maskTex, uv).r;
    float mL = texture(maskTex, clamp(uv - vec2(px.x, 0.0), 0.0, 1.0)).r;
    float mR = texture(maskTex, clamp(uv + vec2(px.x, 0.0), 0.0, 1.0)).r;
    float mU = texture(maskTex, clamp(uv - vec2(0.0, px.y), 0.0, 1.0)).r;
    float mD = texture(maskTex, clamp(uv + vec2(0.0, px.y), 0.0, 1.0)).r;
    float maskEdge = smoothstep(0.06, 0.26, abs(mR - mL) + abs(mD - mU));

    // Fallback edge detection if a wallpaper has no foreground character mask
    vec3 cL = texture(srcB, clamp(uv - vec2(px.x, 0.0), 0.0, 1.0)).rgb;
    vec3 cR = texture(srcB, clamp(uv + vec2(px.x, 0.0), 0.0, 1.0)).rgb;
    vec3 cU = texture(srcB, clamp(uv - vec2(0.0, px.y), 0.0, 1.0)).rgb;
    vec3 cD = texture(srcB, clamp(uv + vec2(0.0, px.y), 0.0, 1.0)).rgb;
    float imgEdge = smoothstep(0.10, 0.34, length(cR - cL) + length(cD - cU));

    float maskSum =
        texture(maskTex, vec2(0.50, 0.50)).r +
        texture(maskTex, vec2(0.28, 0.50)).r +
        texture(maskTex, vec2(0.72, 0.50)).r +
        texture(maskTex, vec2(0.50, 0.30)).r +
        texture(maskTex, vec2(0.50, 0.72)).r +
        texture(maskTex, vec2(0.32, 0.32)).r +
        texture(maskTex, vec2(0.68, 0.32)).r +
        texture(maskTex, vec2(0.32, 0.72)).r +
        texture(maskTex, vec2(0.68, 0.72)).r;
    float hasMask = useMask * smoothstep(0.02, 0.25, maskSum);

    float outline = mix(imgEdge, maskEdge, hasMask);
    float subjectMask = mix(imgEdge * 0.6, smoothstep(0.25, 0.75, subj), hasMask);

    // Phase 1 (0.00 -> 0.48): Sweep top-to-bottom drawing a monochrome (non-colored) outline
    float sketchPath = uv.y * 0.75 + fbm(uv * 3.5) * 0.15;
    float penDrawn = smoothstep(sketchPath - 0.05, sketchPath + 0.05, t * 1.85);
    float charTrace = outline * penDrawn;

    // Phase 2 (0.38 -> 0.70): Character fills in
    float charFill = subjectMask * smoothstep(0.38, 0.70, t);

    // Phase 3 (0.58 -> 0.98): Radial expansion reveals the background outward
    vec2 d = uv - vec2(0.5, 0.5);
    d.x *= aspect;
    float dist = length(d) / length(vec2(0.5 * aspect, 0.5));
    float bgPhase = smoothstep(0.58, 0.98, t);
    float bgReveal = smoothstep(bgPhase + 0.08, bgPhase - 0.08, dist * 0.92 + fbm(uv * 4.0) * 0.08);

    float fillMask = clamp(max(charFill, bgReveal), 0.0, 1.0);
    float sketchAlpha = clamp(charTrace * (1.0 - fillMask), 0.0, 1.0);

    vec4 colA = texture(srcA, uv) * (1.0 - 0.35 * smoothstep(0.0, 0.4, t));
    vec4 colB = texture(srcB, uv);
    vec4 baseMix = mix(colA, colB, fillMask);
    float bgLuma = dot(baseMix.rgb, vec3(0.299, 0.587, 0.114));
    vec3 outlineCol = mix(vec3(0.90), vec3(0.08), step(0.45, bgLuma));
    vec4 res = mix(baseMix, vec4(outlineCol, 1.0), sketchAlpha);
    fragColor = res * qt_Opacity;
}
