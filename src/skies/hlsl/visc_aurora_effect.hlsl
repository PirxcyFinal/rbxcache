#if ENV
    float clock = 0.5;   // reflections get a still picture
#else
    float clock = saturate(TIME);
#endif
    // Slow sway, and the only thing that moves the curtains. A cosine of the clock is level
    // where the clock touches zero and turns around, so the curtains ease through every turn,
    // and at this size the finest rays slide well under once a second.
    float3 swing = cos(float3(1.0, 2.0, 3.0) * 3.14159265 * clock) * SPEED;
    float sway = Ease(clock) * TAU;

    float waterLevel = -0.14;                               // lowers the water below the horizon
    bool isWater = (n.y < waterLevel);
    float waterDepth = max(waterLevel - n.y, 0.0);

    // Direction used to sample the sky/aurora (straight `n` in the sky, reflected `r` on the water).
    float3 dir = n;
    float fresnel = 1.0;

    if (isWater)
    {
        // Ocean-style tilted wave normal: two moving scales of Noise2 tilt the surface,
        // flattening gently toward the horizon to prevent distant shimmer.
        float2 sea = n.xz / max(waterDepth, 0.004);
        float2 wave_at = sea * 0.35;
        float2 tilt = float2(Noise2(wave_at + float2(sway * 0.3, 0.0)), Noise2(wave_at + 17.0 - float2(0.0, sway * 0.3))) - 0.5;
        tilt += (float2(Noise2((wave_at * 4.0) + 3.0 + sway), Noise2((wave_at * 4.0) + 11.0 - sway)) - 0.5) * 0.5;

        float flatten = saturate(waterDepth * 6.0);
        float3 normal = normalize(float3(tilt.x * 0.25 * flatten, 1.0, tilt.y * 0.25 * flatten));

        // Shift view ray relative to the lowered water plane and bounce it back up into the sky.
        float3 viewRay = normalize(float3(n.x, -waterDepth, n.z));
        dir = reflect(viewRay, normal);
        dir.y = abs(dir.y);

        // Realistic Fresnel: subtle reflection looking down, stronger toward the horizon.
        fresnel = 0.04 + (0.96 * pow(1.0 - saturate(waterDepth), 5.0));
    }

    float u = atan2(dir.z, dir.x) / TAU;                    // once round the horizon
    // 0 on the horizon, 1 at the top of the display, and below 0 under the horizon, so the
    // curtains' soft feet end there instead of hanging down to the water.
    float e = asin(clamp(dir.y, -1.0, 1.0)) / radians(TOP);
    float3 light = float3(0.0, 0.0, 0.0);
    for (int k = 0; k < 3; k++)
    {
        float4 shape = SHAPE[k];
        float4 a = PHASE_A[k];
        float4 b = PHASE_B[k];
        float way = (k == 1) ? -1.0 : 1.0;

        // Distinct whole-number wave frequencies per curtain so each wave weaves differently
        // across the sky without creating a seam around the horizon.
        float3 freq = (k == 0) ? float3(1.0, 3.0, 6.0) : ((k == 1) ? float3(2.0, 5.0, 9.0) : float3(1.0, 4.0, 8.0));
        float amp = shape.y * ((k == 1) ? 1.45 : 1.30);

        float foot = shape.x + (amp * (sin((TAU * freq.x * u) + a.x + (way * 0.35 * swing.x))
            + (0.55 * sin((TAU * freq.y * u) + a.y - (way * 0.75 * swing.y)))
            + (0.28 * sin((TAU * freq.z * u) + a.z + (way * 1.05 * swing.z)))));
        float above = e - foot;

        // Soft, blurred bottom edge on the aurora (and slightly softer in the water reflection).
        float reach = isWater ? (shape.z * 1.25) : shape.z;
        float softEdge = isWater ? smoothstep(-0.065, 0.065, above) : smoothstep(-0.045, 0.045, above);
        float body = exp(-max(above, 0.0) / reach) * softEdge;

        // Rays: upright stripes, coarse to fine, that shift along the curtain.
        float rays = (0.30 * sin((TAU * 9.0 * u) + a.w + (way * 0.45 * swing.y)))
            + (0.22 * sin((TAU * 14.0 * u) + b.x - (way * 0.65 * swing.x)))
            + (0.20 * sin((TAU * 22.0 * u) + b.y + (way * 0.85 * swing.z)));
        if (!isWater)
        {
            // Keep the finest crisp rays in the sky; omit them in the water for a natural reflection blur.
            rays += (0.14 * sin((TAU * 37.0 * u) + b.z - (way * 1.00 * swing.y)))
                + (0.14 * sin((TAU * 61.0 * u) + b.w + (way * 1.30 * swing.x)));
        }

        float rayMix = isWater ? (0.76 + (0.24 * rays)) : (0.55 + (0.45 * rays));
        float bright = 0.45 + (0.55 * (0.5 + (0.5 * sin((TAU * 2.0 * u) + (b.x * 1.7) + (way * 0.45 * swing.x)))));
        float rise = saturate(above / (reach * 2.2));
        light += body * rayMix * bright * shape.w * lerp(COLOR_LOW[k], COLOR_HIGH[k], rise);
    }
    light *= saturate((1.0 - e) / 0.12);
    if (!isWater)
    {
        light *= smoothstep(waterLevel, 0.02, n.y);
    }
    // Nothing brightens or dims the whole aurora at once. A ripple that did, timed off the
    // clock, ran at tens of cycles a second and showed as a flicker.
    light = 1.0 - exp(-light * 1.4);

