// Solar Eclipse: the moment of totality. The black moon stands over the sun on the game sun's
// bearing, edged by a thin pink rim of chromosphere with a few small prominences, inside a pearly
// corona of fine radial streamers. The sky is a deep blue with a few stars and planets out, the
// glow of sunset runs all the way round the horizon, and dark hills stand against it. Everything
// is fixed in the sky; the corona only turns a little to and fro and shimmers, which looks right
// whichever way the sky clock runs.

static const float TAU = 6.2831853;
static const float PI = 3.14159265;

float Hash3(float3 p) { return frac(sin(dot(p, float3(127.1, 311.7, 74.7))) * 43758.5453); }

// Smooth noise in three dimensions, 0 to 1, so it lies on the sky without a seam.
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

// Layers of noise, 0 to 1.
float Cloud3(float3 p)
{
    float sum = 0.0;
    float weight = 0.5;
    for (int octave = 0; octave < 4; octave++)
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

// Where the eclipsed sun stands: about 27 degrees up, on the bearing of the game's own sun so the
// shadows in the game lean the right way, or toward the south-west if the game gives no sun.
float3 SunDirection()
{
    float3 lamp = -G[16].xyz;
    float bearing = (dot(lamp.xz, lamp.xz) > 1e-6) ? atan2(lamp.z, lamp.x) : 0.6;
    float rise = 0.48;
    return float3(cos(bearing) * cos(rise), sin(rise), sin(bearing) * cos(rise));
}

// One layer of stars, fixed and steady: only the brightest are out in totality. The sky is cut
// into rings `band` radians high, each cut into as many cells as fit round it, and a share
// `chance` of the cells hold a star. Each is drawn about a pixel across however faint, so it
// stays smooth and does not sparkle as the view turns.
float3 Stars(float phi, float e, float pixel, float band, float chance, float bright)
{
    float row = floor(e / band);
    float ring = (row + 0.5) * band;
    float slots = max(1.0, floor((TAU * cos(clamp(ring, -1.55, 1.55))) / band));
    float slot_width = TAU / slots;
    float at = (phi + PI) / slot_width;
    float3 id = float3(fmod(floor(at), slots), row, 3.0);
    float2 local = float2(frac(at), frac(e / band));
    float2 extent = float2(slot_width * max(cos(e), 0.02), band);
    float2 centre = 0.3 + (0.4 * float2(Hash3(id), Hash3(id + 7.1)));
    float r = length((local - centre) * extent);
    float size = Hash3(id + 3.3);
    float light = (0.25 + (0.75 * pow(size, 3.0))) * exp(-(r * r) / (pixel * pixel));
    float t = Hash3(id + 12.7);
    float3 tint = (t < 0.2) ? float3(1.00, 0.85, 0.68) : ((t < 0.5) ? float3(0.75, 0.86, 1.00) : float3(0.94, 0.96, 1.00));
    return step(Hash3(id + 21.3), chance) * light * bright * tint;
}

// A planet at `at`: a steady point a little larger than the stars, with a tight halo.
float3 Planet(float3 n, float3 at, float pixel, float bright, float3 tint)
{
    float r = length(n - at);
    float w = pixel * 1.3;
    return tint * bright * ((exp(-(r * r) / (w * w))) + (0.12 * exp(-r / (pixel * 3.0))));
}

// How far out the corona is drawn, in radii from the centre.
float CoronaExtent()
{
    return 2.0 + (3.0 * (0.45 + (0.55 * CORONA)));
}

// The corona round the eclipsed sun, and the chromosphere and prominences at the moon's edge.
//   q        the point against the sun, in radians across the sky (x and y in the sun's own frame)
//   radius   the moon's angular radius
//   spin     how far the corona is turned, in radians
//   drift    shifts the fine streamers along their length, for the shimmer
//   detail   0 leaves out the finest streamers (the reflection variant)
// Returns the light to add, before the moon is drawn over it.
float3 Corona(float2 q, float radius, float pixel, float spin, float drift, float detail)
{
    float d = length(q);
    float r = d / radius;              // in radii from the centre
    float out_r = max(r - 1.0, 0.0);   // in radii beyond the moon's edge
    float2 u = q / max(d, 1e-6);
    float cs = cos(spin);
    float sn = sin(spin);
    u = float2((u.x * cs) - (u.y * sn), (u.x * sn) + (u.y * cs));

    // The long axis: a real corona reaches furthest along the sun's equator, in two opposite
    // directions, and is short and combed into fine plumes over the poles.
    float2 equator = float2(0.906, -0.423);
    float along = abs(dot(u, equator));
    float wing = smoothstep(0.55, 1.0, along);
    // A few broad helmet streamers elsewhere, which also reach further and taper to points.
    float broad = Noise3(float3(u * 2.4, 1.7));
    float helmet = broad * broad;
    float scale = 0.45 + (0.55 * CORONA);
    float reach = (0.40 + (2.0 * wing * wing) + (0.70 * helmet)) * scale;
    // Fine radial streamers: noise round the sun that changes only slowly along each ray.
    float fine = 0.55 * Noise3(float3(u * 13.0, (r * 0.35) + drift));
    fine += 0.30 * Noise3(float3((u * 34.0) + 5.0, (r * 0.55) + (drift * 1.6)));
    fine += 0.15 * ((detail > 0.5) ? Noise3(float3((u * 88.0) + 9.0, (r * 0.9) + (drift * 2.2))) : 0.5);
    float rays = smoothstep(0.30, 0.80, fine);
    rays *= rays;

    // Light falls off steeply from the edge, slower along the streamers, and is gone by about
    // four radii out (CoronaExtent, where the effect stops drawing it).
    float tip = smoothstep(reach * 1.5, reach * 0.2, out_r) * smoothstep(CoronaExtent() - 1.0, 0.4 + (1.5 * scale), out_r);
    float outer = exp(-out_r / (0.18 + (0.40 * reach))) * (0.15 + (0.85 * rays)) * tip * (0.70 + (0.45 * wing) + (0.30 * helmet));
    float inner = exp(-out_r / 0.10) * (0.70 + (0.30 * rays));
    float3 light = CORONA_COLOUR * ((0.48 * outer) + (0.55 * inner)) * CORONA;

    // The chromosphere: a thin pink rim just outside the moon's edge, a little thicker where the
    // moon sits off the sun's centre. It is kept at least a pixel wide so it does not break up.
    float2 off = float2(-0.6, -0.8);
    float side = saturate(0.5 + (0.5 * dot(u, off)));
    float rim_w = max(radius * (0.006 + (0.020 * side * side)), pixel * 0.8);
    float rim = exp(-(out_r * radius) / rim_w);
    // Prominences: small flame-like tongues standing on the rim here and there.
    float tongue = smoothstep(0.68, 0.86, Noise3(float3((u * 6.5) + 31.0, 4.2)));
    float flame = 0.55 + (0.45 * Noise3(float3((u * 60.0) + 11.0, (r * 40.0) + drift)));
    float height = radius * 0.17 * tongue * flame;
    float prom = tongue * Fill((out_r * radius) - height, pixel) * (0.6 + (0.4 * exp(-(out_r * radius) / max(height * 0.6, pixel))));
    float3 pink = float3(1.00, 0.24, 0.42);
    light += pink * max(rim * (0.70 + (0.40 * side)), prom * 0.90);
    return light;
}
