// Ringed Planet: a gas giant and its rings low over a rocky moon at dusk (see the functions file).
#if ENV
    float clock = 0.5;   // reflections get a still picture
    const int octaves = 2;
#else
    float clock = saturate(TIME);
    const int octaves = 4;
#endif
    float phi = atan2(n.z, n.x);            // round the horizon, in radians
    float e = asin(clamp(n.y, -1.0, 1.0));  // elevation, in radians
    // How far one screen pixel turns the view, in radians: the width of a smooth edge.
    float pixel = max(length(fwidth(n)), 0.0002);
    float up = saturate(n.y);

    // The sun low on the game sun's bearing, and the planet a quarter of the way round from it,
    // so the planet is lit from the side.
    float bearing = SunBearing();
    float3 sun = Toward(bearing, 0.10);
    float sun_angle = acos(clamp(dot(n, sun), -1.0, 1.0));
    float sunward = saturate(dot(normalize(n.xz + 1e-5), normalize(sun.xz)));

    // The planet is far enough off to be drawn as seen from far away. `q` is the point in the
    // planet's own frame, across and up, in planet radii on a plane square to its centre; the
    // frame's third way points back at us. The ring plane leans by TILT, so the rings show as an
    // ellipse seen from a little below, the near side crossing the planet's face above its middle
    // where the horizon does not hide it, and rolls a little with it. At 0 they are edge on, kept
    // a hair open so they still show as a thin line.
    float radius = 0.35 * SIZE;
    float3 centre = Toward(bearing + (0.5 * PI), 0.19);
    float3 ax = normalize(float3(-centre.z, 0.0, centre.x));
    float3 ay = cross(ax, centre);
    float facing = dot(n, centre);
    float ahead = step(0.05, facing);
    float2 q = float2(dot(n, ax), dot(n, ay)) / (max(facing, 0.05) * tan(radius));
    float3 sl = float3(dot(sun, ax), dot(sun, ay), -dot(sun, centre));
    float open = ((TILT < 0.0) ? -1.0 : 1.0) * max(abs(TILT), 0.015);
    float roll = 0.5 * TILT;
    float3 axis = float3(-sin(roll) * cos(open), cos(roll) * cos(open), -sin(open));
    float d = length(q);
    float qpx = max(length(fwidth(q)), 1e-5);
    // Where this line of sight crosses the ring plane, and how far that is from the centre.
    float3 rq = float3(q, -dot(axis.xy, q) / axis.z);
    float rr = length(rq);
    float rpx = max(fwidth(rr), 1e-5);
    float disc = Fill(d - 1.0, qpx) * ahead;

    // Dusk: the horizon colour low down, dark teal higher, near black overhead, paler and bluer
    // low toward the sun.
    float3 sky = lerp(SKY_COLOUR, float3(0.030, 0.085, 0.100), smoothstep(0.0, 0.42, up));
    sky = lerp(sky, float3(0.006, 0.010, 0.016), smoothstep(0.30, 1.0, up));
    sky += float3(0.30, 0.42, 0.55) * 0.30 * pow(sunward, 5.0) * exp(-up / 0.12);
    sky += SKY_COLOUR * 0.20 * exp(-up / 0.025);
#if !ENV
    // Steady stars, fewer low down and in the light toward the sun.
    [branch]
    if (up > 0.08)
    {
        float3 stars = Stars(phi, e, pixel, 0.014, 0.07, 0.35, 1.0);
        stars += Stars(phi, e, pixel, 0.032, 0.16, 0.60, 2.0);
        stars += Stars(phi, e, pixel, 0.080, 0.26, 0.85, 3.0);
        sky += stars * STARS * smoothstep(0.08, 0.55, up) * (1.0 - (0.85 * pow(sunward, 3.0) * exp(-up / 0.3)));
    }