#if !ENV
    // Visc's logo over the curtains, near white with a faint glow of their purple round it. It
    // follows `dir`, so the sea mirrors it with them. Not in what shiny things in the game reflect,
    // which would carry the writing round the world.
    float cell = LOGO_WIDTH / LOGO_COLUMNS;
    // A pixel, in cells; softer in the water, as the curtains are there.
    float spread = max(length(fwidth(dir)) / cell, 0.05) + (isWater ? 1.5 : 0.0);
    float facing = dot(dir, LOGO_AT);
    float ink = 0.0;
    [branch]
    if (facing > 0.95)
    {
        float3 flat = (dir / facing) - LOGO_AT;
        float2 p = float2(dot(flat, LOGO_RIGHT), -dot(flat, LOGO_UP)) / cell;
        float d = Logo(p);
        ink = saturate(0.5 - (d / spread));
        float glow = 0.18 * exp(-max(d, 0.0) / 1.5) * (1.0 - ink);
        float3 colour = lerp(float3(1.00, 0.70, 0.95), float3(0.85, 0.80, 1.00), saturate(0.5 - (p.y / LOGO_ROWS)));
        light = lerp(light, colour, ink * 0.9) + (float3(0.70, 0.25, 1.00) * glow);
    }
#endif

    // Dark purple night sky gradient (sampled along `dir` so water reflects the sky gradient too).
    float3 night = lerp(float3(0.025, 0.008, 0.050), float3(0.065, 0.020, 0.110), pow(1.0 - saturate(dir.y), 3.0));
    float3 horizonCol = float3(0.060, 0.018, 0.105);

    if (isWater)
    {
        // Blend deep dark water with the reflected sky using Fresnel, keeping the aurora reflection subtle.
        float reflStrength = saturate(fresnel * 0.75);
        night = lerp(float3(0.010, 0.004, 0.025), night, reflStrength);
        light *= reflStrength * 0.55 * smoothstep(0.0, 0.03, waterDepth);

        // Smooth haze along the horizon where the sea meets the sky.
        float haze = exp(-waterDepth / 0.022);
        night = lerp(night, horizonCol, haze);
        light *= (1.0 - haze);
    }
    else
    {
        // Softly blend the sky into the same horizon haze just above the water.
        float haze = exp(-max(n.y - waterLevel, 0.0) / 0.022);
        night = lerp(night, horizonCol, haze * 0.5);
    }

    float3 sky = (rgb * DIM) + (night * (1.0 - DIM));

#if !ENV
    // Stars: the directions are cut into small boxes, and a few boxes hold a star.
    float3 grid = n * 160.0;
    float3 box = floor(grid);
    float3 centre = box + 0.5 + ((float3(Hash3(box), Hash3(box + 7.1), Hash3(box + 13.7)) - 0.5) * 0.6);
    float size = Hash3(box + 3.3);
    float star = step(0.95, Hash3(box + 21.3)) * (1.0 - smoothstep(0.0, 0.14 + (0.12 * size), length(grid - centre)));
    // A slow twinkle, each star at its own point in it. No log of the clock: that races as the
    // clock touches zero and made the stars flash.
    float twinkle = 0.80 + (0.20 * cos((size * TAU) + (1.6 * cos(TAU * clock))));
    float dimmed = (1.0 - (0.7 * max(light.x, max(light.y, light.z)))) * (1.0 - ink);   // none over the logo
    sky += star * (0.35 + (0.65 * size * size)) * twinkle * dimmed * saturate(n.y * 8.0) * STARS * float3(0.90, 0.95, 1.0);
#endif
    return sky + (light * GLOW);