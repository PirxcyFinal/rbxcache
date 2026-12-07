// ---------------------------------------------------------------------------------------------
// The street below: a six-lane boulevard running along x right under the eye, three lanes each
// way either side of a narrow median lit by a row of cyan lamps, with lane markings, zebra
// crossings and stop lines, sidewalks of paving lit in pools by the street lamps, and puddles
// that rain rings. Cars flow along it both ways, and people walk the sidewalks and crossings
// under umbrellas, some of them clear plastic.
//
// It is one layer for the city to put in among its rings at the distance it is met, the eye
// being EYE (about a storey) over the street, so the nearer buildings' feet hide it and their
// reflections show through it: the wet asphalt is only partly opaque, more of a mirror the more
// steeply it is looked across. The cars and umbrellas are drawn exactly, the ray met with their
// boxes and discs.
//
// The sky clock only swings to and fro, so the traffic and the walkers do too: the cars flow
// one way as the clock rises and back as it falls, slowing smoothly at the turn. The cars carry
// the same light bar at both ends, so traffic running back reads as traffic going the other way.

// The road's lanes, median, kerb and sidewalks across the street, in the rings' units.
static const float STREET_LANE = 0.05;
static const float STREET_MEDIAN = 0.02;
static const float STREET_EDGE = 0.17;
static const float STREET_WALK = 0.27;
// The length of lane each car may stand in, a car's half length and half width, and the height
// of its roof (its shape is in STREET_Hull).
static const float STREET_GAP = 0.17;
static const float2 STREET_CAR = float2(0.036, 0.0135);
static const float STREET_CAR_TOP = 0.0228;
// The umbrellas: their height over the street and radius; and the crossings, along x.
static const float STREET_BRELLA_Y = 0.031;
static const float STREET_BRELLA_R = 0.0105;
static const float STREET_CROSS = 0.33;

// Lane k (0 to 5): where its middle is across the street, and which way along x its traffic
// runs as the clock rises: three lanes on each side of the median, each side its own way.
float2 STREET_Lane(int k)
{
    float side = (k < 3) ? 1.0 : -1.0;
    return float2(side * (STREET_MEDIAN + (((float)(k % 3) + 0.5) * STREET_LANE)), side);
}

// How far lane k's traffic has moved along it, to and fro with the eased clock; the lanes
// nearest the median the quickest.
float STREET_Flow(int k, float clock)
{
    return (Ease(clock) * (0.30 + (0.09 * (2.0 - (float)(k % 3))))) + (0.37 * k);
}

// The car in cell `cell` of lane k (cells STREET_GAP long along the lane, in its own direction):
// whether there is one (.x), its middle along the lane in the lane's own measure (.y), and a
// number for its paint and lights (.z).
float3 STREET_Car(int k, float cell)
{
    float id = cell + 4000.0 + (k * 211.0);
    float there = step(Pick(id, 1u), 0.62);
    return float3(there, (cell + 0.5 + (0.30 * (Pick(id, 2u) - 0.5))) * STREET_GAP, Pick(id, 3u));
}

// A car's paint, from its number: pearl white, black, a deep red, taxi yellow, deep blue, silver.
float3 STREET_Paint(float pick)
{
    float k = floor(pick * 6.0);
    return (k < 1.0) ? float3(0.52, 0.54, 0.60)
        : (k < 2.0) ? float3(0.045, 0.045, 0.060)
        : (k < 3.0) ? float3(0.42, 0.05, 0.08)
        : (k < 4.0) ? float3(0.60, 0.46, 0.08)
        : (k < 5.0) ? float3(0.05, 0.11, 0.34)
        : float3(0.30, 0.32, 0.37);
}

// A car's shape is two convex hulls, each the space inside a few flat faces: the body, with
// its ends sloping down into a rounded nose at either end and its sides tucking in at the top,
// and the cabin on it, its windscreens raked and its side windows leaning in. Each face is a
// half-space N.p <= h, the normal of unit length, in the car's own frame (x along the lane, y up
// from the street, z across).

