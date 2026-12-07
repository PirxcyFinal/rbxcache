// Hot Air Balloons: sunrise over rolling country. The sun has just cleared the hills on the game
// sun's bearing, the sky a soft pastel from the horizon up with thin high cloud lit pink, layer on
// layer of hills fading into the distance with mist lying in the valleys between them, and a
// festival of balloons in the air at three distances, striped and panelled, lit on the side toward
// the sun. They bob gently, and now and then one fires its burner, each on its own stretch of the
// clock, so it looks right whichever way the clock is running.

static const float TAU = 6.2831853;
static const float PI = 3.14159265;

// The low sun's light, warm.
static const float3 SUN_LIGHT = float3(0.95, 0.74, 0.54);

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

// Smooth noise along a loop `period` long (x from 0 up), so the hills meet themselves again
// behind you with no seam; `seed` gives each use its own.
float NoiseLoop(float x, float period, float seed)
{
    float i = floor(x);
    float f = frac(x);
    f = f * f * (3.0 - (2.0 * f));
    return lerp(Hash1(fmod(i, period) + seed), Hash1(fmod(i + 1.0, period) + seed), f);
}

// Layers of noise, 0 to 1, for the high cloud.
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
    return sum / (1.0 - weight);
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

// How much of a thin shape covers a point, `half_` its half width: drawn at least a pixel wide but
// fainter, so it does not sparkle as the view turns.
float Thin(float d, float half_, float px)
{
    float grow = max(0.0, (0.6 * px) - half_);
    return Fill(d - grow, px) * (half_ / (half_ + grow));
}

// Where the sun is: just over the hills, on the bearing of the game's own sun so the shadows in
// the game lean the right way, or on a fixed bearing if the game gives none.
float3 SunDirection()
{
    float3 lamp = -G[16].xyz;
    float bearing = (dot(lamp.xz, lamp.xz) > 1e-6) ? atan2(lamp.z, lamp.x) : 0.6;
    float rise = 0.087;   // about five degrees
    return float3(cos(bearing) * cos(rise), sin(rise), sin(bearing) * cos(rise));
}

// The colour of the open sky in direction `d`, `toward` how far round it faces the sun (1 toward,
// -1 away): the horizon colour warmest under the sun, rosier away from it, up to the colour
// overhead, a faint pink band of dawn opposite the sun, and a small glow round the sun itself.
float3 SkyColour(float3 d, float3 sun, float toward)
{
    float up = saturate(d.y);
    float facing = 0.5 + (0.5 * toward);
    float3 rose = lerp(HORIZON_COLOUR, HIGH_COLOUR, 0.30) * float3(1.04, 0.90, 0.98);
    float3 low = lerp(rose, HORIZON_COLOUR, facing * facing);
    float3 sky = lerp(low, HIGH_COLOUR, pow(smoothstep(0.0, 0.80, up), 0.75));
    float band = (up - 0.15) / 0.09;
    sky += float3(0.09, 0.02, 0.05) * (1.0 - facing) * exp(-band * band);
    float angle = acos(clamp(dot(d, sun), -1.0, 1.0));
    sky += float3(0.12, 0.07, 0.03) * exp(-angle / 0.35);
    sky += float3(0.18, 0.14, 0.08) * exp(-angle / 0.06);
    return sky * 0.94;
}

