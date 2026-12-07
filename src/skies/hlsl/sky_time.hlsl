// What goes round a sky's own effect when it follows the game's sun or shows a moon and stars:
// effects.rs puts this in place of the wrapper's `Effect` (the sky's own is renamed `SkyEffect`),
// only for a sky with any of the three on, so every other sky compiles exactly as before.
//
//   SKY_FOLLOW     1: the sky shows only at its own time of day, fading in and out round sunrise and
//              sunset; 0: always.
//   SKY_NIGHT_SKY  1 for a night sky (shown when the sun is down), 0 for a day sky.
//   SKY_MOON       how bright a moon is drawn (0: none). SKY_MOON_PHASE is the moon's age, 0 new, 0.5
//              full, set when the sky is applied to tonight's real one.
//   SKY_STARS      how bright the real bright stars are drawn (0: none), over a faint field of others.
//
// What time of day it is comes from the game's key light: G[16] is the way it shines, G[15] its
// colour. The sun is up when it shines from above and is bright; checking both covers a game that
// makes the moon its light at night, which would shine from above but dimly.
#ifndef SKY_FOLLOW
#define SKY_FOLLOW 0
#endif
#ifndef SKY_NIGHT_SKY
#define SKY_NIGHT_SKY 1
#endif
#ifndef SKY_MOON
#define SKY_MOON 0
#endif
#ifndef SKY_MOON_PHASE
#define SKY_MOON_PHASE 0.5
#endif
#ifndef SKY_STARS
#define SKY_STARS 0
#endif

// 1 in the day, 0 at night, easing between round sunrise and sunset.
float TIME_Day()
{
    float height = -G[16].y;
    float bright = dot(G[15].xyz, float3(0.2126, 0.7152, 0.0722));
    return smoothstep(-0.05, 0.15, height) * smoothstep(0.2, 0.5, bright);
}

float TIME_Hash(float3 p)
{
    return frac(sin(dot(p, float3(127.1, 311.7, 74.7))) * 43758.5453);
}

// The bright stars of the northern sky's best-known shapes: right ascension (hours), declination
// (degrees) and magnitude. Orion, the Plough, Cassiopeia, Cygnus with Vega and Altair (the Summer
// Triangle), Polaris, Taurus and the Pleiades, Gemini, Leo and the brightest others.
static const float3 TIME_Bright[48] =
{
    float3(5.919, 7.41, 0.5), float3(5.242, -8.20, 0.1), float3(5.419, 6.35, 1.6), float3(5.533, -0.30, 2.2),
    float3(5.603, -1.20, 1.7), float3(5.679, -1.94, 1.8), float3(5.796, -9.67, 2.1), float3(5.586, 9.93, 3.4),
    float3(11.062, 61.75, 1.8), float3(11.031, 56.38, 2.3), float3(11.897, 53.69, 2.4), float3(12.257, 57.03, 3.3),
    float3(12.900, 55.96, 1.8), float3(13.399, 54.93, 2.2), float3(13.792, 49.31, 1.9),
    float3(0.675, 56.54, 2.2), float3(0.153, 59.15, 2.3), float3(0.945, 60.72, 2.2), float3(1.430, 60.24, 2.7), float3(1.907, 63.67, 3.4),
    float3(2.530, 89.26, 2.0),
    float3(20.690, 45.28, 1.3), float3(20.370, 40.26, 2.2), float3(20.770, 33.97, 2.5), float3(19.512, 27.96, 3.1), float3(19.750, 45.13, 2.9),
    float3(18.616, 38.78, 0.0), float3(19.846, 8.87, 0.8),
    float3(4.599, 16.51, 0.9), float3(3.791, 24.11, 2.9), float3(3.747, 24.37, 3.7), float3(3.763, 24.47, 3.9), float3(5.438, 28.61, 1.7),
    float3(7.577, 31.89, 1.6), float3(7.755, 28.03, 1.1), float3(6.629, 16.40, 1.9),
    float3(10.140, 11.97, 1.4), float3(11.818, 14.57, 2.1), float3(10.333, 19.84, 2.0), float3(9.880, 26.01, 3.0),
    float3(6.752, -16.72, -1.5), float3(7.655, 5.22, 0.4), float3(14.261, 19.18, -0.1), float3(5.278, 46.00, 0.1),
    float3(13.420, -11.16, 1.0), float3(16.490, -26.43, 1.1), float3(2.120, 23.46, 2.0), float3(3.405, 49.86, 1.8),
};