// Narrows `span` (where the ray from `o` along `d` is inside, and by which face it entered) to
// the half-space `f` (normal, and how far out along it the face is, grown by `e`).
void STREET_Clip(float3 o, float3 d, float4 f, float e, float id, inout float3 span)
{
    float along = dot(f.xyz, d);
    float room = f.w + e - dot(f.xyz, o);
    float t = room / ((abs(along) > 1e-6) ? along : 1e-6);
    if (along < -1e-6)
    {
        span = (t > span.x) ? float3(t, span.y, id) : span;
    }
    else
    {
        span.y = (along > 1e-6) ? min(span.y, t) : ((room < 0.0) ? -1.0 : span.y);
    }
}

// How far inside face `f` (grown by `e`) point `p` is; very far for the face it entered by.
float STREET_Room(float3 p, float4 f, float e, float id, float face)
{
    return (id == face) ? 1.0e9 : (f.w + e - dot(f.xyz, p));
}

// The ray against the car's body (`cabin` false) or its cabin: where it enters (1e5 where it
// misses), by which face, and how far inside that face's edges (for a soft pixel-wide edge).
// The faces are grown by `e`, half a screen pixel.
float3 STREET_Hull(float3 o, float3 d, float e, bool cabin)
{
    // Body: its ends, floor, roof line, sides, the slopes down into each nose and the tuck at
    // the top of each side. Cabin: its floor (sunk a little into the body), roof, the leaning
    // side windows and the raked windscreens.
    float4 f0 = cabin ? float4(0.0, -1.0, 0.0, -0.0140) : float4(1.0, 0.0, 0.0, 0.036);
    float4 f1 = cabin ? float4(0.0, 1.0, 0.0, 0.0228) : float4(-1.0, 0.0, 0.0, 0.036);
    float4 f2 = cabin ? float4(0.0, 0.330, 0.944, 0.0159) : float4(0.0, -1.0, 0.0, -0.002);
    float4 f3 = cabin ? float4(0.0, 0.330, -0.944, 0.0159) : float4(0.0, 1.0, 0.0, 0.0144);
    float4 f4 = cabin ? float4(0.530, 0.848, 0.0, 0.0249) : float4(0.0, 0.0, 1.0, 0.0135);
    float4 f5 = cabin ? float4(-0.530, 0.848, 0.0, 0.0249) : float4(0.0, 0.0, -1.0, 0.0135);
    float4 f6 = float4(0.287, 0.958, 0.0, 0.02127);
    float4 f7 = float4(-0.287, 0.958, 0.0, 0.02127);
    float4 f8 = float4(0.0, 0.447, 0.894, 0.01654);
    float4 f9 = float4(0.0, 0.447, -0.894, 0.01654);
    float3 span = float3(-1.0e9, 1.0e9, -1.0);
    STREET_Clip(o, d, f0, e, 0.0, span);
    STREET_Clip(o, d, f1, e, 1.0, span);
    STREET_Clip(o, d, f2, e, 2.0, span);
    STREET_Clip(o, d, f3, e, 3.0, span);
    STREET_Clip(o, d, f4, e, 4.0, span);
    STREET_Clip(o, d, f5, e, 5.0, span);
    if (!cabin)
    {
        STREET_Clip(o, d, f6, e, 6.0, span);
        STREET_Clip(o, d, f7, e, 7.0, span);
        STREET_Clip(o, d, f8, e, 8.0, span);
        STREET_Clip(o, d, f9, e, 9.0, span);
    }
    float3 p = o + (d * span.x);
    float inside = min(min(STREET_Room(p, f0, e, 0.0, span.z), STREET_Room(p, f1, e, 1.0, span.z)), min(STREET_Room(p, f2, e, 2.0, span.z), STREET_Room(p, f3, e, 3.0, span.z)));
    inside = min(inside, min(STREET_Room(p, f4, e, 4.0, span.z), STREET_Room(p, f5, e, 5.0, span.z)));
    if (!cabin)
    {
        inside = min(inside, min(min(STREET_Room(p, f6, e, 6.0, span.z), STREET_Room(p, f7, e, 7.0, span.z)), min(STREET_Room(p, f8, e, 8.0, span.z), STREET_Room(p, f9, e, 9.0, span.z))));
    }
    bool hit = (span.x <= span.y) && (span.x > 0.0);
    return hit ? float3(span.x, span.z + (cabin ? 10.0 : 0.0), inside) : float3(1.0e5, -1.0, 0.0);
}

