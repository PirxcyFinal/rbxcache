#if ENV
    float clock = 0.5;   // reflections get a still picture
    int octaves = 3;
#else
    float clock = saturate(TIME);
    int octaves = 5;
#endif
    float phi = atan2(n.z, n.x);            // round the horizon, in radians
    float e = asin(clamp(n.y, -1.0, 1.0));  // elevation, in radians
    // How far one screen pixel turns the view, in radians: the width of a smooth edge.
    float pixel = max(length(fwidth(n)), 0.0002);
    float3 sun = SunDirection();
    float3 anti = -sun;
    float sun_angle = acos(clamp(dot(n, sun), -1.0, 1.0));
    // The clouds and their shadows drift a little one way while the clock rises and back as it falls.
    float2 wind = float2(0.8, 0.6) * (Ease(clock) - 0.5);

    // Bearing from the side away from the sun. The rain is there, the clearing on the sun's side.
    float dphi = Wrap(phi - atan2(anti.z, anti.x));
    float rain_side = 1.0 - smoothstep(0.75, 1.65, abs(dphi));
    float sun_side = smoothstep(PI - 1.6, PI - 0.3, abs(dphi));

    // The rain curtain: a dark wall hanging from the cloud on the rainy side, its top ragged and
    // highest straight away from the sun, so the whole bow stands in front of it. Its streaks
    // lean a little and sway with the clock; noise on the bearing from the rainy side only has a
    // seam behind the sun, where there is no curtain.
    float top = 0.30 + (0.10 * cos(dphi * 1.4)) + (0.14 * (Noise2(float2(dphi * 3.1, 3.7)) - 0.5)) + (0.07 * (CLOUDS - 1.0));
    float curtain = rain_side * (1.0 - smoothstep(top - 0.16, top + 0.04, e)) * saturate(0.3 + (0.7 * CLOUDS));
    float slant = dphi - (e * 0.25) + (wind.x * 0.02);
    float streak = 0.5;
#if !ENV
    [branch]
    if (curtain > 0.002)
    {
        streak = (0.25 * Noise2(float2(slant * 7.0, 1.3))) + (0.45 * Noise2(float2(slant * 40.0, e * 2.5))) + (0.30 * Noise2(float2(slant * 95.0, e * 5.0)));
    }
