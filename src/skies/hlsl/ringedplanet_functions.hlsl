// Ringed Planet: dusk on a rocky moon. A huge banded gas giant hangs low over a horizon of rock
// spires and mesas, lit from the side by a small blue-white sun, its rings a thin ellipse that
// passes in front of it on one side and behind it on the other. Two small moons, steady stars,
// and a dark rocky plain below. Only the planet's cloud bands move, sliding a little to and fro
// with the clock, which looks right whichever way the clock runs.

static const float TAU = 6.2831853;
static const float PI = 3.14159265;

float Hash1(float x) { return frac(sin(x * 127.1) * 43758.5453); }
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

// Smooth noise in three dimensions, 0 to 1, so it wraps round a sphere without a seam.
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
float Fbm3(float3 p, int octaves)
{
    float sum = 0.0;
    float weight = 0.5;
    float total = 0.0;
    for (int octave = 0; octave < octaves; octave++)
    {
        sum += weight * Noise3(p);
        total += weight;
        p = (p * 2.03) + 19.19;
        weight *= 0.5;
    }
    return sum / total;
}

// Smooth noise along a line that repeats every `period` (a whole number), so it closes up round
// the horizon without a seam; `seed` picks a different line.
float NoiseLoop(float x, float period, float seed)
{
    float i = floor(x);
    float f = frac(x);
    f = f * f * (3.0 - (2.0 * f));
    return lerp(Hash1(fmod(i, period) + seed), Hash1(fmod(i + 1.0, period) + seed), f);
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

// The game's sun bearing round the horizon, so shadows in the game lean the same way as this
// sun; toward the south-west if the game gives no sun.
float SunBearing()
{
    float3 lamp = -G[16].xyz;
    return (dot(lamp.xz, lamp.xz) > 1e-6) ? atan2(lamp.z, lamp.x) : 0.6;
}

// The direction at `bearing` round the horizon and `rise` up from it, in radians.
float3 Toward(float bearing, float rise)
{
    return float3(cos(bearing) * cos(rise), sin(rise), sin(bearing) * cos(rise));
}

// One layer of stars, as on the Shooting Stars sky but held steady. The sky is cut into rings
// `band` radians high, each cut into as many cells as fit round it, and a share `chance` of the
// cells hold a star. Each is drawn about a pixel across so none sparkles as the view turns.
float3 Stars(float phi, float e, float pixel, float band, float chance, float bright, float layer)
{
    float row = floor(e / band);
    float ring = (row + 0.5) * band;
    float slots = max(1.0, floor((TAU * cos(clamp(ring, -1.55, 1.55))) / band));
    float slot_width = TAU / slots;
    float at = (phi + PI) / slot_width;
    float3 id = float3(fmod(floor(at), slots), row, layer * 37.0);
    float2 local = float2(frac(at), frac(e / band));
    float2 extent = float2(slot_width * max(cos(e), 0.02), band);
    float2 centre = 0.3 + (0.4 * float2(Hash3(id), Hash3(id + 7.1)));
    float r = length((local - centre) * extent);
    float size = Hash3(id + 3.3);
    float core = exp(-(r * r) / (pixel * pixel));
    float glow = pow(size, 8.0) * 0.25 * exp(-r / (pixel * 2.0)) * saturate(1.0 - (r / (0.30 * min(extent.x, extent.y))));
    float light = ((0.10 + (0.90 * pow(size, 5.0))) * core) + glow;
    float t = Hash3(id + 12.7);
    float3 tint = (t < 0.15) ? float3(1.00, 0.84, 0.66) : ((t < 0.45) ? float3(0.74, 0.86, 1.00) : float3(0.93, 0.96, 1.00));
    return step(Hash3(id + 21.3), chance) * light * bright * tint;
}

// How much of the interval `a` to `b` a pixel `w` wide at `r` covers: a band with its edges
// smoothed exactly, which fades to its average where the rings are seen edge on.
float Band(float r, float a, float b, float w)
{
    return saturate((min(r + (0.5 * w), b) - max(r - (0.5 * w), a)) / w);
}

// How much light the rings stop at `r` planet radii from the centre, a pixel `w` wide: a faint
// inner ring, a broad bright one, a dark gap, an outer ring with a thin gap near its edge, and
// fine ringlets that fade out once a pixel spans several of them.
float RingOpacity(float r, float w)
{
    float o = 0.22 * Band(r, 1.24, 1.50, w);
    o += 0.92 * Band(r, 1.50, 1.92, w);
    o += 0.70 * Band(r, 2.01, 2.19, w);
    o += 0.50 * Band(r, 2.215, 2.27, w);
    float fine = NoiseLoop(r * 90.0, 1000.0, 3.0);
    return o * (1.0 - (0.35 * fine * saturate(1.0 - (w * 30.0))));
}

// The colour of the cloud tops at `p`, a point on the unit sphere in the planet's frame with
// `axis` its pole, before light and shade: pale zones and darker belts with turbulent edges, and
// one great oval storm on the lit side. Neighbouring bands slide opposite ways by up to `drift`,
// as the jets on a gas giant do.
float3 CloudTops(float3 p, float3 axis, float drift, int octaves)
{
    float lat = dot(p, axis);
    float a = drift * sin((lat * 13.0) + 0.7);
    p = (p * cos(a)) + (cross(axis, p) * sin(a)) + (axis * lat * (1.0 - cos(a)));
    // The storm: an oval longer than it is tall, the clouds round it wound into a spiral.
    float3 eye = normalize(float3(-0.42, 0.16, 0.89));
    float3 off = p - eye;
    float tall = dot(off, axis);
    float oval = sqrt(((dot(off, off) - (tall * tall)) / (0.14 * 0.14)) + ((tall * tall) / (0.07 * 0.07)));
    float wind = 2.6 * exp(-oval * oval * 0.7);
    p = (p * cos(wind)) + (cross(eye, p) * sin(wind)) + (eye * dot(eye, p) * (1.0 - cos(wind)));
    // The noise is squeezed along the pole so its swirls stretch out along the bands.
    float3 s = p + (axis * lat * 2.5);
    float warp = Fbm3(s * 2.3, octaves);
    float swirl = Fbm3((s * 5.5) + (warp * 3.5), octaves);
    float t = (lat * 8.0) + (1.1 * (warp - 0.5)) + (0.45 * (swirl - 0.5)) + 0.3;
    float k = floor(t);
    // Every other band a pale zone; each a little different in tone.
    float zone = ((fmod(abs(k), 2.0) < 0.5) ? 0.70 : 0.12) + (0.30 * Hash1(k + 3.0));
    float next = ((fmod(abs(k + 1.0), 2.0) < 0.5) ? 0.70 : 0.12) + (0.30 * Hash1(k + 4.0));
    float band = lerp(zone, next, smoothstep(0.75, 0.97, frac(t)));
    float3 dark = PLANET_COLOUR * float3(0.58, 0.40, 0.28);
    float3 light = lerp(PLANET_COLOUR, float3(1.0, 0.95, 0.86), 0.45);
    float3 colour = lerp(dark, light, band);
    colour *= 0.78 + (0.44 * swirl);
    float storm = 1.0 - smoothstep(0.75, 1.05, oval);
    colour = lerp(colour, PLANET_COLOUR * float3(0.95, 0.70, 0.55) * (0.75 + (0.5 * swirl)), storm * 0.7);
    colour = lerp(colour, light, (smoothstep(0.75, 0.95, oval) - smoothstep(0.95, 1.25, oval)) * 0.5);
    // Greyer, darker poles.
    float pole = smoothstep(0.62, 0.95, abs(lat));
    return lerp(colour, dot(colour, float3(0.3, 0.5, 0.2)) * float3(0.70, 0.70, 0.74), pole * 0.6);
}

// The height of the horizon at bearing `phi`, in radians of elevation: far mesas with flat tops
// on steep cliffs. Whole numbers of waves round the horizon, so there is no seam.
float Mesas(float phi)
{
    float around = frac((phi + PI) / TAU);
    float big = smoothstep(0.535, 0.565, NoiseLoop(around * 17.0, 17.0, 1.0));
    float step2 = smoothstep(0.57, 0.60, NoiseLoop(around * 41.0, 41.0, 5.0));
    float rough = NoiseLoop(around * 160.0, 160.0, 9.0);
    return 0.008 + (0.045 * big) + (0.022 * big * step2) + (0.006 * rough);
}

// One rock to a cell round the horizon, `cells` of them, at `phi`, `e`: a spire tapering to a
// point or a butte with a flat top on sheer sides, or nothing. Returns the elevation it reaches.
float Spire(float phi, float e, float cells, float seed)
{
    float at = frac((phi + PI) / TAU) * cells;
    float place = fmod(floor(at), cells) + seed;
    float x = (frac(at) - 0.5) * (TAU / cells);
    float h = 0.035 + (0.11 * Hash1(place + 3.1));
    float w = (0.24 + (0.16 * Hash1(place + 5.3))) * (TAU / cells) * 0.5;
    float lean = 0.25 * (Hash1(place + 7.9) - 0.5);
    float u = abs(x - (lean * e) - ((Hash1(place + 2.2) - 0.5) * 0.2 * (TAU / cells))) / w;
    float spire = h * pow(saturate(1.0 - u), 1.5);
    // A butte: a flat cap on sheer cliffs above a slope of fallen rock.
    float ub = u * 0.7;
    float butte = h * 0.6 * max(saturate((0.55 - ub) * 14.0) * (1.0 - (0.15 * ub)), 0.55 * saturate(1.0 - ub));
    float tall = (Hash1(place + 11.7) < 0.6) ? spire : butte;
    // Broken up so the edges read as rock: notches and shoulders, and a fine grain.
    tall *= 1.0 + (0.22 * (NoiseLoop((x * 90.0) + 500.0, 1000.0, place) - 0.5)) + (0.08 * (NoiseLoop((x * 320.0) + 500.0, 1000.0, place + 1.0) - 0.5));
    return tall * step(Hash1(place + 9.7), 0.70);
}

// The near rocks at `phi`, `e`: a low jagged ridge with spires and buttes standing on it.
// Returns the elevation the rock reaches here, so it covers the point where `e` is below it.
float Rocks(float phi, float e)
{
    float around = frac((phi + PI) / TAU);
    float ridge = 0.0;
    float amp = 0.5;
    float period = 23.0;
    for (int k = 0; k < 3; k++)
    {
        // Folded noise gives sharp crests rather than round hills.
        ridge += amp * (1.0 - abs((2.0 * NoiseLoop(around * period, period, k)) - 1.0));
        amp *= 0.5;
        period *= 3.0;
    }
    float height = 0.005 + (0.024 * ridge * ridge);
    return max(height, max(Spire(phi, e, 60.0, 0.0), Spire(phi, e, 37.0, 50.0) * 0.7));
}

// A small moon at `at`, `size` radians across its radius, lit from `sun`: a rocky ball with a
// few darker patches. Returns its colour and how much of the point it covers.
float4 Moon(float3 n, float3 at, float size, float3 sun, float pixel, float3 rock, float seed)
{
    float3 mx = normalize(float3(-at.z, 0.0, at.x));
    float3 my = cross(mx, at);
    float2 q = float2(dot(n, mx), dot(n, my)) / max(dot(n, at), 0.5);
    float cover = Fill(length(q) - size, pixel) * step(0.5, dot(n, at));
    float2 m = q / size;
    float3 p = float3(m, sqrt(saturate(1.0 - dot(m, m))));
    float3 sl = float3(dot(sun, mx), dot(sun, my), -dot(sun, at));
    float light = smoothstep(-0.04, 0.25, dot(p, sl)) * saturate(dot(p, sl) + 0.15);
    float patches = smoothstep(0.45, 0.75, Noise2((m * 2.5) + seed)) * 0.35;
    float3 colour = rock * (1.0 - patches) * ((light * (0.55 + (0.45 * p.z))) + 0.03);
    return float4(colour, cover);
}
