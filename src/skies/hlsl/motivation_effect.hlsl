#if ENV
    // Reflections get a still sky without the lines, which would read backwards in them.
    return MOT_Scene(n, 0.004, 0.5, false) * LEVEL;
#else
    float pixel = max(length(fwidth(n)), 0.0002);
    return MOT_Scene(n, pixel, saturate(TIME), true) * LEVEL;
#endif
