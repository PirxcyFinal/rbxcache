// Volcano: night, and a great volcano erupting on the horizon. Its crater glows, lava fountains
// spurt from it and rivers of lava run down its flanks; a plume of ash towers out of it and
// spreads into a cloud over the whole sky, lit red from beneath near the volcano and dark away
// from it. Embers rise and drift, flakes of ash fall, and now and then lightning flickers inside
// the plume. Dark rocky ridges ring the rest of the horizon over cracked, faintly glowing ground.
// Everything is fixed in the sky and only sways, flickers and drifts to and fro, which looks
// right whichever way the sky clock runs.

static const float TAU = 6.2831853;
static const float PI = 3.14159265;

// The volcano's shape, in radians: the elevation of its crater rim, the crater's half width and
// the half width of its base on the horizon.
static const float SUMMIT = 0.27;
static const float CRATER = 0.045;
static const float FLANK = 0.95;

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

// Smooth noise in three dimensions, 0 to 1, so it lies round the horizon without a seam.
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

// Smooth noise along a line that repeats every `period` (a whole number), so it closes up round
// the horizon without a seam.
float NoiseLoop(float x, float period)
{
    float i = floor(x);
    float f = frac(x);
    f = f * f * (3.0 - (2.0 * f));
    return lerp(Hash1(fmod(i, period)), Hash1(fmod(i + 1.0, period)), f);
}

// Folded noise round the horizon, `around` 0 to 1 the whole way round, `period` bumps to the
// first layer: sharp crests rather than round hills, 0 to 1.
float Crags(float around, float period, float seed)
{
    float sum = 0.0;
    float weight = 0.5;
    for (int octave = 0; octave < 4; octave++)
    {
        sum += weight * (1.0 - abs((2.0 * NoiseLoop((around * period) + (seed * period), period)) - 1.0));
        period *= 2.0;
        weight *= 0.5;
    }
    return sum;
}

