// The look's part of Roblox's final screen passes (ImageProcess...FS), which turn the frame's light
// into the picture: the scene, its bloom, sun rays and blur added up (`Light`), the tone curve,
// and the game's colour correction (`Colour`), with each setting of the look worked in where it
// belongs. What else Roblox does in these passes (a colour-grading table between the two, then
// Highlight outlines, the vignette and its screen watermark) is not here: Roblox's own code for it
// is kept, and only the two stretches this file knows are replaced (dxbc::swap).
//
// Built three ways, by PART:
//   0  the entire plain pass, every setting off. Up to the tone curve's last step it must come out
//      instruction for instruction as Roblox's own: that is how a pass Roblox has changed is told,
//      and left alone.
//   1  the light and the tone curve, which takes the place of Roblox's from the top of the pass to
//      just before it multiplies by its white scale (P[7].x); so it hands on the curve over that.
//   2  the colour correction, which takes the place of Roblox's three rows; it reads the toned
//      colour as COLOR0.
//
// BLOOM, FXCOMP, BLUR, LINEAR and NEON say which pass this is (which textures it is given, and
// whether they hold light or its square root). The pass and its constants are as worked out in
// SpawnTrap (github.com/Spawnorix/SpawnTrap, MIT, itself built on rbxcache's sky code); CasFilter
// is AMD's FidelityFX CAS. See LICENSE-SpawnTrap.txt and LICENSE-FidelityFX-CAS.txt beside this.
cbuffer CB0 : register(b0) { float4 G[61]; };
cbuffer CB1 : register(b1) { float4 P[18]; };

Texture2D Texture0Texture : register(t0);
SamplerState Texture0Sampler : register(s0);
#if BLUR
Texture2D Texture1Texture : register(t1);
SamplerState Texture1Sampler : register(s1);
#endif
#if FXCOMP
Texture2D Texture2Texture : register(t2);
SamplerState Texture2Sampler : register(s2);
#endif
#if BLOOM || FXCOMP
Texture2D Texture3Texture : register(t3);
SamplerState Texture3Sampler : register(s3);
#endif

// Roblox's clock, which swings between 0 and 1. Only the grain reads it, to change each frame.
#define TIME (G[19].w)

// A strength for a texture that holds light (LINEAR) or its square root.
#if LINEAR
#define ENERGY(k) (k)
#else
#define ENERGY(k) sqrt(k)
#endif

static const float3 LUMA = float3(0.2126, 0.7152, 0.0722);

struct PostIn
{
    float4 position : SV_Position;
    float2 uv : TEXCOORD0;
};

float3 CasLoad(int2 p, int2 last)
{
    return saturate(Texture0Texture.Load(int3(clamp(p, int2(0, 0), last), 0)).rgb);
}

// Contrast adaptive sharpening of the scene at `uv`: more where neighbours differ little, less
// where they already differ a lot, so edges crispen without halos.
float3 CasFilter(float2 uv, float sharpness)
{
    uint w, h;
    Texture0Texture.GetDimensions(w, h);
    int2 last = int2(w, h) - 1;
    int2 sp = int2(uv * float2(w, h));

    float3 b = CasLoad(sp + int2( 0, -1), last);
    float3 d = CasLoad(sp + int2(-1,  0), last);
    float3 e = CasLoad(sp, last);
    float3 f = CasLoad(sp + int2( 1,  0), last);
    float3 h2 = CasLoad(sp + int2( 0,  1), last);

    float3 mn = min(min(min(d, e), f), min(b, h2));
    float3 mx = max(max(max(d, e), f), max(b, h2));

    float3 rcpM = 1.0 / max(mx, 1.0 / 65536.0);
    float3 amp = saturate(min(mn, 1.0 - mx) * rcpM);

    amp = sqrt(amp);

    float peak = -1.0 / lerp(8.0, 5.0, saturate(sharpness));
    float wG = amp.g * peak;

    float rcpWeight = 1.0 / (1.0 + 4.0 * wG);
    return saturate((b * wG + d * wG + f * wG + h2 * wG + e) * rcpWeight);
}

// Roblox's own tone curve, its constants set by the game: a ratio, then its white scale.
float3 RobloxRatio(float3 x)
{
    float3 top = x * (P[6].xxx * x + P[6].yyy);
    float3 bottom = x * (P[6].xxx * x + P[6].zzz) + P[6].www;
    return top / bottom;
}

float3 RobloxCurve(float3 x)
{
    return RobloxRatio(x) * P[7].xxx;
}

static const float3x3 AgxInset =
{
    0.842479062253094, 0.0423282422610123, 0.0423756549057051,
    0.0784335999999992, 0.878468636469772, 0.0784336,
    0.0792237451477643, 0.0791661274605434, 0.879142973793104
};