// The colour of a car where the ray enters it by face `face` (0-9 the body's, 10-15 the
// cabin's, numbered as in STREET_Hull), `q` the point in the car's frame, `pick` its number.
float3 STREET_CarColour(float face, float3 q, float pick, float3 tint)
{
    float3 paint = STREET_Paint(pick);
    float3 sheen = float3(0.05, 0.06, 0.10);
    float3 glass = float3(0.020, 0.030, 0.060) + (tint * 0.10);
    float3 colour = (paint * 0.50) + (tint * 0.12);
    if (face < 1.5)
    {
        // Each end: a white light bar under the bonnet's edge, over a dark grille.
        float bar = Fill(abs(q.y - 0.0108) - 0.0016, 0.0008) * step(abs(q.z), 0.0118);
        colour = lerp(float3(0.02, 0.02, 0.03), float3(0.80, 0.86, 0.92), bar);
    }
    else if ((face == 3.0) || (face == 6.0) || (face == 7.0))
    {
        // The bonnet, the roof line and the boot, in the car's paint with a sheen of the sky.
        colour = (paint * 0.82) + sheen;
    }
    else if ((face == 8.0) || (face == 9.0))
    {
        // The shoulders along the top of each side, catching the light.
        colour = (paint * 0.72) + (sheen * 1.4);
    }
    else if (face == 11.0)
    {
        // The roof, a taxi's with its lamp.
        float lamp = (floor(pick * 6.0) == 3.0) ? step(length(q.xz / float2(0.005, 0.004)), 1.0) : 0.0;
        colour = lerp((paint * 0.85) + sheen, float3(0.85, 0.70, 0.30), lamp);
    }
    else if (face >= 12.0)
    {
        // The windows, dark glass with a streak of the neon in it, the windscreens brighter.
        colour = glass + (float3(0.10, 0.12, 0.18) * Fill(abs(frac((q.x + q.y) * 60.0) - 0.5) - 0.32, 0.2) * ((face >= 14.0) ? 1.0 : 0.4));
    }
    return colour;
}

