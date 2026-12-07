// Shader Pack's pass over the whole game picture, spliced onto the end of Roblox's final screen
// passes (dxbc::splice, pack::post_family), which tone-map the frame, so it works on every lit pixel
// of any game, not only the sky: god rays marched across the rendered picture from the sun, a
// contrast-aware sharpening, and the grade (vibrance, a gentle S-curve, warm light and cool shade).
// `c` is the colour the pass was about to write, light that the target encodes. The rendered scene
// it sampled is Scene at t0, stored as sqrt(light / 4) in every one of these passes. BLUR is set
// for the passes that blend the picture toward a blurred copy by Params4.x (a BlurEffect): the
// sharpening and the rays come from the sharp scene, so they fade out as the blur comes in.
Texture2D Scene : register(t0);
SamplerState SceneSampler : register(s0);
cbuffer Params : register(b1) { float4 TextureSize; float4 ViewportScale; float4 Params1; float4 Params2; float4 Params3; float4 Params4; };
// Roblox's globals: the camera's view-projection (rows 0 to 3), the key light's colour and the
// way it shines. If the pass is not given them they read as nothing, and there are no rays.
cbuffer Globals : register(b0) { float4 G[17]; };

// The scene's light at `uv`. The target is larger than the picture (uv runs 0 to ViewportScale),
// and what lies past the picture is left over from other frames, so reads stay inside it.
float3 PACK_Scene(float2 uv, float2 texel)
{
    float3 s = Scene.SampleLevel(SceneSampler, clamp(uv, 0.5 * texel, ViewportScale.xy - (0.5 * texel)), 0.0).rgb;
    return s * s * 4.0;
}

float4 main(float4 c : COLOR0, float2 uv : TEXCOORD0) : SV_Target
{
    float3 x = sqrt(max(c.rgb, 0.0));
    float3 luma = float3(0.2126, 0.7152, 0.0722);
#if BLUR
    float sharp = 1.0 - saturate(Params4.x);   // how much of the picture is not blurred
#else
    float sharp = 1.0;
#endif

    // Sharpening: each pixel pushed away from the average of its four neighbours by a share of
    // how much it stands out, so edges and texture crispen without halos round bright lights.
    float2 texel = 1.0 / max(TextureSize.xy, 1.0);
    [branch]
    if ((TextureSize.x > 2.0) && (sharp > 0.0))
    {
        float centre = dot(PACK_Scene(uv, texel), luma);
        float around = 0.25 * dot(PACK_Scene(uv + float2(texel.x, 0.0), texel) + PACK_Scene(uv - float2(texel.x, 0.0), texel) + PACK_Scene(uv + float2(0.0, texel.y), texel) + PACK_Scene(uv - float2(0.0, texel.y), texel), luma);
        x *= 1.0 + (sharp * clamp(0.60 * (centre - around) / max(around, 0.05), -0.25, 0.25));
    }

    // God rays: from this pixel toward the sun on screen, the bright sky and sunlit parts of the
    // picture are gathered, fading with each step, so buildings and trees in front of the sun cut
    // the light into shafts. Only while the sun is up and on or near the screen, and only for the
    // pixels near enough to it to get any: the march is skipped for the rest.
    float3 sun = -G[16].xyz;
    float4 clip = float4(dot(G[0].xyz, sun), dot(G[1].xyz, sun), dot(G[2].xyz, sun), dot(G[3].xyz, sun));
    float strength = max(G[15].x, max(G[15].y, G[15].z));
    float2 at = ((clip.xy / max(clip.w, 1e-3)) * float2(0.5, -0.5) + 0.5) * ViewportScale.xy;
    float near_ = 1.0 - smoothstep(0.35, 0.9, length((at - uv) / max(ViewportScale.xy, 0.01)));
    float onscreen = 1.0 - smoothstep(0.0, 0.25, max(max(-at.x, at.x - ViewportScale.x), max(-at.y, at.y - ViewportScale.y)));
    float fade = near_ * onscreen * saturate(strength) * sharp;
    [branch]
    if ((dot(sun, sun) > 0.5) && (clip.w > 1e-3) && (strength > 0.05) && (fade > 0.0))
    {
        float2 stride = (at - uv) / 24.0;
        // Each pixel starts its march a different part of a step along, which turns the steps'
        // banding into a fine grain.
        float2 cell = uv * TextureSize.xy;
        float2 p = uv + (stride * frac(52.9829189 * frac(dot(cell, float2(0.06711056, 0.00583715)))));
        float gathered = 0.0;
        float weight = 1.0;
        [loop]
        for (int k = 0; k < 24; k++)
        {
            p += stride;
            gathered += smoothstep(0.45, 1.4, dot(PACK_Scene(p, texel), luma)) * weight;
            weight *= 0.93;
        }
        x += (G[15].xyz / strength) * (gathered / 24.0) * 0.45 * fade;
    }

    float l = dot(x, luma);
    // Vibrance: colour drawn out where it is weak, so grass, sky and skin come alive while
    // colours already strong are left alone.
    float chroma = max(x.r, max(x.g, x.b)) - min(x.r, min(x.g, x.b));
    x = l + ((x - l) * (1.0 + (0.30 * saturate(1.0 - (chroma * 2.0)))));
    // A gentle filmic S-curve round mid grey, black and white staying where they were.
    x = saturate(x);
    x = lerp(x, x * x * (3.0 - (2.0 * x)), 0.30);
    // Warm in the light, cool in the shade, as late sun gives.
    x *= lerp(float3(0.97, 0.99, 1.05), float3(1.04, 1.01, 0.96), smoothstep(0.15, 0.85, l));
    return float4(x * x, c.a);
}
