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
    float up = saturate(n.y);

    // Night over a city under an overcast: a blue haze along the horizon, lit by the city, deepening
    // to navy overhead so the cloud deck sits on blue rather than a black void.
    float3 haze = float3(0.13, 0.16, 0.27);
    float3 sky = lerp(haze, float3(0.085, 0.10, 0.18), smoothstep(0.0, 0.20, up));
    sky = lerp(sky, float3(0.055, 0.07, 0.13), smoothstep(0.14, 0.80, up));
    // A heavy grey overcast low over the city, lit a little from underneath by it, so brightest
    // toward the horizon, drifting a little to and fro; `cover` is how much cloud there is.
    float cover;
    sky = ATMO_Overcast(sky, n, up, clock, cover);

#if !ENV
    // A few stars show through the glow, high up and between the clouds.
    float3 grid = n * 120.0;
    float3 box = floor(grid);
    float3 centre = box + 0.5 + ((float3(Hash3(box), Hash3(box + 7.1), Hash3(box + 13.7)) - 0.5) * 0.5);
    float star = step(0.985, Hash3(box + 21.3)) * (1.0 - smoothstep(0.0, 0.16, length(grid - centre)));
    sky += star * 0.35 * smoothstep(0.35, 0.8, up) * (1.0 - smoothstep(0.0, 0.6, cover)) * float3(0.85, 0.90, 1.0);
#endif

    // The wet ground underfoot, far off and wherever nothing else is: dark, with a sheen of the
    // haze toward the horizon. The street itself (neotokyo_street.hlsl) goes in among the rings.
    sky = lerp(sky, float3(0.030, 0.032, 0.045) + (haze * 0.22 * exp(e / 0.045)), smoothstep(0.0, 0.014, -e));

    // Distant rows along the horizon, seen between the near buildings: a far row lost in the
    // haze, a middle row and a nearer one. Below the street they are not worked out.
    [branch]
    if ((e > -0.02) && (e < 0.40))
    {
        [loop]
        for (int row = 0; row < 3; row++)
        {
            float cells = (row == 0) ? 230.0 : ((row == 1) ? 120.0 : 60.0);
            float base = (row == 0) ? -0.004 : ((row == 1) ? -0.008 : -0.012);
            float low = (row == 0) ? 0.006 : ((row == 1) ? 0.018 : 0.035);
            float high = (row == 0) ? 0.050 : ((row == 1) ? 0.15 : 0.30);
            float gap = (row == 0) ? 0.35 : ((row == 1) ? 0.7 : 1.0);
            float3 body = (row == 0) ? float3(0.10, 0.05, 0.13) : ((row == 1) ? float3(0.055, 0.035, 0.085) : float3(0.030, 0.026, 0.050));
            float2 pane = (row == 0) ? float2(0.0030, 0.0042) : ((row == 1) ? float2(0.0040, 0.0056) : float2(0.0055, 0.0075));
            float bright = (row == 0) ? 0.55 : ((row == 1) ? 0.70 : 0.80);
            float fog = (row == 0) ? 0.45 : ((row == 1) ? 0.25 : 0.12);
            float4 rows = Skyline(u + (0.0031 * row), e, pixel, clock, cells, base, low, high, gap, row + 1.0, body, pane, bright);
            sky = lerp(sky, lerp(rows.rgb, haze, fog), rows.a);
            if (row == 0)
            {
                sky = lerp(sky, haze, 0.30 * exp(-abs(e) / 0.025));
            }
        }
        sky = lerp(sky, haze, 0.16 * exp(-abs(e) / 0.020));
    }
    // The mist lying low in the streets (neotokyo_atmosphere.hlsl): its wisps and the slope of
    // the view, the same for every ring of buildings. Out beyond them it is seen in the gaps.
    float slope = tan(clamp(e, -1.3, 1.45));
    float wisp = ATMO_Wisp(phi, e, clock);
    sky = lerp(sky, ATMO_MIST, ATMO_Mist(slope, e, 8.0, wisp) * smoothstep(0.30, 0.15, abs(e)));

    // The near city: a ring of buildings close round, and three more behind it, the nearest
    // first. The farther ring only shows where the nearer leaves a gap, and the light of its
    // signs only where it can be seen.
    float3 city = float3(0.0, 0.0, 0.0);
    float shown = 0.0;
    float3 glow = float3(0.0, 0.0, 0.0);
    // Holograms floating over the roofs. Each is put in front of the first ring farther away
    // than it is, so the nearer buildings, their roof boards and the building a hologram's
    // projector stands on hide it, in the street's reflection too. Their light joins the signs'
    // light in the air, which the rain catches. The reflection (ENV) variant has no holograms.
    float holo_dist = 1.0e4;
    float3 holo_light = float3(0.0, 0.0, 0.0);
#if ENV
    float4 holo = float4(0.0, 0.0, 0.0, 0.0);
#else
    float4 holo = HOLO_Layer(n, phi, e, pixel, clock, holo_dist, holo_light);
#endif
    // The spiral railways round three of the round towers, with their bullet trains: each goes
    // in just before its tower's ring (the tower hides its far side itself). Where it and a
    // hologram are both before the same ring, the nearer goes in first.
    float spiral_dist = 1.0e4;
    float3 spiral_light = float3(0.0, 0.0, 0.0);
#if ENV
    float4 spiral = float4(0.0, 0.0, 0.0, 0.0);
#else
    float4 spiral = SPIRAL_Layer(n, phi, e, pixel, clock, spiral_dist, spiral_light);
#endif
    // The street below, its traffic and the people walking it: met where the view reaches the
    // ground (or a car or an umbrella over it), it goes in among the rings there. Its wet asphalt
    // is only partly opaque, so the reflections of what is beyond show through it.
    float street_dist = 1.0e4;
    float3 street_light = float3(0.0, 0.0, 0.0);