// The height of hill layer `k` (0 farthest, 5 nearest) round the horizon, in radians of
// elevation: smooth noise of two sizes round the loop, lower toward the sun (`valley`) so the sun
// comes up over a gap in the hills. The view is from high ground, so the nearer layers lie lower,
// the nearest well below the horizon.
static const float HILL_BASE[6] = { 0.040, 0.022, 0.006, -0.016, -0.050, -0.110 };
static const float HILL_RISE[6] = { 0.050, 0.055, 0.060, 0.065, 0.075, 0.090 };
static const float HILL_PERIOD[6] = { 23.0, 17.0, 12.0, 9.0, 6.0, 4.0 };
// How much of the morning air lies in front of each layer.
static const float FADE[6] = { 0.70, 0.56, 0.42, 0.29, 0.17, 0.06 };
// The flat top of the mist pooled in the valleys in front of each layer, just over the dips of the
// next layer nearer.
static const float MIST_TOP[6] = { 0.030, 0.014, -0.004, -0.036, -0.090, -1.0 };
float HillHeight(float around, int k, float valley)
{
    float period = HILL_PERIOD[k];
    float a = NoiseLoop(around * period, period, k * 11.3);
    float b = NoiseLoop(around * period * 3.0, period * 3.0, (k * 11.3) + 5.1);
    return HILL_BASE[k] + (HILL_RISE[k] * ((0.72 * a) + (0.28 * b)) * valley);
}

// Trees along a ridge, round crowns `size` radians across, standing in clumps: how much of the
// point they cover, `ridge` the height of the hill under them.
float Trees(float around, float e, float ridge, float size, float pixel, float seed)
{
    float count = floor(TAU / (size * 9.0)) * 9.0;
    float x = around * count;
    float cell = floor(x);
    float clump = NoiseLoop(x / 9.0, floor(count / 9.0), seed);
    float h = Hash1(fmod(cell, count) + seed + 0.37);
    float r = size * 0.5 * (0.55 + (0.4 * Hash1(fmod(cell, count) + seed + 0.71)));
    float2 d = float2((frac(x) - 0.5) * size, e - (ridge + (r * 0.45)));
    float crown = length(d) - r;
    return Fill(crown, pixel) * step(h, smoothstep(0.50, 0.72, clump)) * saturate((r / pixel) - 0.4);
}

// The mist in front of hill layer `k`: lying in the valley at its foot, so the lower slopes fade
// into it, and pooled flat in the dips of the next layer nearer, its top a little ragged and
// drifting to and fro with the clock. `below` is how far the point is under the layer's ridge.
// Returns how much it hides.
float Mist(float around, float e, float below, int k, float sway)
{
    float strength = saturate(0.55 * MIST);
    float foot = smoothstep(0.004, 0.030 + (0.010 * MIST), below) * (1.0 - smoothstep(0.06, 0.14, below));
    float drift = 4.0 + (1.5 * sin((sway * 0.5) + k));
    float wisp = NoiseLoop((around * 90.0) + drift, 90.0, (k * 7.7) + 3.0) - 0.5;
    float top = MIST_TOP[k] + (0.007 * MIST) + (0.004 * wisp);
    float pool = smoothstep(top + 0.002, top - 0.006 - (0.010 * MIST), e);
    return strength * max(0.75 * foot, pool);
}

// Soft patches of lighter and darker grass on the slope at your feet, on the ground seen from
// above so there is no seam; they fade out toward the horizon, where they would only shimmer.
float Meadow(float3 n, float pixel)
{
    float down = max(-n.y, 0.03);
    float2 q = (n.xz / down) * 1.5;
    float patch = (0.6 * Noise2(q)) + (0.4 * Noise2((q * 2.7) + 5.0));
    float span = (pixel * 4.0) / (down * down);
    float seen = saturate((0.5 / span) - 0.5) * smoothstep(0.0, -0.06, n.y);
    return lerp(1.0, lerp(0.86, 1.12, patch), seen);
}

// The fabrics the balloons are sewn from.
static const float3 FABRIC[9] = {
    float3(0.84, 0.17, 0.15),   // red
    float3(0.97, 0.75, 0.22),   // yellow
    float3(0.18, 0.36, 0.78),   // blue
    float3(0.93, 0.91, 0.86),   // white
    float3(0.95, 0.49, 0.14),   // orange
    float3(0.20, 0.58, 0.36),   // green
    float3(0.50, 0.27, 0.66),   // purple
    float3(0.13, 0.58, 0.64),   // teal
    float3(0.92, 0.44, 0.60)    // pink
};

