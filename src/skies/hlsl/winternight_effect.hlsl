// Winter Night (the functions file says what it shows): the sky with its moon and stars, then
// the woods from the far rows to the near, each standing in the snow, and the falling snow in
// front of it all.
#if ENV
    float clock = 0.5;   // reflections get a still picture
#else
    float clock = saturate(TIME);
#endif
    float phi = atan2(n.z, n.x);            // round the horizon, in radians
    float e = asin(clamp(n.y, -1.0, 1.0));  // elevation, in radians
    // How far one screen pixel turns the view, in radians: the width of a smooth edge.
    float pixel = max(length(fwidth(n)), 0.0002);
    float up = saturate(n.y);
    float3 moon = MoonDirection();
    float bearing = atan2(moon.z, moon.x);
    float angle = acos(clamp(dot(n, moon), -1.0, 1.0));
    // 1 looking along the moon's bearing, 0 looking away from it.
    float toward = 0.5 + (0.5 * cos(Turn(phi, bearing)));

    // A deep blue night, darkest overhead and paler low down where there is more air to look
    // through, with a cold, dim light round the moon.
    float radius = 0.036;
    float3 horizon = (SKY_COLOUR * 1.5) + float3(0.02, 0.035, 0.05);
    float3 sky = lerp(horizon, SKY_COLOUR, smoothstep(0.0, 0.30, up));
    sky = lerp(sky, SKY_COLOUR * 0.45, smoothstep(0.25, 1.0, up));
    sky += float3(0.10, 0.12, 0.16) * ((0.35 * exp(-max(angle - radius, 0.0) / 0.05)) + (0.30 * exp(-angle / 0.45)));

#if !ENV
    // A faint Milky Way across the sky, broken by darker lanes of dust, and the stars over it,
    // more of the faint ones crowding along it. Both thin out low down and near the moon.
    float3 pole = normalize(float3(-0.30, 0.50, 0.81));
    float lat = asin(clamp(dot(n, pole), -1.0, 1.0));
    float band = exp(-(lat * lat) / (0.20 * 0.20));
    float clear = smoothstep(0.03, 0.30, up) * saturate((angle - radius) / 0.25);
    [branch]
    if (band * clear > 0.01)
    {
        float clouds = (0.6 * Noise3(n * 4.0)) + (0.4 * Noise3((n * 11.0) + 3.0));
        float dust = smoothstep(0.45, 0.70, Noise3((n * 7.0) + 11.0)) * exp(-(lat * lat) / (0.07 * 0.07));
        float galaxy = band * saturate((clouds * 1.5) - 0.30) * (1.0 - (0.7 * dust));
        sky += galaxy * lerp(float3(0.05, 0.07, 0.12), float3(0.09, 0.10, 0.13), clouds) * STARS * clear;
    }
    [branch]
    if (up > 0.02)
    {
        float more = 0.5 + (0.5 * STARS);
        float3 stars = Stars(phi, e, pixel, clock, 0.012, (0.10 + (0.16 * band)) * more, 0.42, 1.0);
        stars += Stars(phi, e, pixel, clock, 0.028, 0.20 * more, 0.70, 2.0);
        stars += Stars(phi, e, pixel, clock, 0.075, 0.24 * more, 0.95, 3.0);
        sky += stars * STARS * smoothstep(0.02, 0.22, up) * saturate((angle - radius) / 0.10);
    }
