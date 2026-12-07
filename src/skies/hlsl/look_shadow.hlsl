// The look's softer shadows: Roblox's two shadow-map blur passes (ShadowEvsmHBlurDFS_n across,
// ShadowEvsmVBlurLFS_n down, n taps), written again with the taps SPREAD times as far apart, and
// in-between taps so the wider blur stays smooth. HBLUR picks the pass: the first also turns each
// depth into the moments the shadow map keeps. P is the pass's constants: the texel size in P[2],
// the depth range in P[3], the tap weights from P[4] and the tap offsets from P[6].
// From SpawnTrap (MIT, see LICENSE-SpawnTrap.txt).
cbuffer CB1 : register(b1) { float4 P[8]; };
Texture2D Texture0Texture : register(t0);
SamplerState Texture0Sampler : register(s0);

struct BlurIn
{
    float4 position : SV_Position;
    float2 uv : TEXCOORD0;
};

float Flat(int i) { return P[i / 4][i % 4]; }
float Weight(int j) { return Flat(16 + j); }

#if HBLUR

float4 Moments(float z)
{
    float x = P[3].y / (z - P[3].x) * P[3].z + z * P[3].w;
    x = x * 2.0 - 1.0;
    float pos = exp(x * P[2].z);
    float neg = exp(-x * P[2].w);
    return float4(pos, pos * pos, -neg, neg * neg);
}

float4 main(BlurIn input) : SV_Target
{
    const int K = (TAPS - 1) / 2;
    const int R = (int)ceil(K * SPREAD);

    float4 sum = 0;
    float total = 0;

    [unroll]
    for (int m = -R; m <= R; m++)
    {
        float t = abs(m) / SPREAD;
        if (t > K)
            continue;

        int a = (int)floor(t);
        int b = min(a + 1, K);
        float w = lerp(Weight(a), Weight(b), t - a);

        float z = Texture0Texture.Sample(Texture0Sampler, input.uv + float2(m * P[2].x, 0)).x;
        sum += Moments(z) * w;
        total += w;
    }

    return sum / total;
}

#else

float Offset(int j) { return j == 0 ? 0.0 : Flat(24 + j); }

float4 Tap(float2 uv, float offset)
{
    return Texture0Texture.Sample(Texture0Sampler, uv + float2(0, offset * SPREAD * P[2].y));
}

float4 main(BlurIn input) : SV_Target
{
    const int K = (TAPS - 1) / 2;

    float4 sum = Tap(input.uv, 0) * Weight(0);
    float total = Weight(0);

    [unroll]
    for (int j = 1; j <= K; j++)
    {
        float w = Weight(j);
        float o = Offset(j);
        sum += (Tap(input.uv, o) + Tap(input.uv, -o)) * w;
        total += 2 * w;

        float wm = j == 1 ? w : 0.5 * (w + Weight(j - 1));
        float om = 0.5 * (o + Offset(j - 1));
        sum += (Tap(input.uv, om) + Tap(input.uv, -om)) * wm;
        total += 2 * wm;
    }

    return sum / total;
}

#endif