float3 Fabric(float k)
{
    return FABRIC[(int)fmod(k, 9.0)];
}

// The pattern on a balloon at `g`, counted in gores round it, and height `v` (0 at the mouth, 1 at
// the crown): one of five designs, each balloon in three colours of its own.
float3 Pattern(float g, float v, float3 id)
{
    float first = floor(Hash3(id + 41.3) * 9.0);
    float3 a = Fabric(first);
    float3 b = Fabric(first + 1.0 + floor(Hash3(id + 43.9) * 4.0));
    float3 c = Fabric(first + 5.0 + floor(Hash3(id + 47.1) * 3.0));
    float gore = floor(g);
    float odd = frac(gore * 0.5) * 2.0;
    float pick = Hash3(id + 31.7);
    float3 colour;
    if (pick < 0.22)
    {
        // Plain stripes, gore by gore.
        colour = lerp(a, b, odd);
    }
    else if (pick < 0.40)
    {
        // Three colours turn and turn about.
        float third = fmod(gore, 3.0);
        colour = (third < 1.0) ? a : ((third < 2.0) ? b : c);
    }
    else if (pick < 0.60)
    {
        // A crown of one colour and a broad band round the middle of another.
        colour = (v > 0.80) ? b : ((abs(v - 0.50) < 0.09) ? c : a);
    }
    else if (pick < 0.80)
    {
        // Panels: gores and tiers in a chequer.
        colour = lerp(a, b, frac((gore + floor(v * 5.0)) * 0.5) * 2.0);
    }
    else
    {
        // A zigzag round the middle, a V to each gore, and a crown.
        float zig = abs(frac(g) - 0.5);
        colour = (abs(v - 0.46 - (0.16 * zig)) < 0.06) ? b : ((v > 0.84) ? c : a);
    }
    // The scoop round the mouth is darker cloth.
    return colour * lerp(0.55, 1.0, smoothstep(0.05, 0.09, v));
}

// Whether balloon `id`'s burner is firing: about one in four has a short stretch of the clock of
// its own in which it burns, a blast that comes on and goes off softly and flickers meanwhile.
float Burner(float clock, float3 id)
{
    float start = 0.22 + (0.60 * Hash3(id + 51.1));
    float s = (clock - start) / 0.16;
    return step(Hash3(id + 53.3), 0.28) * smoothstep(0.0, 0.2, s) * (1.0 - smoothstep(0.7, 1.0, s));
}