#endif

    // The moon: pale and nearly full, its seas soft, a little darker toward its rim.
    [branch]
    if (angle < radius + 0.01)
    {
        float3 axis_x = normalize(float3(-moon.z, 0.0, moon.x));
        float3 axis_y = cross(moon, axis_x);
        float2 m = float2(dot(n, axis_x), dot(n, axis_y)) / radius;
        float seas = (0.26 * smoothstep(0.35, 0.80, Noise2((m * 1.6) + 3.0))) + (0.08 * Noise2((m * 3.7) + 9.0));
        float limb = sqrt(saturate(1.0 - dot(m, m)));
        float3 disc = float3(0.80, 0.83, 0.88) * (1.0 - seas) * (0.82 + (0.18 * limb));
        sky = lerp(sky, disc, Fill(angle - radius, pixel));
    }

    // The woods. Three rows of pines, each of two staggered lines (see ROW_COUNT): far ones small
    // and lost in the haze on low hills, near ones tall and dark with the snow bright on them.
    // Some are strung with fairy lights. Two cabins stand in clearings among them.
    float3 colour = sky;
    [branch]
    if (e < -0.14)
    {
        // Well below the trees and the reach of their light: only the snow.
        colour = Snowfield(e, n, toward);
    }
    else if (e < 0.22)
    {
        float bright = 0.55 + (0.45 * LIGHTS);
        float flicker = 0.90 + (0.10 * Noise2(float2(Ease(clock) * 9.0, 3.0)));
        float3 needles = float3(0.016, 0.036, 0.040);
        float3 snow = float3(0.42, 0.48, 0.60);
        float hills = 0.015 * Ring(phi, 9.0, 0.0);
        float cabin_far = Turn(bearing - 2.35, 0.0);
        float cabin_near = Turn(bearing + 0.62, 0.0);
        float far_foot = -0.005 + (0.015 * Ring(cabin_far, 9.0, 0.0)) - 0.0015;
        // The snow on the ground shows only below the highest of the far hills.
        float3 ground = float3(0.0, 0.0, 0.0);
        [branch]
        if (e < 0.02)
        {
            ground = Snowfield(e, n, toward);
        }

        // Laid far to near: each line over what is behind it, then the snow it stands in over its
        // foot. `seen` is how much of the pixel shows the snow on the ground, and `warm` the light of
        // the lit trees and cabin windows on it, added once at the end.
        float seen = 0.0;
        float warm = 0.0;
        [loop]
        for (int row = 0; row < 6; row++)
        {
    #if ENV
            // Reflections get only the front line of each pair.
            bool drawn = (row & 1) == 1;
    #else
            bool drawn = true;
    #endif
            float foot = ROW_FOOT[row];
            float high = ROW_HIGH[row];
            float lit = ROW_LIT[row] * LIGHTS;
            float behind = 1.0 - (row & 1);
            float rise = 0.015 * ROW_HILLS[row];
            [branch]
            if (drawn && (e > foot - (0.30 * high * step(0.001, lit)) - 0.003) && (e < foot + rise + (high * 1.02) + 0.002))
            {
                float2 gap = (row >= 4) ? float2(cabin_near, 0.14) : ((row >= 2) ? float2(cabin_far, 0.065) : float2(0.0, -1.0));
                float haze = ROW_HAZE[row];
                float pool = 0.0;
                float4 tree = PineRow(phi, e, pixel, clock, ROW_COUNT[row], ROW_SHIFT[row], foot, rise, ROW_LOW[row], high,
                                      ROW_CHANCE[row], lit, bright, row + 1.0, gap,
                                      lerp(needles, horizon, haze) * (1.0 + (0.10 * behind)),
                                      lerp(snow, horizon, haze) * (1.0 - (0.06 * behind)), pool);
                colour = (colour * (1.0 - tree.a)) + tree.rgb;
                seen *= 1.0 - tree.a;
                warm += pool * ROW_POOL[row];
            }
            // The two cabins: one far off among the hills, one nearer in a clearing, each just
            // behind a line of trees so the snow in front of that line banks against its walls.
            [branch]
            if ((row == 1) || (row == 4))
            {
                float near = step(2.0, row);
                float size = lerp(0.042, 0.100, near);
                float base = lerp(far_foot, -0.0375, near);
                float to = Turn(phi, lerp(cabin_far, cabin_near, near));
                [branch]
                if ((abs(to) < size * 0.8) && (e > base - 0.002) && (e < base + size))
                {
                    float4 house = Cabin(float2(to * cos(e), e - base), size, pixel, flicker, lerp(snow, horizon, lerp(0.62, 0.15, near)));
                    colour = (colour * (1.0 - house.a)) + house.rgb;
                    seen *= 1.0 - house.a;
                }
                warm += flicker * lerp(0.35, 0.60, near) * exp(-sqr(to / (size * 0.6))) * exp(-abs(e - base) / (size * 0.15));
            }
            [branch]
            if (e < 0.02)
            {
                float bank = foot + (ROW_HILLS[row] * hills) + ROW_LIFT[row] + (ROW_BUMP[row] * Ring(phi, ROW_COUNT[row] * 2.0, row + 5.0));
                float under = Fill(e - bank, pixel);
                colour = lerp(colour, ground, under);
                seen = lerp(seen, 1.0, under);
            }
        }
        colour += LIGHT_COLOUR * 0.16 * warm * seen;
    }

#if !ENV
    // Light snow falling in front of everything, two sheets: near flakes large, soft and few,
    // farther ones smaller. They are kept well bigger than the stars so they never read as
    // stars. It thins out looking steeply up or down.
    float chance = 0.28 * SNOW;
    float flakes = Flakes(phi, e, pixel, clock, 0.0, 0.160, 0.070 * SPEED, 0.8 * SPEED, 0.0058, chance) * 0.75;
    flakes += Flakes(phi, e, pixel, clock, 1.0, 0.090, 0.045 * SPEED, 1.0 * SPEED, 0.0034, chance) * 0.55;
    flakes *= 1.0 - smoothstep(1.0, 1.35, abs(e));
    colour = lerp(colour, float3(0.70, 0.75, 0.86), saturate(flakes));
#endif
    return saturate(colour) * LEVEL;
