// Winter Night: a clear, still night in snowy woods. Pines stand round the horizon in three rows,
// the near ones tall with snow lying on their tiers and the far ones hazy, some of them strung
// with warm fairy lights that twinkle and light the snow round them, and two log cabins with lit
// windows sit among the trees. Over them a deep blue sky with steady stars, a faint Milky Way and
// a low moon, and light snow drifting down in front. Everything is fixed in the sky, so it stays
// put as the camera turns; only the lights twinkle and the flakes drift, which looks right
// whichever way the sky clock runs.

static const float TAU = 6.2831853;
static const float PI = 3.14159265;

float Hash1(float x) { return frac(sin(x * 127.1) * 43758.5453); }
float Hash2(float2 p) { return frac(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }
float Hash3(float3 p) { return frac(sin(dot(p, float3(127.1, 311.7, 74.7))) * 43758.5453); }
// Three numbers from one sine, for the many things a cell picks at random; cheaper than three hashes.
float3 Hash33(float3 p) { return frac(sin(dot(p, float3(127.1, 311.7, 74.7))) * float3(43758.5453, 22578.1459, 19642.3490)); }

float Noise2(float2 p)
{
    float2 cell = floor(p);
    float2 f = frac(p);
    f = f * f * (3.0 - (2.0 * f));
    return lerp(lerp(Hash2(cell), Hash2(cell + float2(1.0, 0.0)), f.x),
                lerp(Hash2(cell + float2(0.0, 1.0)), Hash2(cell + float2(1.0, 1.0)), f.x), f.y);
}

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

// The sky clock eased to a stop at both ends, so nothing driven by it jerks where it turns at zero.
float Ease(float clock)
{
    float c = saturate(clock);
    return c * c * (3.0 - (2.0 * c));
}

float sqr(float x) { return x * x; }

// How much of a shape covers a point, from its distance `d` (negative inside), a pixel `px` wide.
float Fill(float d, float px)
{
    return saturate(0.5 - (d / px));
}

// `i` counted round a circle of `n`, so that -1 is n - 1, which fmod does not do below zero.
float Wrap(float i, float n)
{
    return i - (n * floor(i / n));
}

// The turn from bearing `b` to bearing `a`, -pi to pi.
float Turn(float a, float b)
{
    return (frac(((a - b) / TAU) + 0.5) - 0.5) * TAU;
}

// Smooth noise round the horizon, 0 to 1, with `cells` (a whole number) bumps to the circle,
// so it meets itself behind the camera.
float Ring(float phi, float cells, float seed)
{
    float at = ((phi + PI) / TAU) * cells;
    float i = floor(at);
    float f = frac(at);
    f = f * f * (3.0 - (2.0 * f));
    return lerp(Hash1(Wrap(i, cells) + seed), Hash1(Wrap(i + 1.0, cells) + seed), f);
}

// Where the moon hangs: low, on the bearing of the game's own sun, so that shadows in the game
// fall away from it; to the north-east if there is none.
float3 MoonDirection()
{
    float3 lamp = -G[16].xyz;
    float bearing = (dot(lamp.xz, lamp.xz) > 1e-6) ? atan2(lamp.z, lamp.x) : 0.6;
    float rise = 0.25;
    return float3(cos(bearing) * cos(rise), sin(rise), sin(bearing) * cos(rise));
}

// One layer of stars, as the Shooting Stars sky draws them. The sky is cut into rings `band`
// radians high, each cut into as many cells as fit round it, and a share `chance` of the cells
// hold a star. A star is drawn about a pixel across however small it is, so faint ones do not
// sparkle as the view turns, and each only breathes a little on the eased clock.
float3 Stars(float phi, float e, float pixel, float clock, float band, float chance, float bright, float layer)
{
    float row = floor(e / band);
    float ring = (row + 0.5) * band;
    float slots = max(1.0, floor((TAU * cos(clamp(ring, -1.55, 1.55))) / band));
    float slot_width = TAU / slots;
    float at = (phi + PI) / slot_width;
    float3 id = float3(fmod(floor(at), slots), row, layer * 37.0);
    float2 local = float2(frac(at), frac(e / band));
    float2 extent = float2(slot_width * max(cos(e), 0.02), band);
    float3 pick = Hash33(id);
    float3 pick2 = Hash33(id + 9.9);
    float2 centre = 0.3 + (0.4 * pick.xy);
    float r = length((local - centre) * extent);
    float size = pick.z;
    float core = exp(-(r * r) / (pixel * pixel));
    float glow = pow(size, 8.0) * 0.22 * exp(-r / (pixel * 2.2)) * saturate(1.0 - (r / (0.30 * min(extent.x, extent.y))));
    float light = ((0.10 + (0.90 * pow(size, 5.0))) * core) + glow;
    float twinkle = 0.80 + (0.20 * cos((pick2.x * TAU) + (TAU * Ease(clock) * (1.0 + (2.0 * pick2.y)))));
    float t = pick2.z;
    float3 tint = (t < 0.10) ? float3(1.00, 0.86, 0.70) : ((t < 0.45) ? float3(0.74, 0.85, 1.00) : float3(0.93, 0.96, 1.00));
    return step(Hash3(id + 21.3), chance) * light * bright * twinkle * tint;
}

// The four tiers of a pine `h` tall, its foot at the origin. Tier `k` (0 at the top) rises from
// its foot to its apex and its boughs reach out to either side; each overhangs the top of the
// one below, so the tree steps out as it goes down.
float TierApex(float k, float h) { return h * (1.0 - (0.20 * k)); }
float TierFoot(float k, float h) { return h * (0.62 - (0.19 * k)); }
float TierReach(float k, float h) { return h * (0.11 + (0.068 * k)); }

// Where the string of fairy lights crosses tier `k`, at `x` across the tree: one turn of a string
// wound round it, seen as a shallow swag that runs a little downhill across the front.
float StringAt(float x, float k, float h)
{
    float t = x / TierReach(k, h);
    return TierFoot(k, h) + (0.10 * h) - (0.12 * x) - (0.035 * h * (1.0 - (t * t)));
}

// The fairy lights on a pine `h` tall: a bulb every so often along the string across each tier,
// only where the string lies on the tree. Each bulb twinkles gently at its own pace, and its
// glow fades out well before the next bulb, so none is cut off. Returns their light in .rgb
// and in .a how near the point is to the string, for the warmth the bulbs give the tree.
float4 Bulbs(float2 p, float h, float seed, float pixel, float clock)
{
    float3 light = float3(0.0, 0.0, 0.0);
    float near = 0.0;
    float gap = max(0.075 * h, pixel * 4.0);
    float r = max(0.010 * h, pixel * 0.55);
    float eased = Ease(clock);
    [unroll]
    for (int k = 0; k < 4; k++)
    {
        float shift = frac((seed * 0.618) + (k * 0.37));
        float j = round((p.x / gap) - shift);
        float bx = (j + shift) * gap;
        float by = StringAt(bx, k, h);
        // Only on the tier: inside its boughs at that height.
        float apex = TierApex(k, h);
        float width = TierReach(k, h) * saturate((apex - by) / (apex - TierFoot(k, h)));
        float on = step(abs(bx), width * 0.86);
        float d = length(p - float2(bx, by));
        float3 pick = Hash33(float3(seed, k, j));
        float twinkle = 0.62 + (0.38 * cos(TAU * (pick.x + (eased * (1.0 + (2.0 * pick.y))))));
        float core = exp(-(d * d) / (r * r));
        float glow = 0.20 * exp(-d / (r * 1.4)) * saturate(1.0 - (d / (0.48 * gap)));
        // Now and then a bulb a little more golden than the rest.
        float3 tint = lerp(LIGHT_COLOUR, LIGHT_COLOUR * float3(1.0, 0.82, 0.62), step(0.75, pick.z));
        light += tint * (core + glow) * twinkle * on;
        float along = abs(p.y - StringAt(p.x, k, h));
        near = max(near, exp(-along / (0.035 * h)) * step(abs(p.x), TierReach(k, h)));
    }
    return float4(light, near);
}

// A snow-laden pine `h` tall, its foot at the origin: four tiers of drooping boughs ending in
// ragged points of needles, with snow lying along their upper edges and over the part of each
// tier that shows below the one above. `warm` is how much fairy light falls on it here.
// Returns its colour in .rgb (not weighted) and how much of the point it covers in .a.
float4 Pine(float2 p, float h, float seed, float pixel, float3 needles, float3 snow, float warm)
{
    float x = abs(p.x);
    float3 colour = float3(0.0, 0.0, 0.0);
    float cover = 0.0;
    float3 lit_snow = lerp(snow, snow * LIGHT_COLOUR * 1.35, saturate(warm * 0.45));
    [unroll]
    for (int k = 0; k < 4; k++)
    {
        float apex = TierApex(k, h);
        float foot = TierFoot(k, h);
        float reach = TierReach(k, h);
        float rise = apex - foot;
        // The bough tips droop, and hang in points of needles.
        float t = saturate(x / reach);
        float points = abs(frac(((p.x / h) * (12.0 + k)) + (seed * 0.37) + (k * 0.29)) - 0.5) * 2.0;
        float fringe = foot - (0.045 * h * t * t) - (0.030 * h * (1.0 - points) * (0.3 + (0.7 * t)));
        float side = ((x * rise) - (reach * (apex - p.y))) / sqrt((rise * rise) + (reach * reach));
        float tier = Fill(max(side, fringe - p.y), pixel);
        // Snow in uneven lumps along the upper edges, thin near the trunk and thicker toward the
        // tips, and over the upper part of the tier (more of the top tier, less of the others),
        // its lower edge lumpy too. None on the hanging points.
        float u = (p.x / h) + (seed * 0.37) + (k * 0.71);
        float lumps = 0.5 + (0.25 * sin(u * 23.0)) + (0.15 * sin((u * 41.0) + 1.3)) + (0.10 * sin((u * 67.0) + 2.9));
        float thick = 0.024 * h * (0.15 + (1.1 * t)) * (0.4 + lumps);
        float frost = Fill(-side - thick, pixel);
        float cap = Fill((foot + (((k == 0) ? 0.55 : 0.34) * rise) + (0.06 * h * (lumps - 0.5))) - p.y, pixel);
        float settled = Fill((fringe + (0.018 * h)) - p.y, pixel);
        float white = max(frost, cap) * settled;
        // A little lighter higher up each tier, where the moon reaches more.
        float height = saturate((p.y - fringe) / rise);
        float3 c = lerp(needles * (0.65 + (0.45 * height) + (0.20 * points * (1.0 - height))), lit_snow * (0.78 + (0.22 * height) + (0.10 * lumps)), white);
        c += LIGHT_COLOUR * needles.g * 4.0 * warm * (1.0 - white);
        colour += (1.0 - cover) * tier * c;
        cover += (1.0 - cover) * tier;
    }
    // A short trunk under the lowest tier, mostly down in the snow.
    float trunk = Fill(max(x - (0.035 * h), p.y - (0.10 * h)), pixel);
    colour += (1.0 - cover) * trunk * (needles * 0.6);
    cover += (1.0 - cover) * trunk;
    return float4(colour / max(cover, 0.0001), cover);
}

// The six lines of pines, far to near, each line followed by its partner a little in front of it
// and staggered half a place, so the trees overlap. Kept in a table and drawn in one loop so the
// tree is compiled once rather than six times.
//   COUNT   places round the circle         FOOT    where the ground is, radians up
//   HILLS   share of the far hills it is on  LOW, HIGH  shortest and tallest tree
//   CHANCE  share of places with a tree      LIT     share of trees with fairy lights
//   POOL    how much of their light the snow shows   HAZE   how far the haze hides them
//   LIFT, BUMP  how far the snow at their feet rises over the foot, and its lumps
static const float ROW_COUNT[6] = { 160.0, 160.0, 72.0, 72.0, 34.0, 34.0 };
static const float ROW_SHIFT[6] = { 0.5, 0.0, 0.75, 0.25, 0.6, 0.1 };
static const float ROW_FOOT[6] = { -0.004, -0.005, -0.013, -0.017, -0.040, -0.052 };
static const float ROW_HILLS[6] = { 1.0, 1.0, 0.5, 0.5, 0.0, 0.0 };
static const float ROW_LOW[6] = { 0.024, 0.030, 0.065, 0.075, 0.160, 0.180 };
static const float ROW_HIGH[6] = { 0.046, 0.055, 0.100, 0.120, 0.220, 0.260 };
static const float ROW_CHANCE[6] = { 0.92, 0.92, 0.85, 0.85, 0.55, 0.55 };
static const float ROW_LIT[6] = { 0.0, 0.0, 0.08, 0.10, 0.30, 0.32 };
static const float ROW_POOL[6] = { 0.0, 0.0, 0.5, 0.5, 1.0, 1.0 };
static const float ROW_HAZE[6] = { 0.62, 0.62, 0.31, 0.31, 0.0, 0.0 };
static const float ROW_LIFT[6] = { 0.002, 0.002, 0.0025, 0.0025, 0.004, 0.004 };
static const float ROW_BUMP[6] = { 0.0, 0.0, 0.0015, 0.0015, 0.0025, 0.003 };

// One row of pines round the horizon. The circle is cut into `count` places (a whole number, so
// the row meets itself behind the camera), shifted `shift` of a place round; a share `chance`
// of the places hold a tree `hmin` to `hmax` tall, standing on ground `foot` radians up, raised
// up to `hills` more where the land rises. A share `lit` of the trees are strung with fairy
// lights at brightness `bright`. Trees within `gap.y` of the bearing `gap.x` are left out, to
// make a clearing for a cabin. A tree and its lights stay inside their place, so none is cut off.
// Returns the row's colour, already weighted by how much it covers, in .rgb and the cover in .a;
// `pool` is the warm light its lit trees throw on the snow round their feet.
float4 PineRow(float phi, float e, float pixel, float clock, float count, float shift, float foot, float hills,
               float hmin, float hmax, float chance, float lit, float bright, float layer, float2 gap,
               float3 needles, float3 snow, out float pool)
{
    float width = TAU / count;
    float at = ((phi + PI) / width) + shift;
    float place = floor(at);
    float3 id = float3(Wrap(place, count), layer, 0.0);
    float3 pick = Hash33(id);
    float3 pick2 = Hash33(id + 6.1);
    float h = lerp(hmin, hmax, pick.x);
    float centre = 0.5 + (0.10 * (pick.y - 0.5));
    float bearing = ((place + centre - shift) * width) - PI;
    float ground = foot + (hills * Ring(bearing, 9.0, 0.0));
    float present = step(pick.z, chance) * step(gap.y, abs(Turn(bearing, gap.x)));
    // Strictly below: a hash can come out exactly 0, which would light a tree with the lights off.
    float on = present * ((pick2.x < lit) ? 1.0 : 0.0);
    float2 local = float2((frac(at) - centre) * width * cos(e), e - ground);
    float4 tree = float4(0.0, 0.0, 0.0, 0.0);
    [branch]
    if ((present > 0.5) && (local.y > -0.002) && (local.y < (h * 1.02)))
    {
        float4 bulbs = float4(0.0, 0.0, 0.0, 0.0);
#if !ENV
        [branch]
        if (on > 0.5)
        {
            bulbs = Bulbs(local, h, id.x + (layer * 17.0), pixel, clock);
        }
#endif
        float4 pine = Pine(local, h, id.x + (layer * 7.0), pixel, needles * (0.8 + (0.4 * pick2.y)), snow, bulbs.a * on * bright);
        tree = float4((pine.rgb * pine.a) + (bulbs.rgb * bright), pine.a);
    }
    // The pool of warm light on the snow at its foot, fading out before the edge of its place.
    float edge = min(frac(at), 1.0 - frac(at));
    // It lies mostly in front of the tree, on nearer snow, and comes to nothing 0.3 h below its foot.
    float spread = exp(-max(-local.y, 0.0) / (0.08 * h)) * exp(-max(local.y, 0.0) / (0.03 * h)) * saturate(1.0 + (local.y / (0.30 * h)));
    pool = on * bright * exp(-sqr(local.x / (0.22 * h))) * spread * smoothstep(0.0, 0.30, edge);
    return tree;
}

// A small log cabin `s` wide, gable end on, its foot at the origin: snow lying thick along its
// roof and on its chimney, a door and a lit window either side. `flicker` is the firelight inside.
// Returns its colour, already weighted by how much it covers, in .rgb and the cover in .a.
float4 Cabin(float2 p, float s, float pixel, float flicker, float3 snow)
{
    float x = abs(p.x);
    float walls = max(x - (0.50 * s), max(-p.y, p.y - (0.44 * s)));
    // The gable roof, its eaves overhanging the walls, with the snow on it hanging a little over
    // the eaves in lumps.
    float apex = 0.80 * s;
    float eave = 0.40 * s;
    float reach = 0.64 * s;
    float rise = apex - eave;
    float slope = ((x * rise) - (reach * (apex - p.y))) / sqrt((rise * rise) + (reach * reach));
    float lumps = 0.5 + (0.5 * sin((p.x / s) * 47.0) * sin(((p.x / s) * 19.0) + 1.3));
    float roof = max(slope - (0.07 * s), (eave - (0.045 * s * lumps)) - p.y);
    // The chimney rises out of the snow on one side, with a cap of snow.
    float chimney = max(max(abs(p.x - (0.27 * s)) - (0.06 * s), p.y - (0.86 * s)), (0.03 * s) - slope);
    float cap = max(abs(p.x - (0.27 * s)) - (0.075 * s), max((0.84 * s) - p.y, p.y - (0.91 * s) - (0.012 * s * lumps)));
    float cover = Fill(min(min(walls, roof), min(chimney, cap)), pixel);
    // Dark logs, the joins between them showing faintly where the cabin is big enough.
    float logs = 1.0 - (0.25 * saturate((s / pixel) - 30.0) * step(0.80, frac(p.y / (0.055 * s))));
    float3 colour = float3(0.070, 0.045, 0.035) * logs;
    // Dark boards along the roof's edges and under the eaves.
    colour = lerp(colour, float3(0.032, 0.026, 0.028), max(Fill(-slope - (0.04 * s), pixel), Fill((0.50 * s) - x, pixel)));
    // The door in the middle and a window either side of it, warm with firelight; the bars show
    // only where the window is big enough to hold them.
    float door = max(abs(p.x) - (0.075 * s), p.y - (0.30 * s));
    colour = lerp(colour, float3(0.030, 0.020, 0.016), Fill(door, pixel));
    float2 pane = float2(abs(x - (0.29 * s)), abs(p.y - (0.23 * s)));
    float window = max(pane.x, pane.y) - (0.075 * s);
    float bars = 1.0 - (0.75 * saturate((s / pixel) - 40.0) * Fill(min(pane.x, pane.y) - (0.008 * s), pixel));
    float3 light = LIGHT_COLOUR * 0.85 * flicker;
    colour = lerp(colour, light * bars, Fill(window, pixel));
    // A faint warm glow round each window, kept tight and on the wall.
    colour += LIGHT_COLOUR * 0.16 * flicker * exp(-max(window, 0.0) / (0.025 * s)) * (1.0 - Fill(window, pixel)) * Fill(walls, pixel);
    colour = lerp(colour, float3(0.06, 0.035, 0.030), Fill(chimney, pixel));
    colour = lerp(colour, snow, max(Fill(-slope - (0.018 * s), pixel) * (1.0 - Fill(chimney, pixel)), Fill(cap, pixel)));
    return float4(colour * cover, cover);
}

// The snow on the ground at elevation `e` (below the horizon) in moonlight: grey-blue far off
// where it meets the haze, paler near, in soft drifts, with a sheen toward the moon (`toward`).
// The warm light of the fairy lights and windows is added on it later.
float3 Snowfield(float e, float3 n, float toward)
{
    float3 snow = lerp(float3(0.15, 0.19, 0.29), float3(0.27, 0.32, 0.43), smoothstep(0.0, 0.35, -e));
    // The drifts lie on the flat ground, so they keep their place as the camera turns; far off,
    // where they would crowd into a shimmer, they fade out.
    float2 g = n.xz / max(-n.y, 0.02);
    float drift = (0.6 * Noise2(g * 0.9)) + (0.4 * Noise2((g * 2.7) + 7.0));
    snow *= lerp(1.0, 0.84 + (0.26 * drift), smoothstep(0.04, 0.20, -e));
    float sheen = toward * toward * toward;
    snow += float3(0.05, 0.06, 0.08) * sheen * sheen * sheen * exp(e / 0.15);
    return snow;
}

// One sheet of falling snow, laid on the sky like the stars, so turning the camera sweeps past
// it. The sky is cut into rings `band` radians tall and each ring into cells, a flake to a
// cell. The sky clock runs back and forth and the shader cannot tell which way, so the whole
// sheet glides `glide` radians down as the clock runs up and back up as it runs down, slowing
// to a stop at each turn; that is short, and each flake sways from side to side as it goes and
// in time fades out as another fades in somewhere else, so it reads as snow drifting down.
// Two showings half a beat apart: one eases out exactly as the other eases in, so the snow
// never pulses. Returns how much flake covers the pixel.
//   rate    showings per run of the clock
//   size    a flake's radius, in radians
float Flakes(float phi, float e, float pixel, float clock, float sheet, float band, float glide, float rate, float size, float chance)
{
    float eased = Ease(clock);
    float field = e + (glide * eased);
    float row = floor(field / band);
    float ring = (row + 0.5) * band;
    float slots = max(1.0, floor((TAU * cos(clamp(ring, -1.55, 1.55))) / band));
    float slot_width = TAU / slots;
    float at = (phi + PI) / slot_width;
    float3 id = float3(fmod(floor(at), slots), row, sheet * 91.0);
    float2 local = float2(frac(at), frac(field / band));
    float2 extent = float2(slot_width * max(cos(e), 0.02), band);
    // Neighbouring cells run at quite different speeds, so the flakes never all fade together.
    float2 pace = Hash33(id).xy;
    float speed = 0.5 + pace.x;
    float phase = pace.y;
    float total = 0.0;
    [unroll]
    for (int turn = 0; turn < 2; turn++)
    {
        float beat = (rate * eased * speed) + phase + (turn * 0.5);
        float age = frac(beat);
        float fade = smoothstep(0.0, 0.5, age) * (1.0 - smoothstep(0.5, 1.0, age));
        float3 showing = id + float3(floor(beat) * 13.7, turn * 3.1, 1.0);
        float3 pick = Hash33(showing);
        float3 pick2 = Hash33(showing + 4.4);
        // Flakes differ in size, and none is finer than the screen can show.
        float radius = max(size * (0.7 + (0.6 * pick.z)), pixel * 0.8);
        float2 w = radius / extent;
        // The flake and the room it sways in stay inside its cell.
        float2 room = min(float2(w.x * 3.4, w.y * 1.8), 0.45);
        float2 centre = room + ((1.0 - (2.0 * room)) * pick.xy);
        centre.x += w.x * 1.6 * sin((TAU * eased * (0.7 + (0.6 * pick2.x))) + (pick2.y * TAU));
        float2 d = (local - centre) / w;
        float r2 = dot(d, d);
        // An even body with a soft edge, rather than a point of glow or a blur.
        float flake = exp(-r2 * r2);
        total += ((pick2.z < chance) ? 1.0 : 0.0) * fade * flake * (0.65 + (0.35 * frac(pick2.z * 7.0)));
    }
    return total;
}
