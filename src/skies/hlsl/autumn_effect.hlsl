#if ENV
    float clock = 0.5;   // reflections get a still picture
#else
    float clock = saturate(TIME);
#endif
    float phi = atan2(n.z, n.x);            // round the horizon, in radians
    float u = phi / TAU;                    // once round the horizon
    float e = asin(clamp(n.y, -1.0, 1.0));  // elevation, in radians
    // How far one screen pixel turns the view, in radians: the width of a smooth edge.
    float pixel = max(length(fwidth(n)), 0.0002);
    // The breeze, back and forth as the clock is, easing to a stop where the clock turns.
    float sway = sin(TAU * Ease(clock));
    float3 sun = SunDirection();
    float sun_phi = atan2(sun.z, sun.x);
    float toward = 0.5 + (0.5 * dot(normalize(n.xz + 1e-5), normalize(sun.xz)));
    float angle = acos(clamp(dot(n, sun), -1.0, 1.0));
    float3 haze = Horizon(toward);

    // The open sky and the low sun, its disc only a little brighter than the sky round it.
    float3 sky = SkyColour(n, toward, angle);
    sky = lerp(sky, float3(1.0, 0.90, 0.68), Cover(angle - 0.024, pixel));

    // High above, faint streaks of cirrus catching the last of the light, all lying one way
    // across the sky, so looking up is not an empty blue.
    [branch]
    if (n.y > 0.12)
    {
        float2 high = Spin(n.xz / (n.y + 0.6), 0.7);
        float2 thread = (high * float2(1.5, 5.0)) + float2(0.03 * sway, 0.0);
        float wisp = (Noise2(thread) * 0.65) + (Noise2((thread * 2.3) + 5.1) * 0.35);
        // Broken into patches, so they never run on as long straight bands that read as beams.
        float patch = smoothstep(0.45, 0.75, Noise2((high * 2.2) + 9.3));
        float streak = smoothstep(0.55, 0.85, wisp) * patch * smoothstep(0.12, 0.40, n.y) * 0.24;
        sky = lerp(sky, lerp(float3(0.90, 0.76, 0.72), float3(0.96, 0.82, 0.62), toward), streak);
    }

    // A few soft clouds, lit gold from beneath by the low sun and lilac-grey on top. They drift a
    // little to and fro with the breeze.
    [branch]
    if (n.y > 0.03)
    {
        float2 deck = ((n.xz / (n.y + 0.30)) * 2.2) + (float2(0.04, 0.015) * sway);
        float thick = Cloud(deck);
        float puff = smoothstep(0.47, 0.68, thick) * smoothstep(0.03, 0.14, n.y);
        [branch]
        if (puff > 0.0)
        {
#if ENV
            float under = 0.5;
#else
            // Is there cloud a little lower down, toward the horizon? Where there is not, this is
            // the cloud's underside, and the sun lights it.
            float under = saturate(((thick - Cloud(deck * 1.08)) * 5.0) + 0.35);
#endif
            float3 shaded = lerp(float3(0.50, 0.47, 0.60), float3(0.62, 0.50, 0.52), toward);
            float3 lit = lerp(float3(0.90, 0.63, 0.42), float3(0.94, 0.71, 0.41), toward * toward);
            float3 cloud = lerp(shaded, lit, under);
            // The thick middle of a cloud a touch darker than its thin edges.
            cloud *= 1.0 - (0.15 * smoothstep(0.66, 0.85, thick));
            sky = lerp(sky, cloud, puff * 0.9);
        }
    }

    // A far, low wood along the whole horizon, hazy, darker toward the sun where it is seen
    // against the light. The noise runs on the direction round the horizon, so it has no seam.
#if ENV
    // Reflections get the trees as part of this band rather than one by one.
    float woods = 0.035 * TREES;
#else
    float woods = 0.0;
#endif
    [branch]
    if (e > -0.01 && e < 0.04 + woods)
    {
        float2 round_ = float2(cos(phi), sin(phi));
        float hills = woods + 0.010 + (0.018 * Noise2((round_ * 2.5) + 3.0)) + (0.006 * Noise2(round_ * 30.0)) + (0.003 * Noise2(round_ * 90.0));
        float3 far = lerp(LEAF_COLOUR * float3(0.75, 0.55, 0.50), float3(0.62, 0.42, 0.16), Noise2(round_ * 14.0));
        far = lerp(far, haze, 0.55);
        far = lerp(far, haze * 0.62, toward * toward * toward * 0.7);
        sky = lerp(sky, far, Cover(e - hills, pixel));
    }