// How far `p` is from the nearest crack in a crust broken into plates, one plate to a cell: the
// gap between the nearest plate's middle and the next nearest, which is nought along the crack.
float CrackDistance(float2 p)
{
    float2 cell = floor(p);
    float first = 8.0;
    float second = 8.0;
    [unroll]
    for (int k = 0; k < 9; k++)
    {
        float2 o = float2((k % 3) - 1, (k / 3) - 1);
        float2 c = cell + o;
        float h = Hash2(c);
        float2 at = o + float2(h, frac(h * 61.7)) - frac(p);
        float d = dot(at, at);
        second = (d < first) ? first : min(second, d);
        first = min(first, d);
    }
    return sqrt(second) - sqrt(first);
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

// The volcano's bearing: opposite the game's own sun, so the eruption is what lights that side of
// the sky, or a fixed bearing if the game gives no sun.
float VolcanoBearing()
{
    float3 lamp = -G[16].xyz;
    return (dot(lamp.xz, lamp.xz) > 1e-6) ? (atan2(lamp.z, lamp.x) + PI) : 3.74;
}

// The elevation of the volcano's outline `x` radians to the side of its summit: a steep cone whose
// slopes flatten out toward its foot, rough on its shoulders, the crater's far rim standing a
// little proud across the top.
float ConeTop(float x)
{
    float a = abs(x);
    float t = saturate((a - CRATER) / (FLANK - CRATER));
    float h = SUMMIT * pow(1.0 - t, 2.2);
    float rough = (0.010 * (Noise2(float2(x * 30.0, 1.3)) - 0.5)) + (0.004 * (Noise2(float2(x * 130.0, 5.7)) - 0.5));
    h += rough * (1.0 - t) * saturate((a / CRATER) - 0.8);
    float rim = saturate(1.0 - ((x * x) / (CRATER * CRATER)));
    return h + (0.004 * rim) + (0.002 * (Noise2(float2(x * 300.0, 2.2)) - 0.5) * rim);
}

// The lava rivers running down the volcano's flanks, at `x` across and `down` radians below the
// summit. Returns how bright the lava is in .x (0 to about 1.3), how hot, 1 at the crater, in .y,
// and a tight glow on the rock beside it in .z.
float3 Rivers(float x, float down, float pixel, float sway)
{
    float best = 0.0;
    float heat = 0.0;
    float glow = 0.0;
    [unroll]
    for (int r = 0; r < 5; r++)
    {
        float side = ((r & 1) == 0) ? -1.0 : 1.0;
        float seed = (r * 7.31) + 1.7;
        // Each leaves the crater at its own place and bends out down the slope, wandering a little.
        float x0 = side * CRATER * (0.25 + (0.65 * Hash1(seed)));
        float spread = side * (0.15 + (1.05 * Hash1(seed + 3.1)));
        float path = x0 + (spread * down * (1.0 + (2.5 * down)));
        path += 0.010 * (Noise2(float2(down * 28.0, seed)) - 0.5) + (0.003 * (Noise2(float2(down * 110.0, seed + 9.0)) - 0.5));
        float reach = 0.05 + (0.10 * Hash1(seed + 5.3));
        float along = down / reach;
        // Narrow where it leaves the crater, wider as it slows and spreads near its end.
        float width = 0.0009 + (0.0030 * along);
        float gap = abs(x - path) - width;
        float length_ = (1.0 - smoothstep(0.65, 1.0, along)) * step(0.0, down);
        float shape = Fill(gap, pixel) * length_;
        glow = max(glow, exp(-max(gap, 0.0) / 0.0025) * length_ * (1.0 - (0.6 * along)));
        // Crust drifting on the flow: darker patches that slide down as the clock rises and back as
        // it falls, so it reads as moving lava without running away.
        float flow = Noise2(float2((x - path) * 260.0, ((down * 140.0) - (2.0 * sin(sway + seed))) / (1.0 + along)));
        float bright = shape * lerp(0.45, 1.25, smoothstep(0.25, 0.75, flow)) * (1.0 - (0.5 * along));
        heat = (bright > best) ? exp(-along * 2.0) : heat;
        best = max(best, bright);
    }
    return float3(best, heat, glow);
}

// The lava fountains over the crater, at `x` across and elevation `e`: a few jets that spurt
// higher and lower with the clock, breaking into spray at their tops. Returns their brightness.
float Fountains(float x, float e, float pixel, float sway)
{
    float jets = 0.0;
    [unroll]
    for (int j = 0; j < 5; j++)
    {
        float seed = (j * 3.31) + 0.7;
        float xj = (Hash1(seed) - 0.5) * CRATER * 1.1;
        float height = (0.028 + (0.040 * Hash1(seed + 1.1))) * (0.60 + (0.40 * sin((sway * (1.5 + (1.5 * Hash1(seed + 2.2)))) + (j * 2.1))));
        float lean = (j - 2.0) * 0.28 * (0.6 + (0.8 * Hash1(seed + 5.5)));
        float rise = e - (SUMMIT - 0.004);
        float t = rise / height;
        float width = lerp(0.0042, 0.0010, saturate(t));
        float jet = Fill(abs(x - xj - (lean * rise)) - width, pixel) * step(0.0, t) * (1.0 - smoothstep(0.45, 1.0, t));
        // Broken up into clots of spray toward the top.
        jet *= lerp(1.0, smoothstep(0.35, 0.70, Noise2(float2(x * 900.0, (e * 500.0) - (sway * 1.5)) + seed)), saturate(t * 1.5));
        jets = max(jets, jet);
    }
    return jets;
}

// The ash plume at `x` across the volcano's line and `y` radians up from its crater. Returns the
// plume's own colour in .rgb, lit from beneath by the lava, and how much of the point it covers in .a.
float4 Plume(float x, float y, float clock, float burn, int fine)
{
    float up = max(y, 0.0);
    // It leans away on the wind as it rises and swells out into the cloud.
    float centre = (0.10 * up * up) - (0.02 * up);
    float half_ = (CRATER * 0.8) + (0.36 * up) + (0.60 * up * up);
    float edge = 1.0 - (abs(x - centre) / half_);
    float4 result = float4(0.0, 0.0, 0.0, 0.0);
    // Well outside it the billows cannot reach: skip the noise there.
    [branch]
    if ((edge > -0.62) && (up < 0.85))
    {
        // The billows grow as it rises, and boil in place with the clock rather than climbing,
        // which would run backwards half the time. The big ones boil; the fine detail on them
        // only shifts a little.
        float scale = 0.022 + (0.20 * up);
        float3 q = float3((x - centre) / scale, log(scale) / 0.20, 1.3 * Ease(clock));
        float big = Noise3(q);
        float billow = (0.5 * big) + (0.25 * Noise3((q * 2.03) + 19.19));
        float2 p = (q.xy * 4.12) + 7.3 + (0.6 * q.z);
        float weight = 0.125;
        [unroll]
        for (int octave = 0; octave < fine; octave++)
        {
            billow += weight * Noise2(p);
            p = (p * 2.03) + 19.19;
            weight *= 0.5;
        }
        billow += weight;
        float cover = smoothstep(0.0, 0.16, edge + 0.05 + (1.5 * (billow - 0.5))) * smoothstep(-0.004, 0.012, y);
        cover *= 1.0 - smoothstep(0.25, 0.72, up + (0.25 * (billow - 0.5)));
        // Each billow is lit from beneath, so it is brighter where the ash below it thins: compare
        // the big billows here with those a little lower down.
        float below = Noise3(q - float3(0.0, 0.35, 0.0));
        float shade = saturate(0.5 + (1.4 * (big - below)) + (1.2 * (billow - (0.5 * big) - 0.25)));
        float3 colour = ASH_COLOUR * (0.55 + (0.80 * shade));
        // The lava lights its foot strongly and the undersides of its billows all the way up,
        // fading as it climbs.
        float heat = (exp(-up / 0.07) * (0.25 + (0.60 * shade))) + (0.50 * exp(-up / 0.40) * shade);
        colour += LAVA_COLOUR * heat * burn * 0.65;
        result = float4(colour, cover);
    }
    return result;
}

// A bolt of lightning `k` inside the plume, on its own short stretch of the clock: it flickers
// once or twice as the clock passes through and is gone. Only a thin line and a little light on
// the ash round it, never a flash of the whole sky. `cover` is the plume there.
float3 Lightning(float x, float y, float pixel, float clock, float k, float cover)
{
    float c0 = 0.68 + (0.16 * k);
    float s = (clock - c0) / 0.06;
    float3 light = float3(0.0, 0.0, 0.0);
    [branch]
    if ((s > 0.0) && (s < 1.0))
    {
        float flash = smoothstep(0.0, 0.08, s) * (1.0 - smoothstep(0.25, 0.9, s)) * (0.55 + (0.45 * cos(s * 30.0)));
        float y0 = 0.06 + (0.10 * Hash1(k + 4.2));
        float x0 = ((Hash1(k + 1.7) - 0.5) * 0.05) + (0.10 * y0 * y0);
        float len = 0.045 + (0.035 * Hash1(k + 8.1));
        float t = (y - y0) / len;
        // Straight runs between sharp kinks; the distance is taken square to each run, so steep
        // runs keep their width.
        float seg = t * 7.0;
        float kink0 = Hash1(floor(seg) + (k * 17.0)) - 0.5;
        float kink1 = Hash1(floor(seg) + 1.0 + (k * 17.0)) - 0.5;
        float path = x0 + (0.016 * lerp(kink0, kink1, frac(seg)));
        float slope = 0.016 * (kink1 - kink0) * 7.0 / len;
        float d = (abs(x - path) / sqrt(1.0 + (slope * slope))) + (max(abs(t - 0.5) - 0.5, 0.0) * len);
        float bolt = exp(-(d * d) / (pixel * pixel * 0.6));
        float glow = 0.35 * exp(-length(float2(x - x0, (t - 0.5) * len)) / 0.025) * cover;
        light = ((float3(0.85, 0.82, 1.0) * bolt) + (float3(0.55, 0.45, 0.60) * glow)) * flash;
    }
    return light;
}

// One sheet of embers rising. The sky is cut into rings of elevation `band` radians tall, each
// into as many cells as fit round it. The sheet rises `rise` radians as the clock rises and sinks
// back as it falls, and each ember sways, flickers and in time fades out as another fades in
// elsewhere, so the travel any one is seen to make is short. There are many more round the
// volcano, at bearing offset 0. Returns the embers' light.
float3 Embers(float phi, float e, float pixel, float clock, float bearing, float sheet, float band, float rise, float size, float far_chance)
{
    float field = e - (rise * Ease(clock));
    float row = floor(field / band);
    float ring = (row + 0.5) * band;
    float slots = max(1.0, floor((TAU * cos(clamp(ring, -1.55, 1.55))) / band));
    float slot_width = TAU / slots;
    float at = (phi + PI) / slot_width;
    float3 id = float3(fmod(floor(at), slots), row, sheet * 91.0);
    float2 local = float2(frac(at), frac(field / band));
    float2 extent = float2(slot_width * max(cos(e), 0.02), band);
    // How crowded this cell is: thick in a column over the crater, thinning away from it.
    float cell_phi = ((floor(at) + 0.5) * slot_width) - PI - bearing;
    cell_phi -= TAU * round(cell_phi / TAU);
    float cell_e = ring + (rise * Ease(clock));
    float column = exp(-abs(cell_phi) / (0.06 + (0.30 * saturate(cell_e - SUMMIT)))) * smoothstep(SUMMIT - 0.05, SUMMIT + 0.02, cell_e);
    column *= exp(-max(cell_e - SUMMIT, 0.0) / 0.35);
    // Fewer overhead, where the rings crowd together.
    float chance = 2.0 * EMBERS * ((far_chance * (1.0 - (0.7 * smoothstep(0.6, 1.3, cell_e)))) + (0.18 * column));
    float drive = (1.5 * Ease(clock) * (0.6 + Hash3(id))) + Hash3(id + 0.37);
    float3 light = float3(0.0, 0.0, 0.0);
    [unroll]
    for (int turn = 0; turn < 2; turn++)
    {
        // Two generations half a beat apart, each easing in and straight back out as the other
        // does the opposite, so the embers never all come or go together and never pulse.
        float beat = drive + (turn * 0.5);
        float3 showing = id + float3(floor(beat) * 13.7, turn * 3.1, 1.0);
        // Most cells are empty: settle that first and skip the rest of the work.
        [branch]
        if (Hash3(showing + 8.4) >= chance)
        {
            continue;
        }
        float age = frac(beat);
        float fade = smoothstep(0.0, 0.5, age) * (1.0 - smoothstep(0.5, 1.0, age));
        float2 centre = 0.2 + (0.6 * float2(Hash3(showing + 2.2), Hash3(showing + 5.1)));
        centre.x += 0.12 * sin((beat * 4.0) + (Hash3(showing + 1.9) * TAU));
        float2 d = (local - centre) * extent;
        // Drawn about a pixel across at least, a little drawn out upward along its climb.
        float r2 = (d.x * d.x) + (d.y * d.y * lerp(1.0, 0.45, cos(e)));
        float s = max(size * (0.6 + (0.8 * Hash3(showing + 6.6))), pixel * 0.9);
        float spark = exp(-r2 / (s * s)) * fade;
        float flicker = 0.65 + (0.35 * sin((beat * 23.0) + (Hash3(showing + 4.4) * TAU)));
        float hot = Hash3(showing + 7.7);
        float3 colour = lerp(LAVA_COLOUR, float3(1.0, 0.78, 0.40), hot * hot);
        light += colour * spark * flicker * (0.5 + (0.5 * hot));
    }
    return light;
}

// One sheet of ash flakes falling, cut into cells the same way. The sheet glides `glide` radians
// down as the clock rises and back up as it falls, each flake swaying and tumbling as it goes.
// Returns how much of the point a flake covers.
float Ash(float phi, float e, float pixel, float clock, float sheet, float band, float glide, float size)
{
    float field = e + (glide * Ease(clock));
    float row = floor(field / band);
    float ring = (row + 0.5) * band;
    float slots = max(1.0, floor((TAU * cos(clamp(ring, -1.55, 1.55))) / band));
    float slot_width = TAU / slots;
    float at = (phi + PI) / slot_width;
    float3 id = float3(fmod(floor(at), slots), row, sheet * 53.0);
    float2 local = float2(frac(at), frac(field / band));
    float2 extent = float2(slot_width * max(cos(e), 0.02), band);
    float drive = (1.2 * Ease(clock) * (0.6 + Hash3(id))) + Hash3(id + 0.37);
    float cover = 0.0;
    [unroll]
    for (int turn = 0; turn < 2; turn++)
    {
        float beat = drive + (turn * 0.5);
        float3 showing = id + float3(floor(beat) * 13.7, turn * 3.1, 1.0);
        [branch]
        if (Hash3(showing + 8.4) >= 0.24 * ASH)
        {
            continue;
        }
        float age = frac(beat);
        float fade = smoothstep(0.0, 0.5, age) * (1.0 - smoothstep(0.5, 1.0, age));
        float2 centre = 0.25 + (0.5 * float2(Hash3(showing + 2.2), Hash3(showing + 5.1)));
        float rock = (beat * 3.0) + (Hash3(showing + 1.9) * TAU);
        centre.x += 0.15 * sin(rock);
        float2 d = (local - centre) * extent;
        // A ragged flake, turning over: seen edge on it is thinner.
        float s = max(size * (0.6 + (0.8 * Hash3(showing + 6.6))), pixel * 1.1);
        float tilt = (Hash3(showing + 4.4) * TAU) + (0.8 * cos(rock));
        float2 r = float2((d.x * cos(tilt)) + (d.y * sin(tilt)), (-d.x * sin(tilt)) + (d.y * cos(tilt)));
        r.x /= 0.35 + (0.65 * abs(cos((rock * 0.5) + Hash3(showing + 8.8))));
        float body = length(r) - s;
        float show = Fill(body, pixel * 1.2) * fade;
        cover = max(cover, show);
    }
    return cover;
}
