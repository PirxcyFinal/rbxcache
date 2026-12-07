#if ENV
    float clock = 0.5;   // reflections get a still picture
#else
    float clock = saturate(TIME);
#endif
    float pixel = max(length(fwidth(n)), 0.0002);
    // The game's key light: the sun by day, the moon at night, when it is also much dimmer. A
    // game that gives no light colour is taken to be in daylight.
    float3 lamp = (dot(G[16].xyz, G[16].xyz) > 1e-6) ? normalize(-G[16].xyz) : normalize(float3(0.4, 0.5, 0.3));
    float strength = max(G[15].x, max(G[15].y, G[15].z));
    float day = (strength < 1e-4) ? 1.0 : smoothstep(0.12, 0.45, strength);
    float3 d = float3(n.x, max(n.y, 0.0), n.z);
    d = normalize(d + float3(0.0, 1e-4, 0.0));

    // Day: the scattering sky, the sun's disc (darker and redder toward its rim) and its halo.
    float3 sky = PACK_Air(d, lamp);
    float3 sunlight = PACK_Sunlight(lamp.y);
    float angle = acos(clamp(dot(n, lamp), -1.0, 1.0));
    float limb = sqrt(saturate(1.0 - ((angle / PACK_DISC) * (angle / PACK_DISC))));
    sky += sunlight * 1.4 * (0.4 + (0.6 * limb)) * Fill(angle - PACK_DISC, pixel) * step(0.0, n.y);

    // Night: deep blue, stars that twinkle, and the moon where the key light is.
    float3 grid = n * 160.0;
    float3 cell = floor(grid);
    float3 spot = cell + 0.5 + ((float3(Hash3(cell), Hash3(cell + 7.1), Hash3(cell + 13.7)) - 0.5) * 0.6);
    float twinkle = 0.6 + (0.4 * sin((Ease(clock) * TAU * 3.0) + (Hash3(cell + 3.3) * TAU)));
    float star = step(0.982, Hash3(cell + 21.3)) * Fill(length(grid - spot) - 0.10, 0.16) * twinkle;
    float3 night = lerp(float3(0.006, 0.010, 0.030), float3(0.0015, 0.0025, 0.010), d.y);
    night += float3(0.80, 0.86, 1.00) * star * 0.6 * smoothstep(0.02, 0.25, n.y);
    night += float3(0.75, 0.80, 0.95) * 1.4 * Fill(angle - (PACK_DISC * 1.2), pixel) * step(0.0, n.y);
    night += float3(0.10, 0.12, 0.20) * 0.12 * exp(-angle / 0.08);
    // The night comes in as the sun goes down, under the last of its glow.
    float dark = 1.0 - (day * smoothstep(-0.10, 0.05, lamp.y));
    sky = (sky * day) + (night * dark);

    // The cloud deck: a layer over the sky, its billows thinning toward the horizon and drifting
    // a little to and fro with the clock. Each is lit by how much cloud lies toward the light (a
    // short march through it), so its base is dark and its edge against the sun is silver; the
    // sky's own light fills the shadows.
    float covered = 0.0;
    [branch]
    if (n.y > 0.0)
    {
        float2 deck = ((n.xz / (n.y + 0.10)) * 1.7) + float2((Ease(clock) - 0.5) * 0.12, 0.0);
        float density = PACK_Density(deck) * smoothstep(0.0, 0.12, n.y);
        [branch]
        if (density > 0.001)
        {
            float2 toward = lamp.xz / (abs(lamp.y) + 0.25) * 0.06;
            float shade = PACK_Density(deck + toward) + PACK_Density(deck + (2.0 * toward)) + (0.5 * PACK_Density(deck + (3.0 * toward)));
            float through = exp(-0.7 * shade);
            float c = dot(n, lamp);
            float edge = 1.0 + (1.2 * pow(saturate(c), 8.0) * (1.0 - density));
            float3 light = ((sunlight * 0.16 * day) + (float3(0.06, 0.08, 0.14) * dark)) * through * edge;
            float3 fill = (PACK_Air(float3(0.0, 1.0, 0.0), lamp) * 1.4 * day) + (float3(0.004, 0.006, 0.015) * dark);
            float3 cloud = light + (fill * (0.55 + (0.45 * (1.0 - density))));
            sky = lerp(sky, cloud, density * 0.92);
            covered = density;
        }
    }

    // Below the horizon, the haze along it darkening down into the ground.
    [branch]
    if (n.y < 0.0)
    {
        float3 horizon = (PACK_Air(normalize(float3(n.x, 0.0, n.z) + float3(0.0, 1e-4, 0.0)), lamp) * day) + (night * dark);
        sky = lerp(sky, lerp(horizon, horizon * 0.25, smoothstep(0.0, 0.25, -n.y)), smoothstep(0.0, 0.01, -n.y));
    }

    float3 shown = PACK_Film(sky * 0.85);
#if ENV
    // What shiny things in the game reflect: the sun (or the moon) far brighter than the screen
    // shows it, with a tight glow, so water, glass, metal and wet ground give back a strong, crisp
    // sun. The light (Linear) reflection variants carry it past 1; the others show it white.
    float hot = (Fill(angle - (PACK_DISC * 1.5), pixel) + (0.3 * exp(-angle / 0.03))) * step(0.0, n.y) * (1.0 - covered);
    float3 source = ((sunlight / PACK_SUN) * 6.0 * day) + (float3(0.70, 0.76, 0.92) * 1.5 * (1.0 - day));
    shown += source * hot;
#endif
    return shown * LEVEL;
