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
    float3 sun = SunDirection();
    float2 flat = normalize(n.xz + 1e-5);
    // 0 toward the sun's bearing, 1 the other way.
    float away = 0.5 - (0.5 * dot(flat, normalize(sun.xz)));

    // Deep blue overhead, lighter low down.
    float3 sky = lerp(float3(0.072, 0.095, 0.190), float3(0.020, 0.038, 0.110), smoothstep(0.04, 0.85, up));
    // The eclipse's sunset: beyond the moon's shadow the sun is still up, so the horizon glows
    // all the way round, most away from the sun, where the edge of the shadow is furthest off.
    // Orange at the bottom, through a dusky rose into the blue.
    float strength = 0.62 + (0.38 * away);
    float low = exp(-max(e - 0.01, 0.0) / 0.065);
    float high = exp(-max(e, 0.0) / 0.22);
    sky += lerp(HORIZON_COLOUR, float3(0.60, 0.40, 0.65), 0.55) * 0.22 * high * strength;
    sky = lerp(sky, HORIZON_COLOUR * 0.95, low * strength * 0.90);

    // The sun's frame: x level, y up across the sky.
    float3 ax = normalize(float3(-sun.z, 0.0, sun.x));
    float3 ay = cross(ax, sun);
    float radius = 0.060 * SIZE;

#if !ENV
    // A few stars and planets, steady in the dark sky, fading into the glow low down. Venus and
    // Jupiter stand on the line of the sun's path either side of it, as they do in totality.
    float3 stars = Stars(phi, e, pixel, 0.10, 0.08, 0.85);
    float2 path = float2(0.906, -0.423);
    float3 venus = normalize(sun + (((ax * path.x) + (ay * path.y)) * -0.33));
    float3 jupiter = normalize(sun + (((ax * path.x) + (ay * path.y)) * 0.52));
    stars += Planet(n, venus, pixel, 0.95, float3(1.00, 0.97, 0.88));
    stars += Planet(n, jupiter, pixel, 0.70, float3(1.00, 0.92, 0.80));
    sky += stars * STARS * smoothstep(0.03, 0.22, up);
#endif

    // The corona, and the moon over it.
    float3 toward = n - sun;
    float2 q = float2(dot(toward, ax), dot(toward, ay));
    [branch]
    if ((dot(n, sun) > 0.0) && (length(q) < radius * CoronaExtent()))
    {
        float sway = Ease(clock);
        float spin = 0.014 * sin(sway * TAU);
        float drift = 0.30 * sway;
#if ENV
        float detail = 0.0;
#else
        float detail = 1.0;
#endif
        float3 light = Corona(q, radius, pixel, spin, drift, detail);
        // Keep the brightest of it from burning out to a flat white blob.
        light = 1.0 - exp(-light * 1.15);
        sky += light;
        // The moon, a touch off the sun's centre, black but for the faintest earthshine.
        float2 m = q - (float2(0.6, 0.8) * radius * 0.012);
        sky = lerp(sky, float3(0.006, 0.008, 0.014), Fill(length(m) - radius, pixel));
    }

    // Hills along the horizon in three ranges: the furthest pale with haze and lit by the glow,
    // the nearest black. They follow the horizon all the way round without a seam.
    [branch]
    if (e < 0.07)
    {
        float3 glow = HORIZON_COLOUR * strength;
        // The near land, black but for a little of the glow caught in the haze toward the hills.
        float3 land = lerp(float3(0.008, 0.009, 0.017), lerp(float3(0.030, 0.028, 0.050), glow * 0.10, 0.3), exp(min(e, 0.0) / 0.035));
        float cover = 1.0;
        // Below the lowest the near land dips, only the land shows, so the ranges are skipped.
        [branch]
        if (e > -0.025)
        {
            float3 around = float3(flat, 0.0);
            // Folded noise gives the far range sharper peaks than plain noise would.
            float far_ridge = 0.006 + (0.055 * (1.0 - abs((2.0 * Cloud3((around * 3.0) + float3(0.0, 0.0, 5.5))) - 1.0)));
            float mid_ridge = -0.004 + (0.040 * Cloud3((around * 3.3) + float3(0.0, 0.0, 2.7)));
            float near_ridge = -0.020 + (0.050 * Cloud3((around * 5.2) + float3(0.0, 0.0, 9.1)));
            sky = lerp(sky, lerp(float3(0.062, 0.058, 0.110), glow * 0.45, 0.22), Fill(e - far_ridge, pixel));
            sky = lerp(sky, lerp(float3(0.035, 0.033, 0.066), glow * 0.25, 0.12), Fill(e - mid_ridge, pixel));
            cover = Fill(e - near_ridge, pixel);
        }
        sky = lerp(sky, land, cover);
    }
    return sky * LEVEL;