// The street's surface at ground point `g` (`fp` a screen pixel there): its colour in .rgb and
// how much of a mirror it is in .a. `tint` is the neon in the air round it.
float4 STREET_Ground(float2 g, float fp, float clock, float3 tint)
{
    float across = abs(g.y);
    float swing = Ease(clock);
    // Asphalt, a little grain to it near the eye; it reflects a fair share of the city.
    float3 colour = float3(0.034, 0.036, 0.050) * (0.85 + (0.30 * Noise2(g * 160.0) * saturate((0.004 / fp) - 0.5)));
    float mirror = 0.55;
    // Puddles: patches of standing water, more of a mirror, with rings from the rain.
    float puddle = smoothstep(0.62, 0.70, Noise2((g * 9.0) + 17.0)) * step(across, STREET_WALK);
    float2 cell = floor(g / 0.03);
    float2 drop = (cell + 0.25 + (0.5 * float2(Hash2(cell), Hash2(cell + 5.3)))) * 0.03;
    float ring = frac((swing * 3.0) + Hash2(cell + 9.1));
    float ripple = Fill(abs(length(g - drop) - (0.012 * ring)) - 0.0008, max(fp, 0.0004)) * (1.0 - ring) * saturate((0.003 / fp) - 0.5);
    mirror = lerp(mirror, 0.86, puddle);
    colour += float3(0.10, 0.12, 0.16) * ripple * puddle;
    // The road's markings, worn white paint and the yellow along the median: lane lines dashed,
    // the edge lines solid, zebra crossings and stop lines either side of the eye.
    float dash = Fill(abs(frac(g.x / 0.12) - 0.5) - 0.25, fp / 0.12);
    float lines = Fill(abs(across - (STREET_MEDIAN + STREET_LANE)) - 0.0018, fp) * dash;
    lines = max(lines, Fill(abs(across - (STREET_MEDIAN + (2.0 * STREET_LANE))) - 0.0018, fp) * dash);
    lines = max(lines, Fill(abs(across - (STREET_EDGE - 0.004)) - 0.0018, fp));
    float crossing = Fill(abs(abs(g.x) - STREET_CROSS) - 0.035, fp) * Fill(across - (STREET_EDGE - 0.006), fp);
    float zebra = crossing * Fill(abs(frac(g.y / 0.018) - 0.5) - 0.25, fp / 0.018);
    // The stop lines, across the lanes on the near side of each crossing.
    float stop = Fill(abs(abs(g.x) - (STREET_CROSS - 0.055)) - 0.003, fp) * step(STREET_MEDIAN, across) * step(across, STREET_EDGE);
    float paint = max(max(lines, zebra), stop) * step(STREET_MEDIAN + 0.002, across);
    colour = lerp(colour, float3(0.30, 0.31, 0.33), paint * 0.85);
    float yellow = Fill(abs(across - (STREET_MEDIAN + 0.003)) - 0.0016, fp);
    colour = lerp(colour, float3(0.40, 0.30, 0.06), yellow * 0.85);
    mirror = lerp(mirror, 0.30, max(paint, yellow));
    // The median: a low concrete kerb with a row of cyan lamps set in it.
    float median = Fill(across - STREET_MEDIAN, fp);
    float lamp = Fill(length(float2(frac(g.x / 0.06) - 0.5, g.y / 0.06)) - 0.035, fp / 0.06) * median;
    colour = lerp(colour, float3(0.075, 0.078, 0.090), median);
    colour = lerp(colour, float3(0.16, 0.62, 0.78), lamp);
    // The sidewalks beyond the kerbs: square paving, a lighter kerb stone, warm pools of light
    // from the street lamps; and the plaza beyond in larger slabs.
    float walk = Fill(STREET_EDGE - across, fp);
    float2 tile = abs(frac(g / ((across < STREET_WALK) ? 0.02 : 0.045)) - 0.5);
    float joints = 1.0 - (0.35 * Fill(0.04 - (0.5 - max(tile.x, tile.y)), 0.1 + (fp * 25.0)) * saturate((0.006 / fp) - 0.5));
    float3 paving = ((across < STREET_WALK) ? float3(0.070, 0.070, 0.082) : float3(0.058, 0.056, 0.066)) * joints;
    float pool = exp(-(dot(float2(frac(g.x / 0.22) - 0.5, (across - (STREET_EDGE + 0.04)) / 0.22), float2(frac(g.x / 0.22) - 0.5, (across - (STREET_EDGE + 0.04)) / 0.22))) / 0.03);
    paving += float3(0.20, 0.15, 0.09) * pool * step(across, STREET_WALK + 0.03);
    colour = lerp(colour, paving, walk);
    colour = lerp(colour, float3(0.11, 0.11, 0.12), Fill(abs(across - (STREET_EDGE + 0.003)) - 0.003, fp));
    mirror = lerp(mirror, lerp(0.35, 0.86, puddle), walk);
    // The neon of the street round it, and a little of its own warmth back from the lamps.
    colour += tint * 0.05;
    return float4(colour, mirror);
}

// An umbrella over someone walking, seen from above at its point `q` from its middle (radius 1):
// its canopy in panels with a rim and a tip, or clear plastic showing the street through it.
// Returns its colour and how much it covers.
float4 STREET_Umbrella(float2 q, float px, float pick)
{
    float r = length(q);
    float cover = Fill(r - 1.0, px);
    float k = floor(pick * 6.0);
    float3 canvas = (k < 1.0) ? float3(0.50, 0.05, 0.10)
        : (k < 2.0) ? float3(0.06, 0.12, 0.40)
        : (k < 3.0) ? float3(0.55, 0.45, 0.08)
        : (k < 4.0) ? float3(0.03, 0.03, 0.04)
        : float3(0.55, 0.62, 0.70);
    // Eight panels, lit a little differently either side of each rib, and the tip.
    float panel = frac((atan2(q.y, q.x) / TAU) * 8.0);
    canvas *= 0.85 + (0.25 * panel * saturate((0.15 / px) - 0.5));
    canvas = lerp(canvas, canvas * 1.4, Fill(r - 0.12, px));
    // The clear plastic ones let most of the street show through, with a bright rim.
    bool clear = k >= 4.0;
    float rim = Fill(abs(r - 0.94) - 0.05, px);
    canvas = lerp(canvas, float3(0.70, 0.75, 0.82), rim * (clear ? 0.8 : 0.3));
    return float4(canvas, cover * (clear ? lerp(0.30, 1.0, rim) : 1.0));
}