#if !ENV
    // A far row of trees, small and hazy, standing at the far edge of the field. It is drawn
    // before the field, so the field hides their trunks and only the crowns show above it.
    [branch]
    if (e > -0.004 && e < 0.08 * TREES)
    {
        float4 trees = Grove(u, e, 96.0, -0.012, 0.032 * TREES, 1.0, 0.95, sun_phi, 0.0, 0.0, pixel);
        sky = lerp(sky, lerp(trees.rgb, haze, 0.50), trees.a);
    }
#endif

    // The field, in golden light. One ground unit is the viewer's eye height. The ground
    // coordinates and their size on screen are worked out outside any branch, so the smooth
    // edges have what they need.
    float2 g = n.xz / max(-n.y, 0.004);
    float pxg = max(length(fwidth(g)), 0.0001);
    [branch]
    if (e < 0.004)
    {
        // Stubble in rows, mown in broad stripes, both running one way across the field: seen in
        // perspective they run off toward the horizon and give the field its depth.
        float3 field = float3(0.62, 0.49, 0.23);
        field *= 1.0 + ((Noise2(g * 0.12) - 0.5) * 0.25 * Keep(0.12, pxg));
        float mown = smoothstep(-0.35, 0.35, sin((g.x * 0.8) + (1.2 * sin(g.y * 0.11))));
        field *= 1.0 + ((mown - 0.5) * 0.10 * Keep(0.13, pxg));
        field *= 1.0 + (0.05 * sin((g.x * 9.0) + (0.4 * sin(g.y * 0.7))) * Keep(1.5, pxg));
        // Patchy ground and a fine grain of stubble, at two scales turned off the noise's grid.
        field *= 1.0 + ((Noise2((g * 4.0) + 3.0) - 0.5) * 0.20 * Keep(4.0, pxg));
        field *= 1.0 + ((Noise2(Spin(g, 0.5) * 24.0) - 0.5) * 0.22 * Keep(24.0, pxg)) + ((Noise2(Spin(g, 1.3) * 65.0) - 0.5) * 0.22 * Keep(65.0, pxg));
        // Drifts of leaf colour here and there.
        float drift = smoothstep(0.60, 0.85, Noise2((g * 0.5) + 11.0));
        field = lerp(field, LEAF_COLOUR * float3(0.80, 0.70, 0.70), 0.22 * lerp(0.3, drift, Keep(0.5, pxg)));
#if !ENV
        // Single fallen leaves nearby, only where they are big enough on screen to draw.
        [branch]
        if (pxg < 0.06)
        {
            float4 lying = Fallen(g, 0.5, pxg);
            field = lerp(field, lying.rgb, lying.a * 0.9);
        }
#endif
        // The low sun warms the field, most toward it, where it catches the light far off.
        field *= SUNLIGHT * (0.80 + (0.25 * toward));
        float glint = toward * toward * toward;
        field += float3(0.30, 0.18, 0.06) * glint * glint * exp(e / 0.06);
        // Lost in the haze toward the horizon.
        field = lerp(field, haze, exp(e / 0.025) * 0.85);
        sky = lerp(sky, field, Cover(e, pixel));
    }

#if !ENV
    // The near row of trees, standing in the field with their long shadows, and a clearing
    // toward the sun. Above the tallest of them, or below their shadows, they are not worked out.
    [branch]
    if (e > -0.03 - (0.10 * TREES) && e < 0.30 * TREES)
    {
        float4 trees = Grove(u + 0.011, e, 17.0, -0.03, 0.10 * TREES, 2.0, 0.85, sun_phi + (0.011 * TAU), 0.05 + (0.11 * TREES), 1.0, pixel);
        sky = lerp(sky, lerp(trees.rgb, haze, 0.10), trees.a);
    }

    // Maple leaves tumbling down in front, from far to near, nearer ones bigger and falling
    // farther each swing of the clock. They glow a little when seen against the sun.
    float3 leaf_light = SUNLIGHT * (0.92 + (0.25 * exp(-angle / 0.5)));
    float low = smoothstep(-0.75, -0.40, e);
    // Three layers, far to near.
    [unroll]
    for (int layer = 0; layer < 3; layer++)
    {
        float t = layer * 0.5;
        float4 leaf = LeafSky(phi, e, pixel, clock, 2.0 - layer, lerp(0.18, 0.38, t), lerp(0.040, 0.085, t) * SPEED,
                              lerp(0.50, 0.40, t) * SPEED, lerp(0.25, 0.35, t) * SPEED, lerp(0.010, 0.028, t));
        // The farthest a little hazy and see-through.
        float far_off = 1.0 - saturate(t * 2.0);
        sky = lerp(sky, lerp(leaf.rgb * leaf_light, haze, 0.25 * far_off), leaf.a * (1.0 - (0.15 * far_off)) * low);
    }
#endif
    return saturate(sky * LEVEL);