// One balloon, `p` the point relative to the middle of its envelope in units of its radius `r`
// (radians), `id` naming it. Returns its colour weighted by how much of the point it covers in
// .rgb, and that cover in .a.
float4 Balloon(float2 p, float r, float3 id, float phi, float e, float3 n, float pixel, float clock,
               float layer, float3 sun, float3 air, float haze)
{
    float sway = Ease(clock) * TAU;
    // The envelope: round on top, tapering below its middle to the mouth 1.25 r down.
    float top = length(float2(p.x, p.y / 1.08)) - 1.0;
    float t = saturate(-p.y / 1.25);
    float w = 0.2 + (0.8 * (1.0 - (t * t)));
    float side = (abs(p.x) - w) / sqrt(1.0 + ((1.28 * t) * (1.28 * t)));
    float upper = step(0.0, p.y);
    float shape = lerp(max(side, -p.y - 1.25), top, upper);
    float cloth = Fill(shape * r, pixel);

    // Where on the round of it the point is: across (u), up (ny), and out toward us.
    float half_w = lerp(w, sqrt(saturate(1.0 - ((p.y / 1.08) * (p.y / 1.08)))), upper);
    float u = clamp(p.x / max(half_w, 0.05), -1.0, 1.0);
    float ny = lerp(-0.4 * t, saturate(p.y / 1.08), upper);
    float girth = sqrt(1.0 - (ny * ny));
    float3 normal = float3(u * girth, ny, sqrt(1.0 - (u * u)) * girth);
    // The gores, six across the side we see, turning slowly to and fro.
    float spin = (Hash3(id + 17.1) * 12.0) + (0.35 * sin((sway * 0.5) + (Hash3(id + 19.3) * TAU)));
    float g = (((asin(u) / PI) + 0.5) * 6.0) + spin;
    float v = (p.y + 1.25) / 2.33;
    float3 fabric = Pattern(g, v, id);
    // Seams between the gores, where the balloon is big enough to show them.
    float fg = frac(g);
    float seam = (1.0 - smoothstep(0.0, 0.07, min(fg, 1.0 - fg))) * saturate((r / pixel) / 10.0 - 1.0) * normal.z;
    fabric *= 1.0 - (0.22 * seam);

    // Lit by the low sun on its side, by the sky all over; toward the sun it stands dark against
    // the light, with a thin bright edge where the light comes round it.
    float3 right = float3(-sin(phi), 0.0, cos(phi));
    float3 upward = float3(-n.y * cos(phi), cos(e), -n.y * sin(phi));
    float3 s = float3(dot(sun, right), dot(sun, upward), -dot(sun, n));
    float lit = saturate((dot(normal, s) + 0.25) / 1.25);
    float3 ambient = lerp(HIGH_COLOUR, HORIZON_COLOUR, 0.45) * 0.36;
    float3 colour = fabric * ((ambient * (0.8 + (0.2 * ny))) + (SUN_LIGHT * 0.95 * lit));
    colour += SUN_LIGHT * 0.35 * pow(1.0 - normal.z, 3.0) * saturate(-s.z) * cloth;
    // A little of the sun comes through the cloth too, so a balloon against it is not quite black.
    colour += fabric * SUN_LIGHT * 0.20 * saturate(-s.z) * saturate(-s.z);

    // The burner: a small flame in the mouth, and the envelope glowing warm from inside above it.
    float burn = Burner(clock, id);
    float flicker = 0.75 + (0.25 * Noise2(float2((clock * 60.0) + (Hash3(id) * 40.0), layer)));
    colour += lerp(fabric, float3(1.0, 1.0, 1.0), 0.3) * float3(1.0, 0.55, 0.22) * 0.45 * burn * flicker * exp(-v / 0.35);

    // The basket, and the cables from the mouth down to it.
    float2 bq = float2(abs(p.x) - 0.12, abs(p.y + 1.66) - 0.08);
    float basket_d = (length(max(bq, 0.0)) + min(max(bq.x, bq.y), 0.0) - 0.02) * r;
    float basket = Thin(basket_d, 0.12 * r, pixel);
    float cable_x = lerp(0.18, 0.12, saturate((-1.25 - p.y) / 0.33));
    float cable_d = max(abs(abs(p.x) - cable_x), abs(p.y + 1.41) - 0.17) * r;
    float cable = Thin(cable_d, 0.012 * r, pixel) * 0.8;
    float3 wicker = float3(0.36, 0.23, 0.13) * (0.45 + (0.55 * saturate(0.5 + (0.5 * s.z))));

    float3 c = float3(0.10, 0.08, 0.07);
    float a = cable;
    c = lerp(c, wicker, basket);
    a = max(a, basket);
    c = lerp(c, colour, cloth);
    a = max(a, cloth);
    // The flame itself, under the mouth, flickering in height: yellow at its root, orange at the tips.
    float2 q = p - float2(0.0, -1.36);
    float tall = 0.12 * flicker;
    float flame_d = (length(float2(q.x / 0.065, q.y / tall)) - 1.0) * 0.065 * r;
    float flame = Thin(flame_d, 0.065 * r, pixel) * burn;
    c = lerp(c, lerp(float3(1.0, 0.88, 0.55), float3(1.0, 0.55, 0.16), saturate(0.5 + (0.5 * q.y / tall))), flame);
    a = max(a, flame);
    c = lerp(c, air, haze);
    return float4(c * a, a);
}