#endif
    float3 rain_colour = (CLOUD_COLOUR / 0.94) * float3(0.25, 0.28, 0.33) * lerp(0.80, 1.20, streak);
    rain_colour = lerp(rain_colour, Haze(1.0), exp(-abs(e) / 0.05) * 0.45);

    // The ground as a plane under the viewer, and how fast it changes across a pixel, taken here
    // outside any branch.
    float2 ground = n.xz / max(-n.y, 0.004);
    float2 plot = mul(float2x2(0.92, -0.39, 0.39, 0.92), ground) / 1.6;
    float plot_px = max(length(fwidth(plot)), 1e-4);

    float3 colour;
    [branch]
    if (e >= 0.0)
    {
        colour = SkyColour(n, sun, rain_side);
        // A modest sun disc.
        colour = lerp(colour, float3(1.0, 0.97, 0.88), Fill(sun_angle - 0.011, pixel));
        // Breaking cumulus and stratocumulus on a deck overhead: a little more of it on the rainy
        // side, clearing toward the sun, with faint rolls running through it. The edges that face
        // the sun are lit: where the cloud thins toward the sun the light gets in.
        float2 deck = ((n.xz / (n.y + 0.10)) * 1.1) + (wind * 0.12);
        float2 sun_deck = ((sun.xz / (sun.y + 0.10)) * 1.1) + (wind * 0.12);
        float roll = Noise2(float2(dot(deck, float2(0.6, 0.8)) * 0.7, dot(deck, float2(-0.8, 0.6)) * 2.4));
        float thr = 0.50 - (0.09 * (CLOUDS - 1.0)) - (0.10 * rain_side) + (0.06 * sun_side) + (0.10 * exp(-sun_angle / 0.35)) + (0.08 * (roll - 0.5));
        // Just above the curtain the cloud it falls from closes up, so no strip of blue shows between.
        thr -= 0.30 * rain_side * (1.0 - smoothstep(top - 0.05, top + 0.22, e));
        float base = Cloud(deck, octaves);
        float cover = smoothstep(thr, thr + 0.045, base) * saturate(CLOUDS * 2.0) * smoothstep(0.0, 0.035, e);
#if ENV
        float lit = 0.6;
#else
        float lit = saturate(0.55 + ((base - Cloud(deck + (normalize(sun_deck - deck + 1e-5) * 0.10), 4)) * 5.0));
#endif
        float core = smoothstep(thr + 0.04, thr + 0.32, base);
        float3 cloud = lerp(CLOUD_COLOUR * float3(0.58, 0.61, 0.68), CLOUD_COLOUR * 0.80, lit);
        cloud *= 1.0 - (0.25 * core);
        cloud = lerp(cloud, CLOUD_COLOUR * float3(0.34, 0.36, 0.41), rain_side * (0.3 + (0.7 * core)));
        cloud += float3(0.10, 0.09, 0.07) * exp(-sun_angle / 0.25) * (1.0 - core) * lit;
        colour = lerp(colour, cloud, cover);
        colour = lerp(colour, rain_colour, curtain * 0.9);
    }
    else
    {
        // Wet fields in a patchwork of greens, long and uneven, with dark hedges between, mottled,
        // shaded where the clouds pass over and darker under the rain. Detail fades out with
        // distance before it gets finer than a pixel, so nothing shimmers near the horizon.
        float detail = 1.0 - smoothstep(0.10, 0.45, plot_px);
        float2 bend = plot + (0.30 * (float2(Noise2(plot * 0.45), Noise2((plot * 0.45) + 7.3)) - 0.5));
        float2 lot = bend * float2(1.0, 0.55);
        float2 cell = floor(lot);
        float2 f = frac(lot);
        float pick = Hash2(cell);
        float3 field = lerp(float3(0.17, 0.33, 0.11), float3(0.31, 0.47, 0.15), pick);
        field = lerp(field, float3(0.40, 0.44, 0.19), step(0.88, pick));
        field *= 0.88 + (0.24 * Noise2(ground * 3.0));
        field = lerp(float3(0.23, 0.38, 0.14), field, detail);
        float2 edge = min(f, 1.0 - f) * float2(1.0, 1.8);
        float hedge = 1.0 - smoothstep(0.010, 0.010 + (plot_px * 1.5), min(edge.x, edge.y));
        field = lerp(field, float3(0.08, 0.15, 0.06), hedge * detail * 0.75);
#if !ENV
        float shade = lerp(0.68, 1.0, smoothstep(0.35, 0.62, Noise2((ground * 0.045) + (wind * 0.5))));
        field *= shade;
#endif
        field *= 1.0 - (0.30 * rain_side);
        // Wet ground gives back a little of the sky, more at a glance and in damp hollows, and a
        // soft sheen where it faces the sun.
        float3 mirror = SkyColour(float3(n.x, -n.y, n.z), sun, rain_side);
        float puddle = smoothstep(0.62, 0.85, Noise2(ground * 1.7)) * detail;
        float wet = 0.06 + (0.20 * pow(1.0 - saturate(-n.y), 8.0)) + (puddle * 0.25);
        field = lerp(field, mirror * 0.75, wet);
        float glare = pow(saturate(dot(float3(n.x, -n.y, n.z), sun)), 40.0);
        field += float3(0.24, 0.22, 0.17) * glare * (0.3 + (0.7 * puddle));
        // Haze toward the horizon, green and soft, and the rain falling on the far fields.
        colour = lerp(field, lerp(Haze(rain_side), float3(0.22, 0.35, 0.21), 0.45), exp(e / 0.04) * 0.85);
        colour = lerp(colour, rain_colour, curtain * 0.5 * exp(e / 0.05));
    }

    // Rolling hills along the horizon, a far hazy ridge and a nearer green one, their feet lost in
    // the mist over the fields. 3D noise on the bearing so they close up without a seam; it is the
    // dearest part of the sky, so it is only worked out near the horizon, where the hills can be.
    [branch]
    if (e > -0.03 && e < 0.085)
    {
        float3 around = float3(cos(phi), sin(phi), 0.0);
        float far_ridge = 0.004 + (0.075 * smoothstep(0.22, 0.66, Cloud3((around * 2.2) + float3(0.0, 0.0, 5.5))));
        float near_ridge = -0.010 + (0.050 * smoothstep(0.28, 0.70, Cloud3((around * 3.6) + float3(0.0, 0.0, 9.1))));
        float3 far_hill = lerp(float3(0.20, 0.33, 0.20), Haze(rain_side), 0.55);
        far_hill = lerp(far_hill, rain_colour, curtain * 0.45);
        float3 near_hill = lerp(float3(0.16, 0.30, 0.11) * (1.0 + (0.20 * sun_side)), Haze(rain_side), 0.25);
        near_hill = lerp(near_hill, rain_colour, curtain * 0.30);
        colour = lerp(colour, far_hill, Fill(e - far_ridge, pixel) * smoothstep(-0.012, 0.0, e));
        colour = lerp(colour, near_hill, Fill(e - near_ridge, pixel) * smoothstep(-0.025, -0.004, e));
    }

    // The rainbow, round the point straight away from the sun. It is the sunlight the rain sends
    // back, so it is vivid on the dark curtain and weaker where the sky behind it is bright; the
    // sky is a little brighter inside the primary and darker in the band between the two bows.
    // It comes down in front of the hills and fades out over the near fields.
    float theta = degrees(acos(clamp(dot(n, anti), -1.0, 1.0)));
    float amount = lerp(0.45, 1.0, curtain) * lerp(1.0, 0.6, smoothstep(0.35, 0.75, Luma(colour))) * smoothstep(-0.06, -0.004, e);
    float inner = smoothstep(41.6, 38.5, theta) * (0.3 + (0.7 * smoothstep(12.0, 38.0, theta)));
    float band = smoothstep(42.2, 43.6, theta) * (1.0 - smoothstep(49.6, 51.2, theta));
    colour *= 1.0 - (0.13 * saturate(BOW) * band * amount);
    colour += (1.0 - colour) * 0.07 * BOW * inner * amount;
    [branch]
    if (theta > 36.0 && theta < 62.0)
    {
        // Eased off by its own peak, so a strong bow grows more vivid rather than white.
        float3 bows = Bows(theta) * amount;
        bows /= 1.0 + (0.6 * max(bows.r, max(bows.g, bows.b)));
        colour += (1.0 - saturate(colour)) * saturate(bows);
    }
    return saturate(colour * LEVEL);
