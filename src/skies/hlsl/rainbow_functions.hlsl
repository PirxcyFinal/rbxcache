// Rainbow: an afternoon just after rain. The sun stands about 20 degrees up on the game sun's
// bearing; opposite it a dark curtain of rain hangs over wet green fields and hills, and in front
// of it a rainbow sits where real geometry puts it, round the point straight away from the sun:
// the bright primary bow at 42 degrees, red outside, the dark band beyond it and the fainter
// secondary at 51 degrees with its colours the other way round. Breaking cumulus drifts slowly to
// and fro over a fresh blue sky, lit at the edges that face the sun.

static const float TAU = 6.2831853;
static const float PI = 3.14159265;

float Hash2(float2 p) { return frac(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }
float Hash3(float3 p) { return frac(sin(dot(p, float3(127.1, 311.7, 74.7))) * 43758.5453); }

float Noise2(float2 p)
{
    float2 cell = floor(p);
    float2 f = frac(p);
    f = f * f * (3.0 - (2.0 * f));
    return lerp(lerp(Hash2(cell), Hash2(cell + float2(1.0, 0.0)), f.x),
                lerp(Hash2(cell + float2(0.0, 1.0)), Hash2(cell + float2(1.0, 1.0)), f.x), f.y);
}

float Noise3(float3 p)
{
    float3 cell = floor(p);
    float3 f = frac(p);
    f = f * f * (3.0 - (2.0 * f));
    float a = lerp(Hash3(cell), Hash3(cell + float3(1.0, 0.0, 0.0)), f.x);
    float b = lerp(Hash3(cell + float3(0.0, 1.0, 0.0)), Hash3(cell + float3(1.0, 1.0, 0.0)), f.x);
    float c = lerp(Hash3(cell + float3(0.0, 0.0, 1.0)), Hash3(cell + float3(1.0, 0.0, 1.0)), f.x);
    float d = lerp(Hash3(cell + float3(0.0, 1.0, 1.0)), Hash3(cell + float3(1.0, 1.0, 1.0)), f.x);
    return lerp(lerp(a, b, f.y), lerp(c, d, f.y), f.z);
}

// Layers of noise, 0 to 1. Reflections ask for fewer layers.
float Cloud(float2 p, int octaves)
{
    float sum = 0.0;
    float weight = 0.5;
    for (int octave = 0; octave < octaves; octave++)
    {
        sum += weight * Noise2(p);
        p = (p * 2.03) + 19.19;
        weight *= 0.5;
    }
    return sum;
}

// Layers of 3D noise, 0 to 1, for shapes that go all the way round the horizon without a seam.
float Cloud3(float3 p)
{
    float sum = 0.0;
    float weight = 0.5;
    for (int octave = 0; octave < 3; octave++)
    {
        sum += weight * Noise3(p);
        p = (p * 2.03) + 19.19;
        weight *= 0.5;
    }
    return sum;
}

// The sky clock eased to a stop at both ends, so nothing driven by it jerks where it turns at zero.
float Ease(float clock)
{
    float c = saturate(clock);
    return c * c * (3.0 - (2.0 * c));
}

// How much of a shape covers a point, from its distance `d` (negative inside), a pixel `px` wide.
float Fill(float d, float px)
{
    return saturate(0.5 - (d / px));
}

// An angle brought into -pi to pi.
float Wrap(float a)
{
    return a - (TAU * round(a / TAU));
}

float Luma(float3 c)
{
    return dot(c, float3(0.30, 0.55, 0.15));
}

// Where the sun is: an afternoon sun about 20 degrees up, on the bearing of the game's own sun so
// the shadows in the game lean the right way, or toward the south-west if the game gives no sun.
float3 SunDirection()
{
    float3 lamp = -G[16].xyz;
    float bearing = (dot(lamp.xz, lamp.xz) > 1e-6) ? atan2(lamp.z, lamp.x) : 0.6;
    float rise = 0.35;
    return float3(cos(bearing) * cos(rise), sin(rise), sin(bearing) * cos(rise));
}

// The haze along the horizon: pale and bright toward the sun, a cooler grey on the rainy side.
float3 Haze(float rain)
{
    return lerp(lerp(SKY_COLOUR, float3(0.80, 0.85, 0.90), 0.55), float3(0.47, 0.51, 0.56), rain);
}

// The open sky in direction `d` before any cloud: the horizon pale, SKY_COLOUR above it, deeper
// toward the zenith, and only a tight, dim brightening round the sun.
float3 SkyColour(float3 d, float3 sun, float rain)
{
    float up = saturate(d.y);
    float3 sky = lerp(Haze(rain * 0.5), SKY_COLOUR, smoothstep(0.0, 0.40, up));
    sky = lerp(sky, SKY_COLOUR * float3(0.70, 0.78, 0.88), smoothstep(0.45, 1.0, up));
    float angle = acos(clamp(dot(d, sun), -1.0, 1.0));
    sky += float3(0.07, 0.06, 0.04) * exp(-angle / 0.30);
    sky += float3(0.20, 0.18, 0.12) * exp(-angle / 0.04);
    return sky;
}

// The colour of one part of the spectrum, `x` 0 at violet to 1 at red. Soft overlapping humps,
// so the bow's colours run into one another with no hard stripe.
float3 Hue(float x)
{
    float r = smoothstep(0.40, 0.75, x) + (0.5 * (1.0 - smoothstep(0.0, 0.25, x)));
    float t = (x - 0.55) / 0.21;
    float g = exp(-t * t);
    float b = 1.0 - smoothstep(0.25, 0.55, x);
    // The violet end is the faintest, as in a real bow.
    return float3(r, g, b) * (0.55 + (0.45 * smoothstep(0.05, 0.45, x)));
}

// The light of both bows at `theta` degrees from the point straight away from the sun. Each
// colour has its own rainbow angle and spreads only to one side of it, with a sharp edge where
// no light can be turned any further (outside the primary, inside the secondary) and a softer
// tail on the other side; summed over the spectrum this gives red outside the primary and inside
// the secondary, the colours paling as they overlap, as the sun's disc and the drops' sizes blur
// them in the sky.
float3 Bows(float theta)
{
    float3 primary = 0.0;
    float3 secondary = 0.0;
    [unroll]
    for (int k = 0; k < 9; k++)
    {
        float x = (k + 0.5) / 9.0;
        float3 hue = Hue(x);
        float outside = theta - (40.8 + (1.7 * x));
        float w = outside / ((outside > 0.0) ? 0.35 : 0.80);
        primary += hue * exp(-w * w);
        float inside = (53.3 - (2.8 * x)) - theta;
        float v = inside / ((inside > 0.0) ? 0.45 : 1.10);
        secondary += hue * exp(-v * v);
    }
    return (primary * (BOW / 9.0) * 2.3) + (secondary * (SECOND / 9.0) * 0.85);
}
