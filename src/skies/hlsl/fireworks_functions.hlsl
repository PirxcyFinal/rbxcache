// Fireworks: a harbour at night. A dark city lines the far shore, towers and blocks in silhouette
// with a few warm windows lit, and a suspension bridge strung with lamps spans the harbour mouth.
// Fireworks burst round the sky, peonies, rings, gold willows and glitter, and leave faint puffs
// of smoke hanging where they went off, lit from below. The calm water gives it all back.
// The sky clock swings to and fro, so each burst is tied to its own stretch of it (see Burst).

static const float TAU = 6.2831853;
static const float PI = 3.14159265;

float Hash1(float x) { return frac(sin(x * 127.1) * 43758.5453); }
float Hash2(float2 p) { return frac(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }
float Hash3(float3 p) { return frac(sin(dot(p, float3(127.1, 311.7, 74.7))) * 43758.5453); }

// A random number 0 to 1 for burst `k`, one for each `salt`, worked in whole numbers so every
// graphics card picks the same bursts in the same places.
float Rand(float k, uint salt)
{
    uint x = (uint(k) * 747796405u) + (salt * 2891336453u) + 12345u;
    x = ((x >> ((x >> 28u) + 4u)) ^ x) * 277803737u;
    x = (x >> 22u) ^ x;
    return float(x) * (1.0 / 4294967296.0);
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

// Three layers of noise, 0 to 1.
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
    return sum / 0.875;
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
    return a - (TAU * floor((a + PI) / TAU));
}

// How far point `p` is from the segment `a` to `b`, squared, and how far along it the nearest
// point lies (0 at `a`, 1 at `b`).
float Segment(float2 p, float2 a, float2 b, out float along)
{
    float2 ab = b - a;
    along = saturate(dot(p - a, ab) / max(dot(ab, ab), 1e-12));
    float2 d = (p - a) - (ab * along);
    return dot(d, d);
}

// ---------------------------------------------------------------------------------------------
// The far shore.

// The bearing of the harbour mouth, which the bridge spans, and half the bridge's main span.
static const float BRIDGE_AT = 2.55;
static const float BRIDGE_HALF = 0.20;

// How built up the far shore is on bearing `phi`: low blocks all round, a downtown of towers on
// one bearing and a smaller cluster on another, and open water under the bridge.
float Town(float phi)
{
    float downtown = pow(saturate(0.5 + (0.5 * cos(phi - 0.9))), 6.0);
    float cluster = 0.55 * pow(saturate(0.5 + (0.5 * cos(phi + 1.9))), 14.0);
    float mouth = 1.0 - smoothstep(BRIDGE_HALF * 1.15, BRIDGE_HALF * 2.0, abs(Wrap(phi - BRIDGE_AT)));
    return (0.22 + downtown + cluster) * (1.0 - mouth);
}

// The night sky before anything is in it: deep blue overhead, the city's light warming it low
// down, most over downtown.
float3 NightSky(float phi, float e)
{
    float up = saturate(sin(e));
    float town = saturate(Town(phi));
    float3 low = lerp(float3(0.11, 0.075, 0.11), float3(0.20, 0.115, 0.09), town);
    float3 sky = lerp(low, float3(0.060, 0.066, 0.14), smoothstep(0.0, 0.22, up));
    return lerp(sky, float3(0.022, 0.029, 0.072), smoothstep(0.18, 0.95, up));
}

// One row of buildings round the far shore, one to each of `cells` places round the horizon.
// `low` is how tall the plain blocks are and `high` how much taller downtown's towers reach, in
// radians; `gap` how much room is left between neighbours. Lit windows are drawn when `windows`
// is above zero. Returns the row's colour in .rgb and how much of the point it covers in .a.
float4 Skyline(float phi, float e, float pixel, float cells, float row, float low, float high, float gap, float3 body, float windows)
{
    float at = ((phi / TAU) + 0.5) * cells;
    float slot = floor(at);
    float id = fmod(slot, cells) + (row * 211.0);
    float x = frac(at);
    float width = TAU / cells;
    // Height is worked out at the middle of the place, so a building has one height across it.
    float town = Town((((slot + 0.5) / cells) - 0.5) * TAU);
    float tall = ((low * (0.4 + Hash1(id + 5.3))) + (high * town * town * pow(saturate(Hash1(id + 3.1)), 1.4))) * smoothstep(0.03, 0.12, town);
    float l = 0.02 + (gap * 0.26 * Hash1(id + 0.7));
    float r = 0.98 - (gap * 0.26 * Hash1(id + 1.9));
    float across = max(l - x, x - r) * width;
    float shape = Hash1(id + 4.3);
    // A plain block; or one set back near the top; or a tower narrowing to a slim crown.
    float d = max(across, e - tall);
    if (shape < 0.35)
    {
        float cut = (r - l) * 0.2;
        d = min(max(across, e - (tall * 0.72)), max(max(l + cut - x, x - r + cut) * width, e - tall));
    }
    else if ((shape < 0.55) && (tall > 0.03))
    {
        float cut = (r - l) * 0.16;
        float crown = (r - l) * 0.36;
        d = min(min(max(across, e - (tall * 0.80)), max(max(l + cut - x, x - r + cut) * width, e - (tall * 0.92))),
                max(max(l + crown - x, x - r + crown) * width, e - tall));
    }
    float cover = Fill(d, pixel);
    // A little lighter toward the foot, from the streets.
    float3 colour = body * (1.0 + (0.7 * saturate(1.0 - (e / max(tall, 0.001)))));
    if (windows > 0.0)
    {
        // A grid of windows, a few lit warm and fewer cool. Each pane is drawn sharp while it is
        // a few pixels across and as its average once smaller, so a far one does not shimmer.
        float2 pane = float2(0.0030, 0.0034);
        float2 local = float2((x - l) * width, e) / pane;
        float2 cell = floor(local);
        float2 f = frac(local);
        float3 wid = float3(cell, id);
        float lit = step(Hash3(wid), windows * lerp(0.06, 0.20, saturate(town)));
        float frame = Fill(max(max(0.28 - f.x, f.x - 0.72), max(0.25 - f.y, f.y - 0.70)) * pane.x, pixel * 0.7);
        frame = lerp(0.20, frame, saturate(((pane.x / pixel) - 1.5) / 2.0));
        float cols = floor(((r - l) * width) / pane.x);
        float room = step(1.0, cell.x) * step(cell.x, cols - 2.0) * step(1.0, cell.y) * step(cell.y, floor(tall / pane.y) - 2.0);
        float3 light = lerp(float3(1.00, 0.66, 0.34), float3(0.80, 0.88, 1.00), step(0.82, Hash3(wid + 3.7)));
        colour = lerp(colour, light * (0.30 + (0.35 * Hash3(wid + 9.1))), frame * room * lit);
        // A few of the tallest towers carry a mast with a red lamp on top.
        float mast = step(0.060, tall) * step(Hash1(id + 8.8), 0.6);
        float middle = (l + r) * 0.5;
        float top = tall + 0.012;
        float pole = Fill(max((abs(x - middle) * width) - 0.0004, max(e - top, tall - 0.001 - e)), pixel) * mast;
        cover = max(cover, pole);
        float2 tip = float2((x - middle) * width, e - top);
        float lamp = exp(-dot(tip, tip) / (pixel * pixel * 1.5)) * mast;
        colour = lerp(colour, float3(0.95, 0.14, 0.10) * 0.8, saturate(lamp * 1.3));
        cover = max(cover, lamp);
    }
    return float4(colour, cover);
}

// The suspension bridge across the harbour mouth: two towers standing in the water, the deck,
// and the main cables hung between the tower tops, with lamps along the deck and the cables.
// Returns its colour in .rgb and how much it covers in .a.
float4 Bridge(float phi, float e, float pixel)
{
    float x = Wrap(phi - BRIDGE_AT) / BRIDGE_HALF;   // the towers stand at -1 and 1
    float ends = 1.65;
    if ((abs(x) > ends + 0.1) || (e > 0.09))
    {
        return float4(0.0, 0.0, 0.0, 0.0);
    }
    float3 steel = float3(0.014, 0.016, 0.028);
    float3 lamp_colour = float3(1.0, 0.82, 0.55);
    float deck = 0.013;
    float top = 0.072;
    float ax = abs(x);
    // The deck and the towers.
    float cover = Fill(max(abs(e - deck) - 0.0009, ax - ends), pixel);
    float tower = Fill(max((abs(ax - 1.0) * BRIDGE_HALF) - 0.0011, e - top), pixel);
    float beam = Fill(max((abs(ax - 1.0) * BRIDGE_HALF) - 0.0011, abs(e - (top - 0.012)) - 0.0006), pixel);
    cover = max(cover, max(tower, beam));
    // The main cable sags between the tower tops nearly to the deck, and runs down from them to
    // the deck at each end. Its distance is measured across the curve, not straight up.
    float side = saturate((ax - 1.0) / (ends - 1.0));
    float hang = (ax < 1.0) ? (deck + 0.0015 + ((top - deck - 0.0015) * ax * ax)) : (lerp(top, deck, side) - (0.012 * side * (1.0 - side)));
    float slope = (ax < 1.0) ? (2.0 * (top - deck) * ax / BRIDGE_HALF) : ((top - deck + (0.012 * (1.0 - (2.0 * side)))) / ((ends - 1.0) * BRIDGE_HALF));
    float cable = Fill((abs(e - hang) / sqrt(1.0 + (slope * slope))) - 0.00025, pixel) * step(ax, ends);
    cover = max(cover, cable * 0.85);
    float3 colour = steel;
    // Lamps along the deck, and a string of them along the main span's cable.
    float step_ = 0.05;
    float near_x = (round(x / step_) * step_);
    float2 d_deck = float2((x - near_x) * BRIDGE_HALF, e - (deck + 0.0012));
    float lamps = exp(-dot(d_deck, d_deck) / (pixel * pixel * 1.2)) * step(abs(near_x), ends);
    float cx = round(x / 0.1) * 0.1;
    float ch = deck + 0.0015 + ((top - deck - 0.0015) * cx * cx);
    float2 d_cable = float2((x - cx) * BRIDGE_HALF, e - ch);
    lamps += 0.8 * exp(-dot(d_cable, d_cable) / (pixel * pixel * 1.2)) * step(abs(cx), 0.95);
    // A red lamp on each tower top.
    float2 d_top = float2((ax - 1.0) * BRIDGE_HALF, e - (top + 0.0012));
    float red = exp(-dot(d_top, d_top) / (pixel * pixel * 1.5));
    colour = lerp(colour, lamp_colour * 0.75, saturate(lamps));
    colour = lerp(colour, float3(0.95, 0.14, 0.10) * 0.8, saturate(red * 1.3));
    return float4(colour, max(cover, saturate(max(lamps, red))));
}

// A row of lamps along the waterfront at the foot of the city.
float Quay(float phi, float e, float pixel)
{
    float cells = 1600.0;
    float at = ((phi / TAU) + 0.5) * cells;
    float slot = floor(at);
    float town = Town((((slot + 0.5) / cells) - 0.5) * TAU);
    float2 d = float2((frac(at) - 0.5) * (TAU / cells), e - 0.0012);
    return exp(-dot(d, d) / (pixel * pixel * 1.1)) * step(Hash1(slot + 0.37), 0.16) * (0.4 + (0.6 * Hash1(slot + 5.1))) * smoothstep(0.05, 0.15, town);
}

// A sprinkle of faint stars, few and dim through the city's light. The sky is cut into rings
// `band` high, each cut into as many cells as fit round it; a share `chance` of the cells hold a
// star, drawn about a pixel across so it does not sparkle as the view turns.
float Stars(float phi, float e, float pixel, float clock, float band, float chance)
{
    float row = floor(e / band);
    float ring = (row + 0.5) * band;
    float slots = max(1.0, floor((TAU * cos(clamp(ring, -1.55, 1.55))) / band));
    float slot_width = TAU / slots;
    float at = (phi + PI) / slot_width;
    float3 id = float3(fmod(floor(at), slots), row, 7.0);
    float2 local = float2(frac(at), frac(e / band));
    float2 extent = float2(slot_width * max(cos(e), 0.02), band);
    float2 centre = 0.3 + (0.4 * float2(Hash3(id), Hash3(id + 7.1)));
    float2 d = (local - centre) * extent;
    float core = exp(-dot(d, d) / (pixel * pixel));
    float twinkle = 0.75 + (0.25 * cos((Hash3(id + 9.9) * TAU) + (TAU * Ease(clock) * (1.0 + (2.0 * Hash3(id + 5.5))))));
    return step(Hash3(id + 21.3), chance) * core * twinkle * (0.15 + (0.35 * Hash3(id + 3.3)));
}

// ---------------------------------------------------------------------------------------------
// The fireworks.
//
// Each burst has its own stretch of the clock. While the clock runs up through the start of it
// the shell climbs as a faint streak; at its moment it bursts, the stars fly out and the air
// slows them, they sag under gravity, dim and go out, all within its life on the clock. On the
// way back down the clock plays the same burst backward. So that it does not look like a
// firework falling in on itself, the stars light up only as they leave the middle and are at
// their brightest once they are well spread: played backward the burst fades in where it hangs
// and dims away as it shrinks, rather than gathering into a bright point. The bursts go off in
// the lower two thirds of the clock, which it runs through quickly and seldom turns in, so on
// Roblox's clock only about one showing in ten turns back while it is still bright.

static const float PEONY = 0.0;
static const float RING = 1.0;
static const float WILLOW = 2.0;
static const float GLITTER = 3.0;

// How long the shell climbs, in clock.
static const float CLIMB = 0.05;

// One of the three colours.
float3 Pick(float i)
{
    return (i < 1.0) ? COLOUR_A : ((i < 2.0) ? COLOUR_B : COLOUR_C);
}

// How much of its full spread a star has reached `s` of the way through the burst's life: it
// leaves the shell fast and the air slows it, so most of the opening is over early.
float Open(float s, float tau)
{
    return 1.0 - exp(-max(s, 0.0) / tau);
}

// Which of the three colours burst k takes: willows the third (gold, as they are), the rest
// mostly the first and second in turn, now and then the third.
float Colour(float k, float kind)
{
    return ((kind == WILLOW) || (Rand(k, 1u) < 0.2)) ? 2.0 : fmod(k, 2.0);
}

// How far a burst's stars sag by the end of its life, in units of how far they fly.
float Sag(float kind)
{
    return (kind == WILLOW) ? 1.2 : ((kind == GLITTER) ? 0.8 : ((kind == RING) ? 0.25 : 0.35));
}

// The bearing of burst k: round the sky by the golden angle from the one before.
float2 Heading(float k)
{
    float bearing = frac((k * 0.618034) + 0.13) * TAU;
    return float2(cos(bearing), sin(bearing));
}

// Burst k of `count`, seen from direction `n`. Bursts go round the sky by the golden angle, so
// each is well round from the one before it, 15 to 50 degrees up; their moments come along the
// clock in the same order, so two bursts near each other in the sky are far apart on the clock.
//   q       the point against the burst's middle, across and up, in radians
//   kind    PEONY, RING, WILLOW or GLITTER
//   R       how far its stars fly, in radians
//   c0      the moment on the clock it bursts, and `life` how long it lasts after
//   heading the cosine and sine of its bearing
void Shell(float k, float count, float3 n, float2 heading, out float2 q, out float kind, out float R, out float c0, out float life)
{
    float el = radians(15.0 + (35.0 * Rand(k, 6u)));
    float3 centre = float3(cos(el) * heading.x, sin(el), cos(el) * heading.y);
    float3 right = float3(-heading.y, 0.0, heading.x);
    float3 upward = float3(-sin(el) * heading.x, cos(el), -sin(el) * heading.y);
    q = (dot(n, centre) > 0.0) ? float2(dot(n, right), dot(n, upward)) : float2(10.0, 10.0);
    float pick = Rand(k, 7u);
    kind = (pick < 0.34) ? PEONY : ((pick < 0.56) ? RING : ((pick < 0.80) ? WILLOW : GLITTER));
    R = SIZE * lerp(0.09, 0.15, Rand(k, 8u)) * ((kind == WILLOW) ? 1.1 : 1.0);
    c0 = 0.08 + (0.64 * (k + 0.5 + (0.6 * (Rand(k, 9u) - 0.5))) / max(count, 1.0));
    life = (kind == WILLOW) ? 0.30 : ((kind == RING) ? 0.17 : ((kind == GLITTER) ? 0.22 : 0.20));
}

// The stars of burst k, `s` of the way through its life, at `q`. `squash` scales distances up
// and down: in the water each star is drawn out downward, as ripples spread it.
float3 Sparks(float2 q, float pixel, float clock, float squash, float k, float kind, float R, float s)
{
    float count = (kind == RING) ? 40.0 : ((kind == WILLOW) ? 32.0 : ((kind == GLITTER) ? 40.0 : 56.0));
    float tau = (kind == WILLOW) ? 0.10 : 0.07;
    float tail = (kind == WILLOW) ? 0.45 : ((kind == GLITTER) ? 0.40 : ((kind == RING) ? 0.06 : 0.12));
    float pieces = (kind == WILLOW) ? 4.0 : 1.0;
    float sag = Sag(kind) * R;
    float droop = sag * s * s;
    float tilt = lerp(0.3, 1.2, Rand(k, 4u));
    float ct = cos(tilt);
    float st = sin(tilt);
    // The stars go round the burst by a fixed turn each, so rather than work out each angle
    // afresh the last one is turned on: by the golden angle for a ball, evenly for a ring.
    float turn = (kind == RING) ? (TAU / count) : 2.3999632;
    float2 by = float2(cos(turn), sin(turn));
    float spin = Rand(k, 3u) * TAU;
    float2 round_ = float2(cos(spin), sin(spin));
    // The whole burst leans a little one way or the other.
    float lean = (Rand(k, 10u) - 0.5) * 2.0;
    float2 roll = float2(cos(lean), sin(lean));
    float colour = Colour(k, kind);
    // Most peonies hold a smaller ball of another colour inside.
    float inner = ((kind == PEONY) && (Rand(k, 5u) < 0.6)) ? fmod(colour + 1.0 + floor(Rand(k, 2u) * 2.0), 3.0) : -1.0;
    // The stars light as they leave the middle, and the light of the burst fades as it goes on.
    float lit = smoothstep(0.015, 0.09, s) * (1.0 - (0.45 * s));
    float3 light = float3(0.0, 0.0, 0.0);
    [loop]
    for (float j = 0.0; j < count; j += 1.0)
    {
        float h = Hash1((j * 1.731) + (k * 17.31));
        // Where the star flies, seen from here: a ball of them, or for a ring a circle at a slant.
        float2 dir;
        if (kind == RING)
        {
            // A little out of step round the ring, so it is not too even.
            float jog = 0.3 * h * turn;
            dir = float2(round_.x - (jog * round_.y), (round_.y + (jog * round_.x)) * ct);
        }
        else
        {
            float z = 1.0 - (((2.0 * j) + 1.0) / count);
            float rad = sqrt(saturate(1.0 - (z * z)));
            dir = float2(rad * round_.x, (rad * round_.y * ct) - (z * st));
        }
        round_ = float2((round_.x * by.x) - (round_.y * by.y), (round_.x * by.y) + (round_.y * by.x));
        bool core_star = (inner >= 0.0) && (fmod(j, 4.0) < 0.5);
        dir = float2((dir.x * roll.x) - (dir.y * roll.y), (dir.x * roll.y) + (dir.y * roll.x)) * (R * (1.0 - (0.12 * h)) * (core_star ? 0.45 : 1.0));
        // Each star burns out at its own time near the end.
        float out_ = lerp(0.72, 1.0, frac(h * 91.7));
        float fade = lit * (1.0 - smoothstep(out_ * 0.55, out_, s));
        float opened = Open(s, tau);
        float2 head = (dir * opened) - float2(0.0, droop);
        // Most stars are nowhere near this point: a box round the star and its trail says so
        // before any of the drawing is worked out. A star flying upward bows above both ends.
        float oldest_s = max(s - tail, 0.0);
        float oldest_open = Open(oldest_s, tau);
        float2 oldest = (dir * oldest_open) - float2(0.0, sag * oldest_s * oldest_s);
        float2 lo = min(head, oldest);
        float2 hi = max(head, oldest);
        hi.y += max(dir.y, 0.0) * (opened - oldest_open);
        float2 outside = max(lo - q, q - hi) * float2(1.0, squash);
        if ((fade <= 0.0) || (max(outside.x, outside.y) > 7.0 * pixel))
        {
            continue;
        }
        // The trail behind it: where it has been over the last `tail` of the life, fading toward
        // the oldest end. A willow's long trail bends from its flight out into its fall, so it is
        // drawn in several pieces.
        float2 p = q * float2(1.0, squash);
        float streak = 0.0;
        float2 newer = head * float2(1.0, squash);
        float newer_w = 0.0;
        for (float g = 1.0; g <= pieces; g += 1.0)
        {
            float w = g / pieces;
            float so = max(s - (tail * w), 0.0);
            float2 older = ((dir * Open(so, tau)) - float2(0.0, sag * so * so)) * float2(1.0, squash);
            float along;
            float d = Segment(p, older, newer, along);
            // Fresher toward the head; and none of it near the middle, where the stars had not
            // yet lit.
            float then = s - (tail * lerp(w, newer_w, along));
            float fresh = lerp(1.0 - w, 1.0 - newer_w, along) * smoothstep(0.015, 0.09, then);
            if (kind == GLITTER)
            {
                // Glitter sheds sparks that hang where they fell off and flash on and off as the
                // clock moves: dots fixed along the path, each lit or not at each step of the clock.
                float dot_at = then * 35.0;
                float on = step(0.55, Hash1((j * 3.1) + (floor(dot_at) * 1.37) + (floor(clock * 40.0) * 0.37) + k));
                fresh *= 1.6 * on * (1.0 - abs((frac(dot_at) * 2.0) - 1.0));
            }
            streak = max(streak, exp(-d / (pixel * pixel * 0.9)) * fresh * fresh);
            newer = older;
            newer_w = w;
        }
        // The star itself: a small bright point with a tight halo, white hot as it bursts and
        // its own colour after.
        float2 dh = p - (head * float2(1.0, squash));
        float r2 = dot(dh, dh);
        float spark = exp(-r2 / (pixel * pixel * 1.3)) + (0.07 * exp(-sqrt(r2) / (pixel * 2.5)));
        float3 tint = Pick(core_star ? inner : colour);
        if (kind == GLITTER)
        {
            // Glitter crackles: each star flicks brighter and dimmer as the clock moves.
            spark *= 0.45 + (0.55 * step(0.4, Hash1((j * 3.1) + (k * 1.7) + (floor(clock * 40.0) * 0.37))));
            tint = lerp(tint, float3(1.0, 0.92, 0.75), 0.6);
        }
        float3 star = lerp(float3(1.0, 0.95, 0.86), tint, smoothstep(0.04, 0.35, s));
        // A willow is all trail: dim heads trailing long gold strands.
        spark *= (kind == WILLOW) ? 0.55 : 1.0;
        light += fade * ((star * spark) + (tint * streak * ((kind == WILLOW) ? 0.40 : 0.35)));
    }
    return light;
}

// All the bursts, at direction `n`. Returns the stars' light; `glow` gets the light the bursts
// cast on the smoke round them, and `puffs` how near the point is to where bursts go off, where
// their smoke hangs. The stars of at most two bursts are drawn at any point (bursts near each
// other in the sky are far apart on the clock); they are found first and drawn after, so the
// work for the stars is not nested inside the loop over every burst.
float3 Fireworks(float3 n, float pixel, float clock, float squash, out float3 glow, out float puffs)
{
    float3 light = float3(0.0, 0.0, 0.0);
    glow = float3(0.0, 0.0, 0.0);
    puffs = 0.0;
    float count = clamp(round(12.0 * BURSTS), 0.0, 24.0);
    float first = -1.0;
    float second = -1.0;
    // Each bearing is the last turned on by the golden angle.
    float2 heading = Heading(0.0);
    float2 by = float2(cos(0.618034 * TAU), sin(0.618034 * TAU));
    [loop]
    for (float k = 0.0; k < count; k += 1.0)
    {
        float2 q;
        float kind;
        float R;
        float c0;
        float life;
        Shell(k, count, n, heading, q, kind, R, c0, life);
        heading = float2((heading.x * by.x) - (heading.y * by.y), (heading.x * by.y) + (heading.y * by.x));
        // Its smoke hangs a little below where it burst.
        float2 qs = (q + float2(0.0, 0.45 * R)) * float2(0.8, 1.2);
        puffs += exp(-dot(qs, qs) / (R * R * 2.5));
#if !ENV
        float s = (clock - c0) / life;
        float climb = 1.0 + ((clock - c0) / CLIMB);
        [branch]
        if ((climb > 0.0) && (s < 1.0))
        {
            if (s < 0.0)
            {
                // The shell climbing: a faint streak rising to where it will burst, slowing as it
                // nears the top, and fading as it slows.
                float c = saturate(climb);
                float cb = max(c - 0.30, 0.0);
                float along;
                float d = Segment(q * float2(1.0, squash), float2(0.002 * sin((cb * 6.0) + k), -0.14 * (1.0 - cb) * (1.0 - cb) * squash),
                                  float2(0.002 * sin((c * 6.0) + k), -0.14 * (1.0 - c) * (1.0 - c) * squash), along);
                float bright = 0.35 * smoothstep(0.0, 0.2, c) * (1.0 - smoothstep(0.75, 1.0, c));
                light += float3(1.0, 0.80, 0.55) * bright * exp(-d / (pixel * pixel * 0.8)) * along;
            }
            else
            {
                float env = smoothstep(0.02, 0.10, s) * (1.0 - s) * (1.0 - s);
                float2 qg = q * float2(1.0, squash);
                glow += Pick(Colour(k, kind)) * env * exp(-dot(qg, qg) / (R * R * 2.5));
                float droop = Sag(kind) * R * s * s;
                float2 middle = q + float2(0.0, droop);
                float reach = (R * 1.15) + droop + (8.0 * pixel / squash);
                if (dot(middle, middle) < reach * reach)
                {
                    second = (first >= 0.0) ? k : second;
                    first = (first >= 0.0) ? first : k;
                }
            }
        }
#endif
    }
#if !ENV
    [loop]
    for (int slot = 0; slot < 2; slot++)
    {
        float k = (slot == 0) ? first : second;
        [branch]
        if (k >= 0.0)
        {
            float2 q;
            float kind;
            float R;
            float c0;
            float life;
            Shell(k, count, n, Heading(k), q, kind, R, c0, life);
            light += Sparks(q, pixel, clock, squash, k, kind, R, (clock - c0) / life);
        }
    }
#endif
    return light;
}

// ---------------------------------------------------------------------------------------------

// What the scene shows at direction `n` (phi, e), e at or above zero. `below` is 1 when this is
// the water giving it back.
float3 Scene(float3 n, float phi, float e, float pixel, float clock, float below)
{
    float3 sky = NightSky(phi, e);
#if !ENV
    if (below < 0.5)
    {
        sky += Stars(phi, e, pixel, clock, 0.035, 0.10) * float3(0.85, 0.88, 1.0) * smoothstep(0.25, 0.7, e);
    }
#endif
    // In the water each light is drawn out downward, as ripples spread it.
    float squash = lerp(1.0, 0.6, below);
    float3 glow;
    float puffs;
    float3 sparks = Fireworks(n, pixel, clock, squash, glow, puffs);

    // The smoke: puffs of noise where the bursts go off, drifting a little to and fro with the
    // clock, and a thin haze of it between them where smoke from earlier ones has spread. It is
    // lit from below, by the city low down and by any burst going off near it, and most on its
    // underside, where the broad shape of the smoke is thicker just above than here.
    float spread = 0.25 * smoothstep(0.12, 0.35, e) * (1.0 - smoothstep(0.75, 1.1, e));
    float amount = saturate(puffs + spread) * SMOKE;
    float3 city = lerp(float3(0.10, 0.075, 0.10), float3(0.22, 0.13, 0.09), saturate(Town(phi))) * (1.0 - smoothstep(0.1, 0.9, e));
    // In the water, where it is dim and broken by ripples, it is only a faint even haze.
    sky = lerp(sky, float3(0.050, 0.050, 0.068) + city, amount * 0.12 * below);
    [branch]
    if ((amount > 0.01) && (below < 0.5))
    {
        float3 wind = float3(0.9, 0.1, 0.5) * ((Ease(clock) - 0.5) * 0.30);
        float3 p = (n * 7.0) + wind;
        float broad = Noise3(p);
        float here = ((0.6 * broad) + (0.4 * Noise3((p * 2.37) + 19.19)));
        float under = saturate(0.5 + ((Noise3(p + float3(0.0, 0.25, 0.0)) - broad) * 3.0));
        float density = smoothstep(0.40, 0.72, here) * amount;
        float3 smoke = float3(0.050, 0.050, 0.068) + (city * (0.5 + (1.0 * under))) + (glow * 0.25 * (0.4 + (0.6 * under)));
        sky = lerp(sky, smoke, saturate(density * 0.75));
    }
    sky += sparks;
    // The water takes a little of a burst's light too.
    sky += glow * 0.03 * below;

    // The far shore, far row to near, then the bridge in front.
    [branch]
    if (e < 0.16)
    {
        float4 far_ = Skyline(phi + 0.0021, e, pixel, 300.0, 1.0, 0.006, 0.040, 0.3, float3(0.040, 0.040, 0.065), 0.0);
        sky = lerp(sky, lerp(far_.rgb, NightSky(phi, 0.0), 0.35), far_.a);
#if ENV
        // Reflections leave out the windows and lamps.
        float lights = 0.0;
#else
        float lights = 1.0;
#endif
        float4 mid = Skyline(phi + 0.0137, e, pixel, 210.0, 2.0, 0.007, 0.060, 0.6, float3(0.026, 0.027, 0.045), 0.5 * lights);
        sky = lerp(sky, mid.rgb, mid.a);
        float4 near_ = Skyline(phi, e, pixel, 130.0, 3.0, 0.008, 0.095, 1.0, float3(0.014, 0.015, 0.027), lights);
        sky = lerp(sky, near_.rgb, near_.a);
        float4 bridge = Bridge(phi, e, pixel);
        sky = lerp(sky, bridge.rgb, bridge.a);
        sky += float3(1.0, 0.75, 0.45) * 0.55 * Quay(phi, e, pixel) * lights;
    }
    return sky;
}
