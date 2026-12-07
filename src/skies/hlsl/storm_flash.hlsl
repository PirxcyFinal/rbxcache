// The storm's lightning over the whole picture, spliced onto the end of Roblox's final screen
// passes (dxbc::splice, pack::post_family): when a bolt strikes in the sky, the scene lights up
// with it for that moment, in the bolt's colour. `c` is the colour the pass was about to write.
//
// The strikes are timed exactly as in storm_effect.hlsl (same clock, pace, place and hashes), so
// the picture flashes with the bolt the sky draws; the sky's settings (LIGHTNING, SOFT,
// BOLT_COLOUR) are defined ahead of this file. Roblox's globals are not confirmed to reach these
// passes: with none bound every global reads zero, and then nothing happens.
cbuffer Globals : register(b0) { float4 G[20]; };

float Hash1(float x) { return frac(sin(x * 127.1) * 43758.5453); }
float Hash2(float2 p) { return frac(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }

// rain_functions.hlsl's Pace, which the storm times its strikes by.
float Pace(float clock)
{
    float c = min(saturate(clock), 0.999);
    return (0.65 * asin(c)) + (0.175 * log((1.0 + c) / (1.0 - c))) + (lerp(0.2, 0.1, SOFT) * log(max(c, 0.0001) + (0.06 * SOFT)));
}

float4 main(float4 c : COLOR0) : SV_Target
{
    float clock = G[19].w;
    float seed = Hash2(floor(G[11].xz / 48.0));
    float drive = Pace(clock) * 1.34;
    float beat = floor(drive + seed);
    float swell = sin(3.14159265 * saturate(frac(drive + seed) / 0.45));
    swell *= swell;
    // The near strike, as bright as the sky draws it, and the rarer distant one, dimmer.
    float near_ = step(0.55, Hash1(beat + 4.2)) * (0.45 + (0.55 * smoothstep(0.35, 0.90, clock)));
    float far_ = step(0.82, Hash1(beat + 9.1)) * 0.35;
    float flash = max(near_, far_) * swell * LIGHTNING;
    // Nothing without the globals: the camera's view-projection is never all zero in a game.
    flash *= step(1e-6, dot(abs(G[0]), float4(1.0, 1.0, 1.0, 1.0)));
    // Lit, not washed out: more on what is dark, and in the bolt's own colour.
    float3 lit = BOLT_COLOUR * float3(0.875, 0.91764706, 1.0);
    float3 x = max(c.rgb, 0.0);
    x += flash * 0.35 * lit * (1.0 - saturate(x));
    return float4(x, c.a);
}
