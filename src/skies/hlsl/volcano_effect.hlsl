#if ENV
    float clock = 0.5;   // reflections get a still picture
#else
    float clock = saturate(TIME);
#endif
    float phi = atan2(n.z, n.x);            // round the horizon, in radians
    float e = asin(clamp(n.y, -1.0, 1.0));  // elevation, in radians
    // How far one screen pixel turns the view, in radians: the width of a smooth edge.
    float pixel = max(length(fwidth(n)), 0.0002);
    float sway = Ease(clock) * TAU;
    float bearing = VolcanoBearing();
    float dphi = phi - bearing;
    dphi -= TAU * round(dphi / TAU);
    // How far across from the volcano's upright line, in radians, so the plume narrows properly
    // toward the top of the sky instead of fanning out.
    float x = asin(clamp(cos(e) * sin(dphi), -1.0, 1.0));
    float front = step(0.0, cos(dphi));
    // How much the eruption lights this part of the sky: most round the crater, a soft wash
    // farther off, nothing on the far side.
    float3 crater = float3(cos(bearing) * cos(SUMMIT), sin(SUMMIT), sin(bearing) * cos(SUMMIT));
    float lit = exp(-acos(clamp(dot(n, crater), -1.0, 1.0)) / 0.55);
    float toward = exp(-abs(dphi) / 0.7);
    // The lava's strength, breathing a little with the clock.
    float burn = LAVA * (0.95 + (0.05 * sin((sway * 2.0) + 1.0)));

    // The night behind the ash: near black overhead, a dull red low down toward the volcano where
    // its light comes through beneath the cloud.
    float low = exp(-max(e, 0.0) / 0.08);
    float3 sky = lerp(float3(0.028, 0.019, 0.022), float3(0.010, 0.009, 0.015), smoothstep(0.0, 0.5, e));
    sky += (LAVA_COLOUR * burn * 0.17 * toward * low) + (float3(0.030, 0.016, 0.016) * low);
    // A faint wash of the eruption's light on the air round it.
    sky += LAVA_COLOUR * burn * 0.05 * lit;
#if !ENV
    // A few faint stars, where the cloud breaks far from the volcano.
    float3 grid = n * 140.0;
    float3 box = floor(grid);
    float3 spot = box + 0.5 + ((float3(Hash3(box), Hash3(box + 7.1), Hash3(box + 13.7)) - 0.5) * 0.5);
    float star = step(0.985, Hash3(box + 21.3)) * (1.0 - smoothstep(0.0, 0.15, length(grid - spot)));
    sky += star * 0.22 * smoothstep(0.15, 0.5, e) * (1.0 - lit) * float3(0.85, 0.85, 1.0);
