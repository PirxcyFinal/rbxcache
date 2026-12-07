#if ENV
    float clock = 0.5;   // reflections get a still picture
#else
    float clock = saturate(TIME);
#endif
    float e = asin(clamp(n.y, -1.0, 1.0));  // elevation, in radians
    // How far one screen pixel turns the view, in radians: the width of a smooth edge.
    float pixel = max(length(fwidth(n)), 0.0002);

    // Above the horizon the scene itself. Below it the harbour gives the scene back: its surface
    // is tilted a little, ripple by ripple, with noise that rocks to and fro with the clock, and
    // each tilt sends back a slightly different part of the scene, so the reflection is broken
    // gently and lights are drawn out downward. The ripples flatten toward the far shore, where
    // they would be too small to see.
    float below = step(e, 0.0);
    float3 seen = n;
    if (below > 0.5)
    {
        float3 sea = float3(n.xz / max(-n.y, 0.004), 0.0) * 0.4;
        float rock = 0.5 * sin(Ease(clock) * TAU);
        float flatten = saturate(-e * 6.0);
        float2 tilt = float2(Noise3(sea + float3(rock, 0.0, 3.1)), Noise3(sea + float3(0.0, rock, 7.7))) - 0.5;
        tilt += 0.5 * saturate((-e * 5.0) - 0.1) * (float2(Noise3((sea * 2.7) + float3(0.0, 0.0, rock + 1.3)), Noise3((sea * 2.7) + float3(5.2, 0.0, 4.0 - rock))) - 0.5);
        float3 normal = normalize(float3(tilt.x * 0.10 * flatten, 1.0, tilt.y * 0.10 * flatten));
        seen = reflect(n, normal);
        seen.y = abs(seen.y);
    }
    float seen_phi = atan2(seen.z, seen.x);
    float seen_e = asin(clamp(seen.y, 0.0, 1.0));
    float3 colour = Scene(seen, seen_phi, seen_e, pixel * (1.0 + (0.5 * below)), clock, below);
    if (below > 0.5)
    {
        // Darker looking down into it, brightest near the far shore where it is seen at a glance.
        float shine = 0.22 + (0.48 * exp(e / 0.08));
        colour = lerp(float3(0.008, 0.010, 0.022), colour, shine);
    }
    return saturate(colour * LEVEL);