#endif
    // The sun: small, blue-white, with a tight dim glow.
    sky += float3(0.55, 0.70, 0.90) * ((0.16 * exp(-sun_angle / 0.05)) + (0.05 * exp(-sun_angle / 0.25)));
    sky = lerp(sky, float3(0.86, 0.93, 1.00), Fill(sun_angle - 0.010, pixel));

    // Two small moons at fixed places above and beside the planet, lit from the same side as it.
    float4 moon = Moon(n, Toward(bearing + (0.5 * PI) + 0.78, 0.50), 0.020, sun, pixel, float3(0.62, 0.60, 0.58), 3.0);
    sky = lerp(sky, moon.rgb, moon.a);
    moon = Moon(n, Toward(bearing + (0.5 * PI) + 0.30, 0.66), 0.010, sun, pixel, float3(0.70, 0.58, 0.48), 9.0);
    sky = lerp(sky, moon.rgb, moon.a);

    // The planet: banded cloud tops, darker toward the edge, a thin bright rim of air on the lit
    // limb, the night side faintly lit by the rings, and the rings' shadow across it.
    float sa = dot(sl, axis);
    [branch]
    if ((ahead > 0.0) && (d < 1.12))
    {
        float3 p = normalize(float3(q, sqrt(saturate(1.0 - (d * d)))));
        float lam = dot(p, sl);
        float3 tops = CloudTops(p, axis, 0.14 * (Ease(clock) - 0.5), octaves);
        float light = pow(saturate((lam + 0.12) / 1.12), 1.3);
        float3 planet = tops * light * (0.40 + (0.60 * sqrt(p.z)));
        float along = -dot(p, axis) / ((abs(sa) > 1e-3) ? sa : 1e-3);
        float shadow = (along > 0.0) ? RingOpacity(length(p + (along * sl)), 0.03) : 0.0;
        planet *= 1.0 - (0.85 * shadow * saturate(RINGS));
        planet += tops * float3(0.040, 0.045, 0.060) * (1.0 - light);
        float3 air = lerp(PLANET_COLOUR, float3(0.85, 0.92, 1.0), 0.6);
        planet += air * 0.45 * pow(1.0 - p.z, 5.0) * smoothstep(-0.05, 0.35, lam);
        // Thinner air seen past the edge, only on the lit side.
        float halo = exp(-max(d - 1.0, 0.0) / 0.012) * smoothstep(0.0, 0.5, dot(q / max(d, 1e-4), sl.xy)) * 0.22;
        sky += air * halo * (1.0 - disc) * ahead;
        // Seen through the haze low over the horizon.
        planet = lerp(planet, SKY_COLOUR * 0.8, 0.35 * exp(-max(e, 0.0) / 0.06));
        sky = lerp(sky, planet, disc);
    }

    // The rings, hidden where they pass behind the planet, darkened where the planet's shadow
    // falls across them, and dimmer when we see the face the sun is not on.
    [branch]
    if ((ahead > 0.0) && (rr > 1.2) && (rr < 2.32))
    {
        float cover = RingOpacity(rr, rpx) * saturate(RINGS);
        cover *= (rq.z > sqrt(saturate(1.0 - (d * d)))) ? 1.0 : (1.0 - disc);
        float along = dot(rq, sl);
        float lit = 1.0 - (smoothstep(0.0, -0.04, along) * (1.0 - smoothstep(0.97, 1.03, length(rq - (along * sl)))));
        float face = lerp(0.75, 1.0, smoothstep(-0.02, 0.02, sa * sign(axis.z)));
        float3 tint = lerp(PLANET_COLOUR, float3(0.86, 0.84, 0.80), 0.6);
        tint = lerp(tint * float3(0.75, 0.76, 0.80), tint, smoothstep(1.45, 1.6, rr));
        float3 ring = tint * 0.75 * RINGS * face * (0.06 + (0.94 * lit));
        sky = lerp(sky, ring, saturate(cover));
    }

    // Far mesas hazy against the sky, and near rock spires and buttes black in front of them,
    // with a gap toward the sun so it shows low over the plain. Each height is taken half a pixel
    // either side, which gives how steep the edge is, so cliffs are smoothed as well as slopes.
    float3 haze = lerp(SKY_COLOUR * 0.30, float3(0.02, 0.018, 0.03), 0.5);
    [branch]
    if ((e > -0.01) && (e < 0.17))
    {
        float turn = phi - bearing;
        turn -= TAU * round(turn / TAU);
        float gap = 1.0 - (0.75 * exp(-(turn * turn) / 0.03));
        float half_px = 0.5 * pixel / max(cos(e), 0.2);
        float left = Mesas(phi - half_px) * gap;
        float right = Mesas(phi + half_px) * gap;
        float far = e - (0.5 * (left + right));
        sky = lerp(sky, haze, saturate(0.5 - (far / sqrt(((right - left) * (right - left)) + (pixel * pixel)))));
        left = Rocks(phi - half_px, e) * gap;
        right = Rocks(phi + half_px, e) * gap;
        float near = e - (0.5 * (left + right));
        sky = lerp(sky, float3(0.012, 0.010, 0.018), saturate(0.5 - (near / sqrt(((right - left) * (right - left)) + (pixel * pixel)))));
    }

    // Below the horizon, in front of the rocks, a dark rocky plain: patches of bare rock and
    // dust, its grain fading out toward the horizon before it can shimmer, faintly lit toward
    // the planet and the sun, and lost in haze far off.
    float2 plain = n.xz / max(-n.y, 0.01);
    float grain = length(fwidth(plain));
    [branch]
    if (e < pixel)
    {
        float slab = (0.65 * Noise2(plain * 1.2)) + (0.35 * Noise2((plain * 3.1) + 7.0));
        float patch = saturate(((slab - 0.52) / max(1.7 * grain, 0.01)) + 0.5);
        patch = lerp(patch, 0.4, saturate(grain * 0.8));
        float rock = (Noise2((plain * 6.0) + 5.0) - 0.5) * saturate(1.0 - (grain * 12.0));
        rock += (Noise2((plain * 19.0) + 9.0) - 0.5) * 0.6 * saturate(1.0 - (grain * 38.0));
        float3 ground = lerp(float3(0.085, 0.071, 0.088), float3(0.040, 0.034, 0.046), patch) * (1.0 + (1.2 * rock));
        float towardplanet = saturate(dot(normalize(n.xz + 1e-5), normalize(centre.xz)));
        ground += (PLANET_COLOUR * 0.035 * pow(towardplanet, 3.0)) + (float3(0.30, 0.42, 0.55) * 0.025 * pow(sunward, 4.0));
        ground = lerp(ground, haze, exp(min(e, 0.0) / 0.02));
        sky = lerp(sky, ground, Fill(e, pixel));
    }
    return sky * LEVEL;
