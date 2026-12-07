// Hot Air Balloons: sunrise over rolling hills with balloons in the air; the scene is drawn in
// balloons_functions.hlsl, below the horizon the nearest hills and the ground under the mist.
#if ENV
    float clock = 0.5;   // reflections get a still picture
#else
    float clock = saturate(TIME);
#endif
    float phi = atan2(n.z, n.x);            // round the horizon, in radians
    float e = asin(clamp(n.y, -1.0, 1.0));  // elevation, in radians
    // How far one screen pixel turns the view, in radians: the width of a smooth edge.
    float pixel = max(length(fwidth(n)), 0.0002);
    return saturate(Scene(n, phi, e, pixel, clock)) * LEVEL;