// A star's direction: the sky turned so the celestial pole stands 40 degrees up in the north (-z).
float3 TIME_Star(float hours, float degrees)
{
    float ra = hours * 0.2617994;
    float dec = degrees * 0.0174533;
    float3 q = float3(cos(dec) * cos(ra), cos(dec) * sin(ra), sin(dec));
    const float3 pole = float3(0.0, 0.6427876, -0.7660444);
    const float3 east = float3(1.0, 0.0, 0.0);
    const float3 south = float3(0.0, 0.7660444, 0.6427876);
    return (q.x * east) + (q.y * south) + (q.z * pole);
}

// The stars, added light, brightest first. Only above the horizon.
float3 TIME_Stars(float3 n)
{
    float3 light = float3(0.0, 0.0, 0.0);
    // Unrolled, so each star's direction is worked out by the compiler, not by every pixel.
    [unroll]
    for (int k = 0; k < 48; k++)
    {
        float3 s = TIME_Star(TIME_Bright[k].x, TIME_Bright[k].y);
        float glow = pow(2.512, -TIME_Bright[k].z);
        float near_ = dot(n, s);
        // A point a little over a pixel wide, a touch larger for the brighter ones.
        float size = 0.9999965 - (0.0000025 * saturate(glow));
        light += smoothstep(size, 1.0, near_) * min(glow, 2.5) * float3(0.95, 0.97, 1.0);
    }
    // A faint field of others, each twinkling on its own beat.
    float3 cell = floor(n * 420.0);
    float faint = step(0.9965, TIME_Hash(cell));
    float3 centre = normalize((cell + 0.5) / 420.0);
    faint *= smoothstep(0.999992, 1.0, dot(n, centre)) * (0.55 + (0.45 * sin((TIME * 37.0) + (TIME_Hash(cell + 7.0) * 30.0))));
    return (light + (faint * 0.45)) * saturate(n.y * 6.0);
}

// The moon, low in the south-west, lit as tonight's phase lights it, with a faint halo.
float3 TIME_Moon(float3 n)
{
    const float3 at = normalize(float3(-0.55, 0.42, 0.72));
    const float radius = 0.028;
    float3 right = normalize(cross(float3(0.0, 1.0, 0.0), at));
    float3 up = cross(at, right);
    float2 p = float2(dot(n, right), dot(n, up)) / radius;
    float r = length(p);
    float facing = step(0.0, dot(n, at));
    // The lit side: a sphere lit from the angle the phase puts the sun at.
    float angle = SKY_MOON_PHASE * 6.2831853;
    float3 sunward = float3(sin(angle), 0.0, -cos(angle));
    float3 normal = float3(p, sqrt(saturate(1.0 - (r * r))));
    float lit = smoothstep(-0.05, 0.12, dot(normal, sunward));
    // Darker seas across its face.
    float seas = 0.78 + (0.22 * TIME_Hash(floor(float3(p * 5.0, 3.0))));
    float disc = (1.0 - smoothstep(0.96, 1.0, r)) * facing;
    float halo = exp(-max(r - 1.0, 0.0) * 2.2) * 0.06 * (1.0 - disc) * facing * (0.3 + (0.7 * (1.0 - abs((SKY_MOON_PHASE * 2.0) - 1.0))));
    return ((disc * lit * seas * float3(0.95, 0.93, 0.86)) + (halo * float3(0.75, 0.8, 0.95))) * saturate(n.y * 8.0 + 0.2);
}

float3 Effect(float3 rgb, SkyIn i, float3 n)
{
    float3 sky = SkyEffect(rgb, i, n);
    // Stars and moon come out as the sky darkens, and are hidden behind what the sky draws bright.
    // (SKY_MOON and SKY_STARS may be fractions, which the preprocessor cannot test, so this is an if.)
    if ((SKY_MOON + SKY_STARS) > 0.0)
    {
        float dark = 1.0 - saturate(dot(sky, float3(0.2126, 0.7152, 0.0722)) * 2.5);
        sky += ((TIME_Stars(n) * SKY_STARS) + (TIME_Moon(n) * SKY_MOON)) * dark * (1.0 - TIME_Day());
    }
#if SKY_FOLLOW
    float shown = SKY_NIGHT_SKY ? (1.0 - TIME_Day()) : TIME_Day();
    sky = lerp(rgb, sky, shown);
#endif
    return sky;
}