// One layer of balloons. The sky is cut into rings of elevation `band` radians high, each cut into
// as many cells as fit round it, and a share `chance` of the cells hold a balloon of radius about
// `size` radians, bobbing gently in its cell. `air` is the sky behind and `haze` how much of it
// lies between, for the far ones. Returns as Balloon does.
float4 Balloons(float phi, float shift, float e, float3 n, float pixel, float clock, float band, float chance,
                float size, float layer, float3 sun, float3 air, float haze, float low, float high, float first)
{
    float row = floor(e / band);
    float ring = (row + 0.5) * band;
    float slots = max(1.0, floor((TAU * cos(clamp(ring, -1.55, 1.55))) / band));
    float slot_width = TAU / slots;
    float at = (phi + shift + PI) / slot_width;
    float3 id = float3(fmod(floor(at), slots), row, layer * 37.0);
    // Most of them low over the hills, fewer higher up, none near the top of the sky.
    float share = chance * lerp(1.0, 0.25, smoothstep(low, high, ring)) * (1.0 - smoothstep(1.0, 1.2, ring)) * step(first, row);
    float4 result = float4(0.0, 0.0, 0.0, 0.0);
    [branch]
    if (Hash3(id + 21.3) < share)
    {
        float2 local = float2(frac(at), frac(e / band));
        // The cell's size in radians, across at this height and up.
        float2 extent = float2(slot_width * max(cos(e), 0.05), band);
        float r = size * (0.8 + (0.4 * Hash3(id + 3.3)));
        // The envelope reaches 1.08 r above its middle, the basket 1.75 r below; it keeps inside the
        // cell as it bobs.
        float bob_height = 0.20 * r;
        float2 lo = float2(1.05 * r, (1.78 * r) + bob_height) / extent;
        float2 hi = float2(1.05 * r, (1.10 * r) + bob_height) / extent;
        float2 centre = lo + (max(1.0 - lo - hi, 0.0) * float2(Hash3(id + 7.1), Hash3(id + 13.7)));
        float sway = Ease(clock) * TAU;
        float2 d = (local - centre) * extent;
        d.y -= bob_height * sin((sway * (0.6 + (0.5 * Hash3(id + 5.5)))) + (Hash3(id + 9.9) * TAU));
        float2 p = d / r;
        [branch]
        if (abs(p.x) <= 1.2 && p.y <= 1.25 && p.y >= -1.95)
        {
            result = Balloon(p, r, id, phi, e, n, pixel, clock, layer, sun, air, haze);
        }
    }
    return result;
}