static const float3x3 AgxOutset =
{
    1.19687900512017, -0.0528968517574562, -0.0529716355144438,
    -0.0980208811401368, 1.15190312990417, -0.0980434501171241,
    -0.0990297440797205, -0.0989611768448433, 1.15107367264116
};

float3 AgxContrast(float3 x)
{
    float3 x2 = x * x;
    float3 x4 = x2 * x2;
    return 15.5 * x4 * x2 - 40.14 * x4 * x + 31.96 * x4 - 6.868 * x2 * x + 0.4298 * x2 + 0.1191 * x - 0.00232;
}

float3 AgxCurve(float3 x, float power, float saturation)
{
    const float minEv = -12.47393;
    const float maxEv = 4.026069;

    x = mul(max(x, 1e-10), AgxInset);
    x = clamp(log2(x), minEv, maxEv);
    x = (x - minEv) / (maxEv - minEv);
    x = AgxContrast(x);

    x = pow(max(x, 0.0), power);
    float luma = dot(x, LUMA);
    x = luma + saturation * (x - luma);

    return max(mul(x, AgxOutset), 0.0);
}

float3 AcesCurve(float3 x)
{
    x *= 0.6;
    x = saturate(x * (2.51 * x + 0.03) / (x * (2.43 * x + 0.59) + 0.14));
    return pow(x, 1.0 / 2.2);
}

// The picture's light to what is shown. Another curve than Roblox's is scaled so mid grey comes
// out where Roblox's puts it, so a game keeps its brightness.
float3 ToneCurve(float3 x)
{
#if TONE == 0
    return RobloxCurve(x);
#else
    #if TONE == 3
        float3 ours = AcesCurve(x);
        float ourGrey = AcesCurve(0.18.xxx).g;
    #else
        #if TONE == 2
            #define AGX_LOOK 1.35, 1.4
        #elif TONE == 4
            #define AGX_LOOK 1.3, 1.15
        #else
            #define AGX_LOOK 1.0, 1.0
        #endif
        float3 ours = AgxCurve(x, AGX_LOOK);
        float ourGrey = AgxCurve(0.18.xxx, AGX_LOOK).g;
    #endif
    float robloxGrey = saturate(RobloxCurve(0.18.xxx).g);
    float s = robloxGrey * (1.0 - ourGrey) / max(ourGrey * (1.0 - robloxGrey), 1e-4);
    s = clamp(s, 0.5, 3.0);
    return s * ours / (1.0 + (s - 1.0) * ours);
#endif
}

uint Hash(uint x)
{
    x ^= x >> 16; x *= 0x7feb352d;
    x ^= x >> 15; x *= 0x846ca68b;
    x ^= x >> 16;
    return x;
}

#if HAS_GLOW
// Bloom kept to what is truly bright, and its colour kept: a tight glow round neon rather than a
// haze over the picture.
float3 ShapeGlow(float3 b)
{
    float l = max(dot(b, LUMA), 0);
    b *= l * l / (l * l + GLOWKNEE * GLOWKNEE + 1e-6);
    float lb = dot(b, LUMA);
    return max(lerp(lb.xxx, b, GLOWSAT), 0);
}
#endif

#if HAS_COLOUR
// The colour grade, on the finished picture: saturation with more of it for dull colours, contrast
// as a soft S-curve that leaves black and white where they are, light and shade tinted apart.
float3 Grade(float3 c)
{
    float3 x = max(c, 0);
    float l = dot(x, LUMA);
    float s = max(x.r, max(x.g, x.b)) - min(x.r, min(x.g, x.b));
    x = lerp(l.xxx, x, SATURATION + VIBRANCE * (1 - saturate(s)));
    float3 y = saturate(x);
    x = lerp(x, y * y * (3 - 2 * y) + (x - y), CONTRAST);
    x += lerp(SHADE, LIGHT, saturate(l));
    x *= TINT;
    return max(x, 0);
}
#endif