// The street along `n` (looking down, n.y < 0). Returns premultiplied colour and how much it
// covers (the asphalt only partly: the rest is the reflection of what is beyond); `dist` is how
// far away across the ground what was met is, and `light` the light the cars and lamps throw.
float4 STREET_Layer(float3 n, float e, float pixel, float clock, float3 tint, out float dist, out float3 light)
{
    dist = 1.0e4;
    light = float3(0.0, 0.0, 0.0);
    float4 result = float4(0.0, 0.0, 0.0, 0.0);
    [branch]
    if (n.y < -0.004)
    {
        float3 eye = float3(0.0, EYE, 0.0);
        float down = -n.y;
        float level = max(length(n.xz), 1e-4);
        float tg = EYE / down;
        float2 g = n.xz * tg;
        // A screen pixel on the ground, stretched by how slantingly it is seen.
        float fp = pixel * tg / max(down, 0.04);
        float4 ground = STREET_Ground(g, fp, clock, tint);
        // Under each car the street is in its shadow, with the glow of its neon underlights
        // spilling out round it, pink or cyan.
        [branch]
        if (abs(g.y) < STREET_EDGE)
        {
            int k = (int)clamp(floor((abs(g.y) - STREET_MEDIAN) / STREET_LANE), 0.0, 2.0) + ((g.y < 0.0) ? 3 : 0);
            float2 lane = STREET_Lane(k);
            float flow = STREET_Flow(k, clock);
            float cell = floor(((g.x * lane.y) - flow) / STREET_GAP);
            float3 car = STREET_Car(k, cell);
            float2 off = abs(float2((g.x * lane.y) - flow - car.y, g.y - lane.x)) - STREET_CAR;
            float outside = length(max(off, 0.0)) + min(max(off.x, off.y), 0.0);
            float3 under = (Pick(car.z * 977.0, 9u) < 0.5) ? float3(0.85, 0.20, 0.60) : float3(0.15, 0.65, 0.85);
            ground.rgb *= 1.0 - (car.x * 0.75 * Fill(outside - 0.002, 0.006));
            ground.rgb += under * car.x * 0.22 * exp(-max(outside, 0.0) / 0.006) * step(-0.004, outside);
            ground.a *= 1.0 - (car.x * 0.6 * Fill(outside, 0.006));
        }
        float best = tg;
        float3 colour = ground.rgb;
        float cover = 1.0 - (ground.a * (1.0 - (0.45 * down)));
        // The cars: for each lane, the stretch of the ray low enough to meet a car over it, and
        // the cars standing in the cells along that stretch, nearest first.
        float tt = (EYE - STREET_CAR_TOP) / down;
        [loop]
        for (int k = 0; k < 6; k++)
        {
            float2 lane = STREET_Lane(k);
            float flow = STREET_Flow(k, clock);
            float2 span = float2(tt, tg);
            if (abs(n.z) > 1e-4)
            {
                float2 edges = (lane.x + float2(-0.5, 0.5) * STREET_LANE) / n.z;
                span = float2(max(span.x, min(edges.x, edges.y)), min(span.y, max(edges.x, edges.y)));
            }
            else if (abs(lane.x) > 0.5 * STREET_LANE)
            {
                continue;
            }
            if (span.x > span.y)
            {
                continue;
            }
            // Far off the stretch is longer than a cell, so a car can stand wholly inside it. Six
            // cells cover it out to about 1.9 away, past the second ring; farther off the cars are
            // specks in the haze.
            float first_cell = floor(((span.x * n.x * lane.y) - flow) / STREET_GAP);
            float last_cell = floor(((span.y * n.x * lane.y) - flow) / STREET_GAP);
            float way = (last_cell < first_cell) ? -1.0 : 1.0;
            int cells = (int)min(abs(last_cell - first_cell), 5.0) + 1;
            [loop]
            for (int c = 0; c < cells; c++)
            {
                float cell = first_cell + (way * c);
                float3 car = STREET_Car(k, cell);
                if (car.x < 0.5)
                {
                    continue;
                }
                float3 mid = float3(lane.y * (car.y + flow), 0.0, lane.x);
                float px = pixel * span.y;
                float3 o = eye - mid;
                float3 body = STREET_Hull(o, n, 0.5 * px, false);
                float3 cabin = STREET_Hull(o, n, 0.5 * px, true);
                float first = min(body.x, cabin.x);
                if (first < best)
                {
                    float3 hit = (cabin.x < body.x) ? cabin : body;
                    // Its edges catch the light.
                    float3 shade = STREET_CarColour(hit.y, o + (n * hit.x), car.z, tint) + (float3(0.10, 0.11, 0.14) * (1.0 - saturate(hit.z / 0.0022)));
                    float soft = saturate(hit.z / px);
                    // Under the cabin's lower edge the body is behind it, not the street.
                    float3 under = ((cabin.x < body.x) && (body.x < 1.0e4)) ? STREET_CarColour(body.y, o + (n * body.x), car.z, tint) : colour;
                    colour = lerp(under, shade, soft);
                    cover = lerp(cover, 1.0, max(soft, (body.x < 1.0e4) ? saturate(body.z / px) : 0.0));
                    best = first;
                    // Its light bars light the wet street round it a little.
                    light += float3(0.80, 0.86, 0.92) * 0.012;
                }
                // The cars in a lane never overlap, so the first met hides those beyond it.
                if (first < 1.0e4)
                {
                    break;
                }
            }
        }
        // People walking under umbrellas, on the sidewalks and the crossings, drifting to and
        // fro: each in a cell of a grid on the plane their umbrellas are at.
        float tu = (EYE - STREET_BRELLA_Y) / down;
        [branch]
        if (tu < best)
        {
            float2 u = n.xz * tu;
            float side = abs(u.y);
            bool walkway = (side > STREET_EDGE + 0.008) && (side < STREET_WALK + 0.02);
            bool crossing = (abs(abs(u.x) - STREET_CROSS) < 0.03) && (side < STREET_EDGE);
            float drift = (Ease(clock) - 0.5) * 0.05;
            // Along the sidewalks they walk along x; on the crossings, across.
            float2 w = walkway ? float2(u.x + (drift * sign(u.y)), side) : float2(side + drift, abs(u.x));
            float2 grid = floor(w / 0.032);
            float id = dot(grid, float2(1.0, 57.0)) + 9000.0;
            float2 at = (grid + 0.5 + (0.25 * float2(Pick(id, 4u) - 0.5, Pick(id, 5u) - 0.5))) * 0.032;
            float bob = 0.0008 * sin((Ease(clock) * TAU * 3.0) + (Pick(id, 6u) * TAU));
            float4 brella = STREET_Umbrella((w - at) / (STREET_BRELLA_R + bob), pixel * tu / (STREET_BRELLA_R * down), Pick(id, 7u));
            brella.a *= step(Pick(id, 8u), walkway ? 0.55 : 0.40) * ((walkway || crossing) ? 1.0 : 0.0);
            colour = lerp(colour, brella.rgb + (tint * 0.04), brella.a);
            cover = lerp(cover, 1.0, brella.a);
            best = (brella.a > 0.5) ? tu : best;
        }
        // Lost in the wet air with distance, and gone out beyond the city.
        float far_ = best * level;
        colour = lerp(colour, HAZE * 0.5, saturate(far_ * 0.06));
        result = float4(colour * cover, cover) * (1.0 - smoothstep(4.0, 7.0, far_));
        dist = far_;
    }
    return result;
}
