// effect.hlsl: the body of the sky's Effect function. rbxcache wraps it like this:
//
//     float3 Effect(float3 rgb, SkyIn i, float3 n)
//     {
//         (this file)
//     }
//
// rgb    the sky Roblox would show at this pixel, a colour from 0 to 1
// n      the direction this pixel looks in, length 1: n.y is up, below 0 is under the horizon
// TIME   Roblox's clock. It runs from 0 to 1 and back again, so anything that moves has to
//        ease through the turns (smoothstep does that) or it jerks
// ENV    1 while the sky is drawn for reflections; keep that part cheap and still
// i.position.xy * G[50].xy   where the pixel is on the screen, from 0 to 1
//
// Return the colour to show, from 0 to 1. Functions this calls go in another .hlsl, added as a
// helper; helpers come before this file. It is all maths: a sky cannot load pictures or files.
//
// SKY_TOP, SKY_HORIZON and BANDS are this sky's settings, offered in its info.json: rbxcache
// defines each before this file, as the player set it before applying the sky.

#if ENV
    float clock = 0.5;   // reflections get a still sky
#else
    float clock = smoothstep(0.0, 1.0, saturate(TIME));
#endif
    float up = saturate(n.y);
    float around = atan2(n.z, n.x);   // round the horizon, -pi to pi

    // Dusk: warm at the horizon, deep blue overhead.
    float3 sky = lerp(SKY_HORIZON, SKY_TOP, sqrt(up));

    // Soft bands of colour that drift a little way round the sky and back.
    float bands = 0.5 + (0.5 * sin((around * 3.0) + (n.y * 4.0) + (clock * 6.2831853)));
    sky = lerp(sky, float3(0.55, 0.35, 0.70), bands * BANDS * (1.0 - up));

    // A dark ground below the horizon.
    sky = lerp(sky, float3(0.05, 0.05, 0.08), smoothstep(0.0, -0.05, n.y));
    return sky;