// The frame's light at `uv`: the scene with its bloom, sun rays and blur.
float3 Light(float2 uv)
{
#if HAS_SHARP
    // Faded in over the first third of the setting, so a little is a little.
    float3 c = lerp(Texture0Texture.Sample(Texture0Sampler, uv).rgb, CasFilter(uv, SHARP), saturate(SHARP * 3.0));
#else
    float3 c = Texture0Texture.Sample(Texture0Sampler, uv).rgb;
#endif

#if HAS_CHROMA
    // Lens fringe: red and blue read a little apart, more toward the edges.
    uint cw, ch;
    Texture0Texture.GetDimensions(cw, ch);
    float2 shift = (uv - 0.5) * CHROMA;
    shift.x *= min(1.0, (16.0 / 9.0) * ch / max(cw, 1u));
    c.r = Texture0Texture.Sample(Texture0Sampler, uv + shift).r;
    c.b = Texture0Texture.Sample(Texture0Sampler, uv - shift).b;
#endif

    float3 hdr;

#if FXCOMP
    float2 fxUv = min(uv, P[13].xy);
    float3 fx = Texture2Texture.Sample(Texture2Sampler, fxUv).rgb;
    float3 bloom = Texture3Texture.Sample(Texture3Sampler, min(uv, P[13].zw)).rgb;
    #if HAS_GLOW
        bloom = ShapeGlow(bloom);
    #endif
    #if HAS_BLOOMK
        bloom *= ENERGY(BLOOMK);
    #endif
    #if HAS_RAYSK
        fx *= ENERGY(RAYSK);
    #endif
    #if LINEAR
        hdr = c * c * 4 + bloom;
        hdr = fx * P[5].w + hdr;
    #else
        fx *= P[5].w;
        bloom = bloom * bloom * 4;
        hdr = c * c * 4 + bloom;
        hdr = fx * fx + hdr;
    #endif
#elif BLOOM
    float3 bloom = Texture3Texture.Sample(Texture3Sampler, min(uv, P[13].zw)).rgb;
    #if NEON
        // Low-quality neon: what is brighter than a threshold glows by itself.
        float glow = max(max(max(c.x, c.y), c.z) - P[11].y, 0) * P[11].x * 3.3;
        bloom = c * glow * 2 + bloom;
    #endif
    #if HAS_GLOW
        bloom = ShapeGlow(bloom);
    #endif
    #if HAS_BLOOMK
        bloom *= ENERGY(BLOOMK);
    #endif
    #if LINEAR
        hdr = c * c * 4 + bloom;
    #else
        bloom = bloom * bloom * 4;
        hdr = c * c * 4 + bloom;
    #endif
#else
    hdr = c * c * 4;
#endif

#if BLUR
    // A BlurEffect or depth of field: the picture drawn toward a blurred copy by the game's amount.
    float3 blurred = Texture1Texture.Sample(Texture1Sampler, min(uv, P[12].zw)).rgb;
    #if HAS_BLURK
        hdr = saturate(P[5].x * BLURK) * (blurred * blurred * 4 - hdr) + hdr;
    #else
        hdr = P[5].x * (blurred * blurred * 4 - hdr) + hdr;
    #endif
#endif

    return hdr;
}

// The toned colour to the finished one, before anything Roblox draws over it.
float3 Colour(float3 toned, float2 uv)
{
    // The game's colour correction: brightness, contrast, saturation and tint as a matrix.
    float3 graded;
    graded.x = dot(toned, P[2].xyz) + P[2].w;
    graded.y = dot(toned, P[3].xyz) + P[3].w;
    graded.z = dot(toned, P[4].xyz) + P[4].w;
#if HAS_CCK
    graded = lerp(toned, graded, CCK);
#endif

#if HAS_COLOUR
    graded = Grade(graded);
#endif

#if HAS_GRAIN
    // Film grain, new each frame, strongest in the mid tones. P[0].xy is the target's size.
    uint2 px = uint2(uv * P[0].xy);
    uint seed = Hash(px.x + Hash(px.y + Hash(asuint(TIME))));
    float noise = (seed & 0xffff) / 65535.0 - 0.5;
    float luma = dot(saturate(graded), LUMA);
    graded += noise * GRAIN * (1.0 - abs(luma * 2.0 - 1.0) * 0.6);
#endif

    return graded;
}

#if PART == 1

float4 main(PostIn input) : SV_Target
{
    float3 hdr = Light(input.uv);
#if TONE == 0
    return float4(RobloxRatio(hdr), 1.0);
#else
    return float4(ToneCurve(hdr) / max(P[7].x, 1e-6), 1.0);
#endif
}

#elif PART == 2

float4 main(float4 toned : COLOR0, float2 uv : TEXCOORD0) : SV_Target
{
    return float4(Colour(toned.rgb, uv), 1.0);
}

#else

float4 main(PostIn input) : SV_Target
{
    float3 graded = Colour(RobloxCurve(Light(input.uv)), input.uv);
    // Roblox's vignette, here so the compiler lays the pass out as it did Roblox's.
    [branch] if (P[8].x < 1.0)
    {
        float2 d = float2(0.5 - P[8].y, 0.5) - input.uv;
        graded *= saturate((dot(d, d) - P[8].x) * -20.0);
    }
    return float4(graded, 1.0);
}

#endif