#endif

    // The ash cloud spread over the sky, drifting a little to and fro: thick and lit red from
    // beneath near the volcano, darker and breaking into gaps away from it.
    [branch]
    if (e > 0.0)
    {
        float2 deck = ((n.xz / (n.y + 0.22)) * 1.8) + float2(0.08 * sin(sway * 0.5), 0.05 * cos(sway * 0.4));
        // Four layers of noise: all of them shape the cloud, the finer ones its lumps.
        float coarse = Noise2(deck);
        float middle = Noise2((deck * 2.03) + 19.19);
        float fine = Noise2((deck * 4.12) + 7.7) + (0.5 * Noise2((deck * 8.3) + 3.1)) - 0.25;
        float body = (0.5 * coarse) + (0.25 * middle) + (0.125 * fine) + 0.06;
        // Thickest where the plume tops out and spreads.
        float3 crown = float3(cos(bearing) * cos(0.90), sin(0.90), sin(bearing) * cos(0.90));
        float from_crown = acos(clamp(dot(n, crown), -1.0, 1.0));
        float spread = exp(-(from_crown * from_crown) / 0.36);
        // Over the volcano the cloud lifts, so the plume rises through the dark beneath it and
        // spreads into the cloud at its crown.
        float lift = 0.16 + (0.50 * exp(-abs(dphi) / 0.30));
        float thick = smoothstep(0.28, 0.58, body + (0.30 * lit) + (0.25 * spread) - 0.03) * smoothstep(0.03, lift, e);
        float under = (0.6 * middle) + (0.4 * fine);
        // Its underside is lit most over the plume's crown, where the crater's light reaches it.
        float light = saturate((0.35 * lit) + (0.55 * spread));
        float3 cloud = ASH_COLOUR * (0.48 + (0.70 * light)) * (0.50 + (0.9 * under));
        cloud += LAVA_COLOUR * burn * light * light * (0.06 + (0.75 * under * under));
        sky = lerp(sky, cloud, thick);
    }

    // The plume towering out of the crater into the cloud, lightning flickering inside it.
    [branch]
    if ((front > 0.0) && (abs(x) < 0.9) && (e > SUMMIT - 0.02))
    {
#if ENV
        float4 plume = Plume(x, e - SUMMIT, clock, burn, 1);
#else
        float4 plume = Plume(x, e - SUMMIT, clock, burn, 2);
#endif
        sky = lerp(sky, plume.rgb, plume.a * saturate(cos(dphi) * 4.0));
#if !ENV
        float3 bolts = float3(0.0, 0.0, 0.0);
        for (int k = 0; k < 2; k++)
        {
            bolts += Lightning(x, e - SUMMIT, pixel, clock, k, plume.a);
        }
        sky += bolts;
#endif
    }

    // The volcano: its fountains and the glow over its crater, then the cone itself.
    [branch]
    if ((front > 0.0) && (abs(x) < FLANK + 0.05) && (e < SUMMIT + 0.06) && (e > -2.0 * pixel))
    {
        float3 hot = lerp(LAVA_COLOUR, float3(1.0, 0.80, 0.45), 0.6);
        float r = length(float2(x, e - SUMMIT) / float2(1.0, 0.7));
        sky += LAVA_COLOUR * burn * ((0.30 * exp(-r / 0.010)) + (0.10 * exp(-r / 0.030)));
        [branch]
        if ((abs(x) < 0.08) && (e > SUMMIT - 0.01) && (e < SUMMIT + 0.075))
        {
            sky = lerp(sky, lerp(hot, float3(1.0, 0.86, 0.55), 0.4) * saturate(burn), saturate(Fountains(x, e, pixel, sway) * saturate(burn * 1.5)));
        }

        float top = ConeTop(x);
        float cone = Fill(e - top, pixel);
        [branch]
        if (cone > 0.0)
        {
            // Dark rock scored with gullies running down from the summit, their crests catching
            // the red light of the cloud overhead, hazed toward the dull red horizon at its foot,
            // and its summit lit by the crater.
            float down = max(SUMMIT - e, 0.0);
            float spoke = x / (down + 0.02);
            float gully = Noise2(float2(spoke * 7.0, down * 10.0)) * 0.65 + (Noise2(float2(spoke * 23.0, down * 30.0)) * 0.35);
            float3 rock = float3(0.030, 0.020, 0.020) * (0.6 + (0.8 * gully));
            rock += LAVA_COLOUR * burn * 0.05 * smoothstep(0.45, 0.85, gully) * exp(-down / 0.12);
            rock = lerp(rock, sky * 0.6, 0.35 * exp(-max(e, 0.0) / 0.05));
            rock += LAVA_COLOUR * burn * 0.22 * exp(-max(top - e, 0.0) / 0.020) * exp(-abs(x) / 0.06);
            // The crater's far inner wall, glowing over the near rim.
            float rim = saturate(1.0 - ((x * x) / (CRATER * CRATER)));
            float mouth = smoothstep(-pixel, pixel, e - (SUMMIT - (0.007 * rim))) * step(0.0, rim - 0.001);
            rock = lerp(rock, lerp(LAVA_COLOUR * 0.7, hot, saturate((SUMMIT - e) / 0.008 + 0.6)) * burn, mouth * saturate(rim * 3.0));
            // The lava rivers and a tight glow beside them, on the upper slopes only.
            [branch]
            if ((down < 0.16) && (abs(x) < 0.30))
            {
                float3 lava = Rivers(x, down, pixel, sway);
                rock += LAVA_COLOUR * burn * 0.18 * lava.z;
                rock = lerp(rock, lerp(LAVA_COLOUR * 0.85, hot, lava.y) * burn, saturate(lava.x * saturate(burn * 1.5)));
            }
            sky = lerp(sky, rock, cone);
        }
    }

    // The ground below the horizon: dark rock crazed with faintly glowing cracks.
    [branch]
    if (e < pixel * 2.0)
    {
        float depth = max(-n.y, 0.0001);
        float2 g = n.xz / depth;
        // How far one pixel reaches across the ground here, so far cracks blur rather than shimmer.
        float foot = pixel / (depth * depth);
        // The crust is broken into plates, bent out of true by noise so the cracks between them
        // wander instead of running straight. The cracks glow, some hot, some gone dark, each
        // slowly brightening and dimming.
        float2 plates = g * 1.4;
        plates += float2(Noise2(plates * 1.7), Noise2((plates * 1.7) + 9.1)) * 0.6;
        float patch = Noise2((g * 0.5) + 5.0);
        float width = 0.006 + (0.012 * patch);
        float crack = 1.0 - smoothstep(width, width + 0.015 + (foot * 1.4 * 2.5), CrackDistance(plates));
        crack /= 1.0 + (foot * 1.4 * 12.0);
        crack *= smoothstep(0.03, 0.20, depth) * smoothstep(0.40, 0.80, patch);
        float pulse = 0.75 + (0.25 * sin(sway + (patch * 12.0)));
        float3 ground = float3(0.016, 0.011, 0.011) + (LAVA_COLOUR * burn * 0.05 * toward * exp(-depth / 0.05));
        ground += LAVA_COLOUR * burn * 0.22 * crack * pulse;
        sky = lerp(sky, ground, Fill(e, pixel));
    }

    // Rocky ridges round the horizon, low in front of the volcano so all of its cone shows: a far
    // one hazed red toward the eruption, a near one black, its crest catching a little lava light.
    [branch]
    if ((e < 0.085) && (e > -0.006))
    {
        float around = (phi + PI) / TAU;
        float dip = 1.0 - (0.80 * exp(-(dphi * dphi) / 0.20));
        float far_ridge = (0.010 + (0.070 * pow(saturate(Crags(around, 15.0, 3.3)), 1.6))) * dip;
        float near_ridge = (-0.004 + (0.050 * pow(saturate(Crags(around, 26.0, 8.8)), 1.6))) * dip;
        float3 far_colour = float3(0.026, 0.016, 0.017) + (LAVA_COLOUR * burn * 0.05 * toward);
        // The ridges stand on the horizon; the ground nearer than them shows below it.
        float stand = Fill(-(e + 0.004), pixel);
        sky = lerp(sky, far_colour, Fill(e - far_ridge, pixel) * stand);
        float3 near_colour = float3(0.009, 0.006, 0.007) + (LAVA_COLOUR * burn * 0.10 * toward * exp(-max(near_ridge - e, 0.0) / 0.0025));
        sky = lerp(sky, near_colour, Fill(e - near_ridge, pixel) * stand);
    }

#if !ENV
    // Embers rising, many in a column over the crater, a scatter across the rest of the view.
    float3 embers = Embers(phi, e, pixel, clock, bearing, 0.0, 0.045, 0.030, 0.0010, 0.012);
    embers += Embers(phi, e, pixel, clock, bearing, 1.0, 0.025, 0.018, 0.0006, 0.010);
    // Only EMBERS sets how many there are, so its slider still works with the lava turned down.
    sky += embers * smoothstep(-0.05, 0.02, e);
    // Flakes of ash falling, dark, caught red on the side toward the volcano.
    float ash = max(Ash(phi, e, pixel, clock, 0.0, 0.060, 0.035, 0.0022), Ash(phi, e, pixel, clock, 1.0, 0.035, 0.022, 0.0014));
    float3 flake = float3(0.045, 0.040, 0.040) + (LAVA_COLOUR * burn * 0.16 * lit);
    sky = lerp(sky, flake, ash * 0.85 * smoothstep(-0.08, 0.0, e));
#endif
    return sky * LEVEL;