#if ENV
    float4 street = float4(0.0, 0.0, 0.0, 0.0);
#else
    float4 street = STREET_Layer(n, e, pixel, clock, float3(0.30, 0.18, 0.48), street_dist, street_light);
#endif
    SignHit front_sign = (SignHit)0;
    [loop]
    for (int ring = 0; ring < 4; ring++)
    {
        // Four rings, each farther, with more and taller buildings, so the gaps between the
        // near ones show more city behind them rather than sky. They stand close (brought in
        // by about 0.7 on 18 Nov 2026); the places round each ring keep the buildings their
        // width, so nearer means bigger on screen.
        float D = (ring == 0) ? 0.7 : ((ring == 1) ? 1.7 : ((ring == 2) ? 3.0 : 5.0));
        float cells = (ring == 0) ? 9.0 : ((ring == 1) ? 15.0 : ((ring == 2) ? 22.0 : 31.0));
        float low = (ring == 0) ? 0.25 : ((ring == 1) ? 0.45 : ((ring == 2) ? 0.9 : 1.4));
        float high = (ring == 0) ? 1.5 : ((ring == 1) ? 2.8 : ((ring == 2) ? 4.4 : 6.8));
        // The street, the holograms and the spiral railways each go in just before the first
        // ring behind them, the nearest first.
        [unroll]
        for (int layer_k = 0; layer_k < 3; layer_k++)
        {
            float nearest = min(street_dist, min(spiral_dist, holo_dist));
            if (nearest < D)
            {
                int which = (nearest == street_dist) ? 0 : ((nearest == spiral_dist) ? 1 : 2);
                float4 over = (which == 0) ? street : ((which == 1) ? spiral : holo);
                city += (1.0 - shown) * over.rgb;
                glow += (1.0 - shown) * ((which == 0) ? street_light : ((which == 1) ? spiral_light : holo_light));
                shown += (1.0 - shown) * over.a;
                street_dist = (which == 0) ? 1.0e5 : street_dist;
                spiral_dist = (which == 1) ? 1.0e5 : spiral_dist;
                holo_dist = (which == 2) ? 1.0e5 : holo_dist;
            }
        }
        float3 light = float3(0.0, 0.0, 0.0);
        SignHit hit = (SignHit)0;
        float4 layer = Facade(phi, e, pixel, clock, D, cells, low, high, ring, light, hit);
        // The mist lying low in the street between the eye and this ring.
        float mist = ATMO_Mist(slope, e, D, wisp);
        // Of the rings' signs at this point, the one that shows most is drawn after the loop;
        // the farther rings' signs a little dimmed by the air and the mist.
        hit.weight *= (1.0 - shown) * layer.a * (1.0 - (0.10 * ring)) * (1.0 - (0.8 * mist));
        if (hit.weight > front_sign.weight)
        {
            front_sign = hit;
        }
        // The farther rings are more and more lost in the wet air, and the mist low down.
        layer.rgb = lerp(layer.rgb, haze * 0.5, 0.09 * ring);
        layer.rgb = lerp(layer.rgb, ATMO_MIST + (light * 0.8), mist);
        glow += light * (1.0 - shown) * (1.0 - (0.12 * ring));
        city += (1.0 - shown) * layer.a * layer.rgb;
        shown += (1.0 - shown) * layer.a;
        if (shown > 0.995)
        {
            break;
        }
    }
#if !ENV
    [branch]
    if (front_sign.weight > 0.0)
    {
        city += front_sign.weight * SignColour(front_sign.sign, front_sign.p, front_sign.aa, clock);
    }
#endif
    // The street or a hologram beyond every ring goes in last, in front of the distant rows.
    if (street_dist < 1.0e5)
    {
        city += (1.0 - shown) * street.rgb;
        glow += (1.0 - shown) * street_light;
        shown += (1.0 - shown) * street.a;
    }
    if (holo_dist < 1.0e5)
    {
        city += (1.0 - shown) * holo.rgb;
        glow += (1.0 - shown) * holo_light;
        shown += (1.0 - shown) * holo.a;
    }
#if !ENV
    // Searchlights on roofs just behind the city, their beams swinging slowly up into the cloud.
    // They belong to the sky, behind the near city, which hides their lamps, and rise out of the
    // haze over the distant rows; they are worked out only where the sky shows.
    [branch]
    if ((e > 0.12) && (e < 1.24) && (shown < 0.995))
    {
        sky += ATMO_Searchlights(n, phi, pixel, clock, cover) * smoothstep(0.12, 0.24, e);
    }
#endif
    sky = city + ((1.0 - shown) * sky) + glow;

#if !ENV
    // A very light rain: the calm rain's soft streaks, few and faint. Each streak is lit by
    // what is behind it, so against the dark sky it takes a little of the city's purple and in
    // front of the signs a share of their own light, and it shows faintly everywhere rather than
    // vanishing against anything bright. Streaks sit on the view sphere (bearing and elevation),
    // not on the screen, so turning the camera does not drag them across the city.
    float2 rain_uv = float2((phi / TAU) + 0.5, 0.5 - (e / PI));
    float rain = Downpour(rain_uv, 2.0, clock);
    float3 lit = lerp(float3(0.24, 0.18, 0.32), float3(0.18, 0.20, 0.30), up) + (sky * 0.55) + (glow * 0.8);
    sky += rain * lit * 0.55;
#endif
    // The reference pictures' colour grade: cool blue, navy shadows, vivid neon. In the
    // reflections too, so what the game's shiny surfaces show matches the sky.
    sky = ATMO_Grade(sky);
    return sky * LEVEL;