// The whole scene in direction `n` (phi round the horizon, e up): sky, sun, high cloud, the
// hills far to near with mist between, and the balloons at their distances among them.
float3 Scene(float3 n, float phi, float e, float pixel, float clock)
{
    float3 sun = SunDirection();
    float toward = dot(normalize(n.xz + 1e-5), normalize(sun.xz));
    float sway = Ease(clock) * TAU;
    float3 sky = SkyColour(n, sun, toward);

    // The sun's disc, a little warmer toward its rim.
    float angle = acos(clamp(dot(n, sun), -1.0, 1.0));
    sky = lerp(sky, lerp(float3(1.0, 0.88, 0.66), float3(1.0, 0.96, 0.86), saturate(1.0 - (angle / 0.022))), Fill(angle - 0.022, pixel));

    // Thin high cloud in long streaks, lit pink from below by the sun just up, gold near it.
    [branch]
    if (e > 0.02)
    {
        float2 deck = n.xz / (n.y + 0.10);
        deck = float2((deck.x * 0.8) + (deck.y * 0.6), (deck.y * 0.8) - (deck.x * 0.6));
        deck += float2(0.10 * sin(sway * 0.5), 0.0);
#if ENV
        float cloud = Cloud(deck * float2(0.8, 3.0), 2);
#else
        float cloud = Cloud(deck * float2(0.8, 3.0), 4);
#endif
        cloud *= 0.6 + (0.8 * Noise2((deck * 0.45) + 3.0));
        float density = smoothstep(0.55, 0.95, cloud) * smoothstep(0.02, 0.20, e);
        float3 pink = lerp(float3(0.98, 0.66, 0.72), float3(1.0, 0.82, 0.62), pow(saturate(toward), 3.0) * exp(-e / 0.4));
        sky = lerp(sky, pink * 0.94, density * 0.60);
    }

    // The hills, far to near: each paler and bluer with the air in front of it, lit warm on the
    // side away from the sun and dark toward it with a thin edge of light along the top. The mist
    // in front of each sits in the valleys, and each layer of balloons hangs among them.
    float around = (phi + PI) / TAU;
    float turn = phi - atan2(sun.z, sun.x);
    turn -= TAU * round(turn / TAU);
    float valley = 1.0 - (0.55 * exp(-(turn * turn) / 0.10));
    float3 haze = sky;
    [branch]
    if (e < 0.105)
    {
        haze = SkyColour(normalize(float3(n.x, 0.02 * length(n.xz), n.z) + 1e-5), sun, toward);
    }
    float3 mist = lerp(haze, float3(1.0, 0.96, 0.94), 0.35);
    float lit = saturate(0.5 - (0.5 * toward));
    float3 grass = lerp(float3(0.22, 0.29, 0.26), float3(0.44, 0.50, 0.30), lit);
    float rim = pow(saturate(toward), 4.0);
    float3 air = sky;
    [unroll]
    for (int k = 0; k < 6; k++)
    {
        // A layer only shows from just above its highest hill down to the lowest a nearer one can
        // dip, so the rest of the sky skips it.
        [branch]
        if (e < 0.105 && (k == 5 || e > HILL_BASE[min(k + 1, 5)] - pixel))
        {
            float ridge = HillHeight(around, k, valley);
            float land = Fill(e - ridge, pixel);
            float wood = 0.0;
#if !ENV
            if (k >= 3)
            {
                wood = Trees(around, e, ridge, 0.004 * (k - 1), pixel, k * 3.1) * (1.0 - land);
            }
#endif
            float cover = land + wood;
            float trees = wood / max(cover, 1e-4);
            float below = max(ridge - e, 0.0);
            float3 hill = grass * lerp(1.06, 0.86, smoothstep(0.0, 0.05, below)) * lerp(1.0, 0.90, k / 5.0);
#if !ENV
            if (k == 5)
            {
                hill *= Meadow(n, pixel);
            }
#endif
            // The trees are darker than the grass, and the edge of light runs along the ground only.
            hill = lerp(hill, grass * 0.72, trees);
            hill = lerp(hill, haze, FADE[k]);
            hill += SUN_LIGHT * 0.40 * rim * exp(-below / (0.0010 + pixel)) * (1.0 - (0.5 * FADE[k])) * (1.0 - trees);
            if (k < 5)
            {
                hill = lerp(hill, mist, Mist(around, e, below, k, sway));
            }
            sky = lerp(sky, hill, cover);
        }
#if !ENV
        if (k == 1)
        {
            float4 far_ = Balloons(phi, 0.0, e, n, pixel, clock, 0.038, 0.075 * BALLOONS, 0.0046 * SIZE, 1.0, sun, air, 0.38, 0.06, 0.30, 0.0);
            sky = (sky * (1.0 - far_.a)) + far_.rgb;
        }
#endif
        if (k == 3)
        {
            float4 mid = Balloons(phi, 0.41, e, n, pixel, clock, 0.085, 0.065 * BALLOONS, 0.0105 * SIZE, 2.0, sun, air, 0.15, 0.20, 0.80, -1.0);
            sky = (sky * (1.0 - mid.a)) + mid.rgb;
        }
    }
    float4 close = Balloons(phi, 0.93, e, n, pixel, clock, 0.28, 0.12 * BALLOONS, 0.034 * SIZE, 3.0, sun, air, 0.0, 0.40, 1.10, 0.0);
    sky = (sky * (1.0 - close.a)) + close.rgb;
    return sky;
}
