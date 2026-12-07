// Neo Tokyo: a city at night all round, close by, in a light rain. These follow the rain's
// functions and the glyph table in the same shader, so Hash1, Hash2, Hash3, Noise2, Cloud,
// Downpour, GLYPH_DATA, WORDS and WORD_TEXT come from there.
//
// Two rings of buildings stand round the viewer, one close and one a street behind, drawn as
// facades in perspective: a point on a facade `D` away and `h` above the eye shows at elevation
// atan(h / D), so the floors crowd together toward the tops, as they do looking up at a real
// building. Behind them, low rows of distant buildings run along the horizon.

static const float TAU = 6.2831853;
static const float PI = 3.14159265;
// How high the eye is above the street, in the units the buildings are measured in (the
// nearest ring stands 0.7 of them away).
static const float EYE = 0.05;
// The ground floor's height, the shops' floor, in the same units.
static const float GROUND = 0.085;
// The purple of the city's haze, which the mist low in the streets takes on.
static const float3 HAZE = float3(0.27, 0.10, 0.25);

// The sky clock eased to a stop at both ends, so nothing driven by it jerks where it turns at zero.
float Ease(float clock)
{
    float c = saturate(clock);
    return c * c * (3.0 - (2.0 * c));
}

// Neon colours: pink, green, cyan, violet, amber, red. The eye takes green and cyan for far
// brighter than pink or red at the same strength, and in game the bloom made them glare, so
// those are held down to look about as bright as the rest.
float3 Neon(float pick)
{
    float k = floor(pick * 6.0);
    return (k < 1.0) ? float3(1.00, 0.26, 0.62)
        : (k < 2.0) ? float3(0.28, 0.76, 0.42)
        : (k < 3.0) ? float3(0.20, 0.70, 0.92)
        : (k < 4.0) ? float3(0.66, 0.38, 1.00)
        : (k < 5.0) ? float3(0.95, 0.58, 0.20)
        : float3(1.00, 0.24, 0.28);
}

// How much of a point a soft-edged shape covers: `d` is how far inside the shape the point is,
// below zero outside, and `edge` is how wide the soft edge is.
float Inside(float d, float edge)
{
    return smoothstep(-edge, edge, d);
}

// Integer hashing. The sine hash the far rows use clumps for large numbers, and the near
// buildings have many, so their choices come from here.
uint Mix(uint x)
{
    x ^= x >> 16;
    x *= 0x7feb352du;
    x ^= x >> 15;
    x *= 0x846ca68bu;
    x ^= x >> 16;
    return x;
}

// A number from 0 to 1 for one of a thing's choices; `salt` says which.
float Pick(float id, uint salt)
{
    return (float)(Mix(((uint)id * 747796405u) + (salt * 2891336453u)) & 0xffffffu) / 16777216.0;
}

// The same for one window, floor or other cell of a building.
float Pick3(float2 cell, float id, uint salt)
{
    uint x = Mix(((uint)((int)id) * 747796405u) + (salt * 2891336453u));
    x = Mix(x ^ ((uint)((int)cell.x) * 2246822519u));
    x = Mix(x ^ ((uint)((int)cell.y) * 3266489917u));
    return (float)(x & 0xffffffu) / 16777216.0;
}

// A box (left, right, bottom, top). One with its bottom above its top holds nothing.
static const float4 NO_BOX = float4(0.0, 0.0, 1.0, -1.0);

// How much of box `box` covers point `p`, with an edge a screen pixel wide: `aa` is how long a
// screen pixel is across and up, in the same units as `p`.
float BoxCover(float2 p, float4 box, float2 aa)
{
    float2 d = min(p - box.xz, box.yw - p) / aa;
    return saturate(0.5 + min(d.x, d.y));
}

// How deep inside a box a point is; below zero outside.
float BoxDepth(float2 p, float4 box)
{
    float2 d = min(p - box.xz, box.yw - p);
    return min(d.x, d.y);
}

// How far outside a box a point is; 0 inside.
float BoxOutside(float2 p, float4 box)
{
    return length(max(max(box.xz - p, p - box.yw), 0.0));
}

// How brightly a sign burns. Most burn steadily; now and then one buzzes for a beat, dropping
// out for a moment at a time the way a failing neon tube does.
float Hum(float id, float clock)
{
    float beat = (Ease(clock) * 4.0) + Pick(id, 155u);
    float buzzing = step(Pick(id + (floor(beat) * 977.0), 33u), 0.16);
    float stutter = step(Pick(id + (floor(beat * 5.0) * 131.0), 44u), 0.45);
    return 1.0 - (buzzing * stutter * 0.75);
}

// The red light on a mast, blinking slowly: 0 to 1.
float Beacon(float id, float clock)
{
    float beat = frac((Ease(clock) * 2.0) + Pick(id, 202u));
    return smoothstep(0.30, 0.42, beat) * (1.0 - smoothstep(0.62, 0.80, beat));
}

// A light that now and then goes on or off; `lit` is how it starts. It keeps its own beat on
// the eased clock and on a few beats it changes, crossfading over the end of the beat, so the
// city's lights come and go softly rather than blinking. `id` should be a whole number.
float Switching(float id, float clock, float lit)
{
    float beat = (Ease(clock) * 3.0 * (0.6 + (0.8 * Pick(id, 55u)))) + Pick(id, 66u);
    float here = floor(beat);
    float a = (Pick(id + (here * 7.0), 77u) < 0.07) ? (1.0 - lit) : lit;
    float b = (Pick(id + ((here + 1.0) * 7.0), 77u) < 0.07) ? (1.0 - lit) : lit;
    return lerp(a, b, smoothstep(0.65, 1.0, frac(beat)));
}

// ---------------------------------------------------------------------------------------------
// Audio-wave LED screens: a music spectrum analyser in bars of LED cells, an oscilloscope trace
// and a ring of bars round a circle, drawn as the faces of screens on the buildings and the
// towers. Each face takes
//   uv      the point on the screen, 0 to 1 across and up
//   px      a screen pixel in those units, across and up (a sign's `aa` over the screen's size)
//   clock   the sky clock
//   seed    0 to 1: which palette, and which tune, so no two screens move together
// and returns the screen's colour there: black where nothing is lit, lit cells at most about 0.7.
//
// The music runs on the eased clock, so it slows to a stop where the clock turns at zero. When the
// clock runs back the bars simply bounce the other way, which looks no different, and the whole
// screen keeps its brightness, as everything that moves the bars cancels out across the screen
// (see AUDIO_Tune); for the same reason a ring's bars reach as far as their share of its area
// (AUDIO_Bars) and the oscilloscope's trace is dimmer where it is steep (AUDIO_Line). Nothing
// here reads the glyph table: a screen's words are drawn by the sign.

// How fast the music plays: radians of a band's bounce per unit of the eased clock. A full swing
// of the clock bounces each band four to six times, about twice a second at the clock's usual
// speed: faster than that, the bars change too much from one frame to the next to read as
// bouncing.
static const float AUDIO_PACE = 16.0;
// Where the spectrum's bars stand on the screen and how high they can reach; below the floor
// the screen shows their faint reflection.
static const float AUDIO_FLOOR = 0.26;
static const float AUDIO_TOP = 0.97;
// The LEDs of a cell: four by four, of which the last row and column are left dark, so the
// cells of a bar are three LEDs square with a one-LED gap.
static const float AUDIO_LEDS = 4.0;
// How much of its square a round LED lights, on average: what the dots fade to when small.
static const float AUDIO_DOT = 0.55;
// Where a ring's bars start, as a share of its radius; inside is its hub.
static const float AUDIO_INNER = 0.42;

// The colour of the bars `t` of the way up, in one of four palettes: pink through violet to cyan
// (the commonest), violet through pink to amber, deep blue through cyan to mint, and a hi-fi's
// green, amber and red. Green and cyan are held down, as the city's neon is, so they do not glare.
float3 AUDIO_Palette(float t, float seed)
{
    float k = floor(frac(seed * 7.13) * 5.0);
    float3 low = (k < 2.0) ? float3(0.72, 0.08, 0.44) : ((k < 3.0) ? float3(0.42, 0.10, 0.72) : ((k < 4.0) ? float3(0.10, 0.16, 0.72) : float3(0.12, 0.56, 0.20)));
    float3 mid = (k < 2.0) ? float3(0.46, 0.16, 0.72) : ((k < 3.0) ? float3(0.74, 0.14, 0.44) : ((k < 4.0) ? float3(0.06, 0.48, 0.64) : float3(0.70, 0.50, 0.08)));
    float3 high = (k < 2.0) ? float3(0.10, 0.56, 0.70) : ((k < 3.0) ? float3(0.74, 0.44, 0.10) : ((k < 4.0) ? float3(0.36, 0.64, 0.58) : float3(0.76, 0.10, 0.10)));
    float s = saturate(t);
    return (s < 0.5) ? lerp(low, mid, s * 2.0) : lerp(mid, high, (s * 2.0) - 1.0);
}

// The light a screen of palette `seed` throws into the air, and the colour of its reflection: a
// neon close to its bars' main colour (violet, pink, cyan or amber), as strong as the city's other
// neon. A cheap pick, for code inside the rings' loop.
float3 AUDIO_Light(float seed)
{
    float k = floor(frac(seed * 7.13) * 5.0);
    return (k < 2.0) ? float3(0.62, 0.30, 0.95) : ((k < 3.0) ? float3(0.95, 0.26, 0.58) : ((k < 4.0) ? float3(0.20, 0.62, 0.90) : float3(0.90, 0.58, 0.20)));
}

// How much of one LED's square is lit at `q`, measured in LEDs (each LED a round dot in the middle
// of its square). `size` is an LED in screen pixels, across and up; under about three pixels the
// dots fade to their average, so the screen does not shimmer. The dot is round in LEDs, so it
// lights the same share of its square however squashed the screen is seen.
float AUDIO_Led(float2 q, float2 size)
{
    float least = min(size.x, size.y);
    float dot_ = saturate(0.5 + ((0.42 - length(frac(q) - 0.5)) * least));
    return lerp(AUDIO_DOT, dot_, saturate((least - 2.0) / 1.5));
}

// How much of a run of cells is lit at `at`, measured in cells, where each cell lights the first
// three quarters of its length and leaves the rest as the gap: `size` is a cell in screen pixels.
// Under about three pixels the gaps fade to their average.
float AUDIO_Cells(float at, float size)
{
    float d = (0.375 - abs(frac(at - 0.375 + 0.5) - 0.5)) * size;
    return lerp(0.75, saturate(0.5 + d), saturate((size - 2.0) / 2.0));
}

// One band of a spectrum: how it moves, all that does not change with time.
struct AUDIO_Band
{
    float shape;    // how loud it is on average
    float2 swell;   // how much each of the two slow swells lifts it
    float kick;     // how much the kick drum lifts it (or, above the bass, ducks it)
    float4 tune;    // its own bounce: two rates and their phases
    float own;      // how big its own bounce is
};

// Band `k` of `count` at `x` (0 to 1 along the spectrum, bass first). Round a ring (`wrap` 1
// or more) the spectrum has no ends, so it is laid out in whole waves round it and
// meets itself without a seam. `bounce` scales the band's own bounce: 0 leaves the spectrum's
// smooth outline, which is what a screen too far off to make out its bars shows.
//
// So that the screen as a whole keeps its brightness, every part of the motion cancels out
// across the bands: each band shares its bounce with the band half the screen away, which
// bounces in the opposite phase (far enough off that nobody pairs them by eye), the swells are
// whole waves along the spectrum, and the kick drum lifts the bass as much as it ducks the rest.
AUDIO_Band AUDIO_Tune(float x, float k, float count, float seed, float wrap, float bounce)
{
    AUDIO_Band b;
    float round_ = step(0.5, wrap);
    // The bass is louder; round a ring it is the part at x = 0.
    float bass = pow(0.5 + (0.5 * cos(TAU * x * lerp(0.5, 1.0, round_))), 4.0);
    b.shape = lerp(0.42 + (0.12 * bass), 0.44 + (0.08 * bass), round_);
    float s = seed * TAU;
    b.swell = float2(sin((TAU * 2.0 * x) + (s * 3.0)), sin((TAU * 3.0 * x) + (s * 5.0)));
    // 0.273 is the bass's average along the spectrum: the kick moves light about, it adds none.
    b.kick = 0.30 * (bass - 0.273);
    // The band and its partner half the screen away.
    float half_ = max(floor(count * 0.5), 1.0);
    float flip = fmod(floor(k / half_), 2.0);
    float id = fmod(k, half_) + (floor(seed * 4093.0) * 256.0);
    // The treble bounces a little faster than the bass.
    float treble = lerp(fmod(k, half_) / half_, 0.5, round_);
    b.tune = float4((0.70 + (0.40 * Pick(id, 811u))) * (0.85 + (0.30 * treble)), 1.2 + (0.8 * Pick(id, 812u)),
                    (TAU * Pick(id, 813u)) + (flip * 0.5 * PI), (TAU * Pick(id, 814u)) + (flip * PI));
    b.own = bounce;
    return b;
}

// How loud band `b` is at pace `p` (the eased clock times AUDIO_PACE) leaving out its own bounce:
// its share of the mix, lifted by the slow swells and the kick drum. Add AUDIO_Own for the band's
// loudness (0 to 1 once saturated).
float AUDIO_Mix(AUDIO_Band b, float p, float seed)
{
    // The kick drum: a sharp beat every couple of bounces, the same for every band.
    float kick = pow(abs(sin((p * 0.55) + (seed * 17.0))), 4.0);
    float swell = (0.21 * b.swell.x * sin((p * 0.29) + (seed * 11.0))) + (0.16 * b.swell.y * sin((p * 0.47) + (seed * 7.0)));
    return b.shape + swell + (b.kick * (kick - 0.375));
}

// Band `b`'s own bounce at pace `p`: lingering in the middle and darting to its highs and lows,
// and a quicker flutter. Both are odd about their middles, so the partner's opposite phase
// cancels them.
float AUDIO_Own(AUDIO_Band b, float p)
{
    float c = -cos(2.0 * ((p * b.tune.x) + b.tune.z));
    return ((0.27 * c * (0.54 + (0.46 * c * c))) + (0.06 * sin((p * b.tune.y) + b.tune.w))) * b.own;
}

// Where band `b`'s peak-hold dot is at pace `p`, 0 to 1: the highest the bar has reached lately,
// falling back as it would under gravity. The shader keeps no memory, so it looks at the highs of
// the band's own bounce just before and just after now (where they are is known exactly) and
// takes the higher, less how far it has fallen since. The rest of the mix (`rest`, from
// AUDIO_Mix now) changes little in one bounce, so it is not worked out again there. It looks both
// ways so the dot behaves the same when the clock runs back: it hangs above the bar, the bar leaps
// up to it, and it drops away.
float AUDIO_Peak(AUDIO_Band b, float p, float rest, float level)
{
    float before = (((floor(((p * b.tune.x) + b.tune.z - (0.5 * PI)) / PI) + 0.5) * PI) - b.tune.z) / b.tune.x;
    float after = before + (PI / b.tune.x);
    float fell = AUDIO_Own(b, before) - (0.15 * (p - before) * (p - before));
    float will = AUDIO_Own(b, after) - (0.15 * (after - p) * (after - p));
    return saturate(max(level, rest + max(fell, will)));
}

// ---------------------------------------------------------------------------------------------
// Bars of LED cells: the spectrum's and the ring's, drawn by one piece of code from where the
// point falls in the bars (worked out by AUDIO_FlatBars or AUDIO_RingBars), so a sign that offers
// both builds the bars into the shader once.

// Where a point falls in the bars, and how they are laid out.
struct AUDIO_Grid
{
    float2 at;       // the point in cells: along the bars (bar k is k to k + 1) and up them from the floor
    float2 cell;     // a cell in screen pixels, across and up
    float x;         // the point along the spectrum, 0 to 1, bass first
    float2 count;    // bars, and cells up a bar
    float wrap;      // 0 for a flat screen, or how many times the spectrum repeats round
    float mirror;    // how bright the reflection below the floor is
    float flare;     // how much longer a bar's last cell is than its first, less one (0 on a flat
                     // screen; round a ring the outer cells are bigger)
    float shown;     // 1 on the bars' part of the screen, 0 off it
};

// The colour of the bars at a point: lit cells coloured by height up to the palette's top, a
// peak-hold dot above each bar, the reflection below the floor, the dark cells faintly, and the
// gaps between cells (but not the LEDs' dots, which each screen lays out its own way).
float3 AUDIO_Bars(AUDIO_Grid g, float clock, float seed)
{
    float p = Ease(clock) * AUDIO_PACE;
    // Which bar and cell: each owns its lit three quarters and half the gap either side, so the
    // soft edge of a cell never takes its neighbour's light. Round a ring the last bar's gap is
    // the first bar's.
    float k = floor(g.at.x + 0.125);
    k -= step(0.5, g.wrap) * g.count.x * step(g.count.x - 0.5, k);
    float r = floor(g.at.y + 0.125);
    // Bars under about two and a half pixels apart cannot be told apart: they give up their own
    // bounce and show the spectrum's smooth outline, taken where the point is rather than at the
    // bar's middle, so nothing shimmers.
    float sharp = saturate(g.cell.x - 1.5);
    float x = lerp(g.x, (k + 0.5) / g.count.x, sharp);
    x = lerp(x, frac(x * max(g.wrap, 1.0)), step(0.5, g.wrap));
    AUDIO_Band b = AUDIO_Tune(x, k, g.count.x, seed, g.wrap, sharp);
    float rest = AUDIO_Mix(b, p, seed);
    float level = saturate(rest + AUDIO_Own(b, p));
    float peak = AUDIO_Peak(b, p, rest, level);
    // Round a ring the cells grow outward, so a bar reaches as far as lights the share of its
    // cells' area that its loudness says: the bars' total light stays steady as they bounce,
    // as on a flat screen.
    float k2 = max(g.flare, 0.001);
    float2 grown = (sqrt(1.0 + (float2(level, peak) * k2 * (2.0 + k2))) - 1.0) / k2;
    level = grown.x;
    peak = grown.y;
    // How lit this cell is: the bar's top cell lights in part, so the bar rises smoothly. When
    // the cells are tiny, the bar's top is drawn as a smooth edge a pixel wide instead.
    float lit_cell = saturate((level * g.count.y) - ((r < 0.0) ? (-r - 1.0) : r));
    float lit_edge = saturate((((level * g.count.y) - abs(g.at.y)) * g.cell.y) + 0.5);
    float lit = lerp(lit_edge, lit_cell, saturate(g.cell.y - 2.0));
    // The peak-hold dot: one cell, stepping down a cell at a time as it falls, as on a real
    // analyser (at full scale it stays in the top cell). Under a couple of pixels high it fades
    // away rather than flicker.
    float dot_ = step(abs(r - floor(min(peak, 0.999) * g.count.y)), 0.5) * saturate(g.cell.y - 1.0) * step(0.0, r);
    // The colours run from the floor to 80% of the way up; the tallest leaps reach the top colour.
    // Below the floor the bars are mirrored, faint and fading away.
    float3 colour = AUDIO_Palette(abs(r + 0.5) / (0.8 * g.count.y), seed);
    float3 light = (colour * lit * ((r < 0.0) ? g.mirror : 1.0)) + (lerp(AUDIO_Palette(1.0, seed), float3(0.75, 0.75, 0.80), 0.35) * dot_ * (1.0 - lit));
    // Unlit cells show faintly, as a real screen's dark LEDs do.
    light += colour * 0.035 * (1.0 - lit);
    return light * g.shown * step(g.at.y, g.count.y) * AUDIO_Cells(g.at.x, g.cell.x) * AUDIO_Cells(g.at.y, g.cell.y);
}

// The bars of a spectrum analyser on a flat screen: `grid.x` bars across, each a stack of
// `grid.y` cells from AUDIO_FLOOR to AUDIO_TOP, and their reflection below.
AUDIO_Grid AUDIO_FlatBars(float2 uv, float2 px, float2 grid)
{
    AUDIO_Grid g;
    float margin = 0.03;
    float span = 1.0 - (2.0 * margin);
    float tall = AUDIO_TOP - AUDIO_FLOOR;
    g.x = (uv.x - margin) / span;
    g.at = float2(g.x * grid.x, ((uv.y - AUDIO_FLOOR) / tall) * grid.y);
    g.cell = float2(span / (grid.x * px.x), tall / (grid.y * px.y));
    g.count = grid;
    g.wrap = 0.0;
    g.mirror = 0.30 * exp((uv.y - AUDIO_FLOOR) / 0.10);
    g.flare = 0.0;
    g.shown = step(0.0, g.x) * step(g.x, 1.0);
    return g;
}

// The bars of a ring on a square screen: `grid.x` bars round, each `grid.y` cells long, reaching
// out from AUDIO_INNER nearly to the edge.
AUDIO_Grid AUDIO_RingBars(float2 uv, float2 px, float2 grid)
{
    AUDIO_Grid g;
    float2 c = (uv - 0.5) * 2.0;
    float pc = max(px.x, px.y) * 2.0;
    float r = length(c);
    float reach = 0.96 - AUDIO_INNER;
    g.x = frac((atan2(c.x, c.y) / TAU) + 1.0);
    g.at = float2(g.x * grid.x, ((r - AUDIO_INNER) / reach) * grid.y);
    g.cell = float2(TAU * max(r, AUDIO_INNER) / (grid.x * pc), reach / (grid.y * pc));
    g.count = grid;
    g.wrap = 1.0;
    g.mirror = 0.0;
    g.flare = reach / AUDIO_INNER;
    g.shown = step(0.0, g.at.y);
    return g;
}

// ---------------------------------------------------------------------------------------------
// An oscilloscope: two traces, the left and right channels, with the faint ghosts of where they
// have just been and are about to be (a phosphor's trail, the same whichever way the clock runs).

// The height of trace `channel` (0 or 1) at `x` across, at pace `p`: in .x how far above the
// middle it is (at most about 0.3), in .y its slope. Three waves, each swelling and fading on its
// own beat and running along the screen. `pxx` is a screen pixel across: a wave shorter than
// about five pixels (seen from far off) is left out, so the trace does not alias.
float2 AUDIO_Trace(float x, float p, float seed, float channel, float pxx)
{
    float s = (seed * TAU) + (channel * 2.1);
    float3 k = float3(2.0, 5.0, 11.0) + channel;
    float3 a = float3(0.16, 0.09, 0.045) * (0.45 + (0.55 * abs(sin((p * float3(0.40, 0.63, 0.86)) + (s * float3(1.0, 2.0, 3.0))))));
    a *= saturate((1.0 / (k * pxx * 5.0)) - 1.0);
    float3 angle = (TAU * k * x) + (s * float3(1.7, 2.7, 3.7)) + (p * float3(0.30, 0.52, 0.74) * (1.0 - (2.0 * channel)));
    float2 y = float2(dot(a, sin(angle)), dot(a * TAU * k, cos(angle)));
    // The trace swells toward the middle and settles toward the ends.
    float bulge = 1.0 - (0.55 * (1.0 - sin(PI * saturate(x))));
    float slope = 0.55 * PI * cos(PI * saturate(x));
    return float2(y.x * bulge, (y.y * bulge) + (y.x * slope));
}

// How much of a line `trace` (height and slope, above `centre`) covers point `uv`: `width` is its
// half thickness in uv, `px` a screen pixel. A line thinner than a pixel is drawn a pixel wide
// and dimmer, so it does not break up. Returns the line in .x and a tight glow round it in .y.
// Like a scope's beam, which sweeps across at a steady speed, the line is dimmer where it is
// steep, so each column of the screen holds the same light however tall the waves grow, and
// the screen does not brighten as they swell.
float2 AUDIO_Line(float2 uv, float2 px, float2 trace, float centre, float width)
{
    float slope = trace.y * px.x / px.y;
    float sweep = rsqrt(1.0 + (slope * slope));
    float d = abs((uv.y - centre - trace.x) / px.y) * sweep;
    float w = width / px.y;
    float stroke = saturate(max(w, 0.5) + 0.5 - d) * min(w / 0.5, 1.0);
    return float2(stroke, exp(-d * px.y / 0.03)) * sweep;
}

// The oscilloscope screen. `leds` is the screen's LEDs across and up.
float3 AUDIO_Wave(float2 uv, float2 px, float clock, float seed, float2 leds)
{
    float p = Ease(clock) * AUDIO_PACE;
    float x = uv.x;
    // A faint grid behind the traces, eight squares across and four up, brighter along the middle;
    // gone once its squares are under a few pixels.
    float2 lines = float2(8.0, 4.0);
    float2 size = 1.0 / (lines * px);
    float2 off = (abs(frac((float2(x, uv.y) * lines) + 0.5) - 0.5) / lines) / px;
    float2 grid = saturate(1.0 - off) * saturate((size - 4.0) / 4.0);
    float3 light = float3(0.03, 0.05, 0.07) * max(grid.x, grid.y);
    light += float3(0.04, 0.07, 0.09) * saturate(1.0 - (abs(uv.y - 0.5) / px.y)) * saturate((size.y - 4.0) / 4.0);
    // Each trace shades along the screen.
    float3 ink_left = AUDIO_Palette(x, seed);
    float3 ink_right = AUDIO_Palette(1.0 - x, seed + 0.37);
    // Both traces, each now and as its ghosts a little before and after, fainter and softer.
    [loop]
    for (int n = 0; n < 10; n++)
    {
        float c = step(4.5, (float)n);
        float j = (float)n - (c * 5.0) - 2.0;
        float2 trace = AUDIO_Trace(x, p + (j * 0.22), seed, c, px.x);
        float2 stroke = AUDIO_Line(uv, px, trace, 0.5, (j == 0.0) ? 0.008 : 0.012);
        float weight = (j == 0.0) ? 1.0 : (0.26 / max(abs(j), 1.0));
        light += lerp(ink_left, ink_right, c) * weight * ((stroke.x * 0.95) + (stroke.y * 0.10));
    }
    float2 led = 1.0 / (leds * px);
    return min(light, 0.8) * (0.35 + (0.65 * AUDIO_Led(float2(x, uv.y) * leds, led)));
}

// ---------------------------------------------------------------------------------------------
// The middle of a ring: the thin ring its bars stand on, and inside it a ring of small lights
// turning slowly to and fro.
float3 AUDIO_Hub(float2 uv, float2 px, float clock, float seed)
{
    float2 c = (uv - 0.5) * 2.0;
    float pc = max(px.x, px.y) * 2.0;
    float r = length(c);
    float3 light = AUDIO_Palette(0.0, seed) * 0.75 * saturate(1.0 - ((abs(r - (AUDIO_INNER - 0.03)) - 0.008) / pc));
    float turn = frac((atan2(c.x, c.y) / TAU) + 1.0) + (0.04 * sin((Ease(clock) * AUDIO_PACE * 0.12) + (seed * TAU)));
    float gap = TAU * (AUDIO_INNER - 0.10) / 24.0;
    float spot = length(float2((frac(turn * 24.0) - 0.5) * gap, r - (AUDIO_INNER - 0.10)));
    light += AUDIO_Palette(1.0, seed) * 0.55 * saturate(0.5 + ((0.016 - spot) / pc)) * saturate((gap / pc) - 3.0);
    return light;
}

// A round screen's LEDs: a square grid over it, about four to a cell, and dark outside the circle.
float AUDIO_RingLeds(float2 uv, float2 px, float2 grid)
{
    float leds = 8.0 * grid.y / (0.96 - AUDIO_INNER);
    return (0.35 + (0.65 * AUDIO_Led(uv * leds, 1.0 / (leds * px)))) * step(length(uv - 0.5), 0.5);
}

// ---------------------------------------------------------------------------------------------
// The distant rows along the horizon. Here `x` is how far across its place a point is, as a
// share of it, and heights are elevations in radians.

// Building `id`: its left and right sides as shares of its place, its top in radians and its
// height. Most are modest and a few are towers. `gap` scales the space between neighbours.
float4 Building(float id, float base, float low, float high, float gap)
{
    float tall = low + ((high - low) * pow(Hash1(id + 3.1), 2.4));
    float left = gap * (0.04 + (0.14 * Hash1(id + 0.7)));
    float right = 1.0 - (gap * (0.02 + (0.16 * Hash1(id + 1.9))));
    return float4(left, right, base + tall, tall);
}

// Whether building `id` steps in near its top.
bool Stepped(float id)
{
    return Hash1(id + 4.3) < 0.35;
}

// The windows on a distant building's face, over the wall's `colour`. `l` and `r` are its sides
// there, `width` its place's width in radians, `pane` a window with its share of wall.
float3 Windows(float3 colour, float x, float e, float pixel, float clock, float id, float4 b, float base, float l, float r, float width, float2 pane, float bright)
{
    float2 local = float2((x - l) * width, e - base) / pane;
    float2 cell = floor(local);
    float2 f = frac(local);
    float3 wid = float3(cell, id);
    // Offices light whole floors in cool white; homes have scattered windows in warm light.
    float office = step(Hash1(id + 22.2), 0.40);
    float floor_lit = step(Hash2(float2(cell.y, id * 1.7)), lerp(0.06, 0.45, office)) * step(Hash3(wid + 4.4), 0.92);
    float scattered = step(Hash3(wid), lerp(0.34, 0.10, office));
    float lit = Switching(floor(Hash3(wid + 11.0) * 65536.0), clock, max(floor_lit, scattered));
    // The lit pane inside its share of wall, drawn smoothly while it is a few pixels across
    // and as its average once it is smaller, so a far row does not shimmer.
    float frame = Inside(min(min(f.x - 0.20, 0.80 - f.x), min(f.y - 0.26, 0.74 - f.y)) * pane.x, pixel * 0.6);
    frame = lerp(0.29, frame, saturate(((pane.x / pixel) - 1.5) / 2.0));
    // Windows keep off the building's edges and its roof.
    float room = step(0.5, local.x) * step(local.x, ((r - l) * width / pane.x) - 0.5) * step(1.0, local.y) * step(local.y, (b.w / pane.y) - 1.0);
    float tint = Hash3(wid + 3.7);
    float3 warm = lerp(float3(1.00, 0.70, 0.40), float3(1.00, 0.86, 0.62), tint);
    float3 cool = lerp(float3(0.70, 0.86, 1.00), float3(0.94, 0.96, 1.00), tint);
    float3 light = lerp(warm, cool, office) * (0.50 + (0.50 * Hash3(wid + 9.1)));
    return lerp(colour, light * bright, frame * room * lit);
}

// One distant row round the horizon, one building to a place and `cells` places to a full turn.
//   u, e     how far round the horizon (-0.5 to 0.5) and the elevation in radians
//   pixel    a screen pixel in radians
//   base     where the row stands, in radians; it reaches down out of sight below that
//   low, high  the range of heights
//   row      which row, so each has its own buildings
//   body     the colour of the walls
// Returns the row's colour in .rgb and how much it covers in .a.
float4 Skyline(float u, float e, float pixel, float clock, float cells, float base, float low, float high, float gap, float row, float3 body, float2 pane, float bright)
{
    float at = (u + 0.5) * cells;
    float id = fmod(floor(at), cells) + (row * 211.0);
    float x = frac(at);
    float width = TAU / cells;
    float4 b = Building(id, base, low, high, gap);
    float l = b.x;
    float r = b.y;
    if (Stepped(id) && (e > base + (b.w * 0.74)))
    {
        float cut = (r - l) * 0.20;
        l += cut;
        r -= cut;
    }
    // Below where it stands the row is solid: its street and the buildings' feet.
    float cover = max(Inside(min(min(x - l, r - x) * width, b.z - e), pixel), Inside(base - e, pixel));
    float3 colour = body * (1.0 + (0.9 * saturate(1.0 - ((e - base) / max(b.w, 0.001)))));
    colour = Windows(colour, x, e, pixel, clock, id, b, base, l, r, width, pane, bright);
    float4 result = float4(colour, cover);

    // The taller buildings carry a mast with a slowly blinking red light on top.
    float tower = step(lerp(low, high, 0.35), b.w);
    float mast_top = b.z + (0.018 * tower);
    float middle = (l + r) * 0.5;
    float mast = Inside(min(0.0009 - abs((x - middle) * width), min(e - (b.z - 0.002), mast_top - e)), pixel * 0.5) * tower;
    result = lerp(result, float4(body, 1.0), mast);
    float2 tip = float2((x - middle) * width, e - mast_top);
    float lamp = saturate(exp(-dot(tip, tip) / (pixel * pixel * 2.5)) * 1.4) * tower * Beacon(id, clock);
    result.rgb = lerp(result.rgb, float3(1.0, 0.16, 0.12), lamp);
    result.a = max(result.a, lamp);
    return result;
}

// ---------------------------------------------------------------------------------------------
// The words on the signs. The characters are distance fields (neotokyo_glyphs.hlsl): for each a
// grid of how far each point is from its outline, so a sign can draw them at any size.

// One value from a row of a character's distance field, in characters: negative inside. A row
// is 32 values of 4 bits, one uint4.
float RowTexel(uint4 row, uint x)
{
    uint lane = x >> 3;
    uint bits = (lane == 0) ? row.x : ((lane == 1) ? row.y : ((lane == 2) ? row.z : row.w));
    float level = (float)((bits >> ((x & 7) * 4)) & 15);
    return ((level / 15.0) - 0.5) * 2.0 * GLYPH_RANGE;
}

// How far `uv` is from the outline of character `g`, in characters, negative inside. `uv` runs
// 0 to 1 across the character's square from the left and down from the top; beyond the square
// the distance goes on growing. Two rows are read and four values blended; each read of the
// table is costly to build into the shader, so there are only the two, and the whole shader
// calls this once. A character is sampled at its own number of rows down its square, and only
// the rows its ink reaches are kept (see GLYPH_INFO): a row above or below those lies wholly
// outside it.
float Glyph(uint g, float2 uv)
{
    uint info = GLYPH_INFO[g];
    uint start = info & 0x1FFFu;
    float rows = (float)((info >> 13) & 63u);
    int first = (int)((info >> 19) & 63u);
    int kept = (int)((info >> 25) & 63u);
    float2 p = clamp((uv * float2(GLYPH_SIZE, rows)) - 0.5, 0.0, float2(GLYPH_SIZE - 1.001, rows - 1.001));
    uint2 i = (uint2)p;
    float2 f = p - (float2)i;
    int upper_row = (int)i.y - first;
    int lower_row = upper_row + 1;
    uint4 upper = GLYPH_DATA[start + (uint)clamp(upper_row, 0, kept - 1)];
    uint4 lower = GLYPH_DATA[start + (uint)clamp(lower_row, 0, kept - 1)];
    bool upper_in = (upper_row >= 0) && (upper_row < kept);
    bool lower_in = (lower_row >= 0) && (lower_row < kept);
    float a = upper_in ? RowTexel(upper, i.x) : GLYPH_RANGE;
    float b = upper_in ? RowTexel(upper, i.x + 1) : GLYPH_RANGE;
    float c = lower_in ? RowTexel(lower, i.x) : GLYPH_RANGE;
    float d = lower_in ? RowTexel(lower, i.x + 1) : GLYPH_RANGE;
    return lerp(lerp(a, b, f.x), lerp(c, d, f.x), f.y) + length(max(abs(uv - 0.5) - 0.5, 0.0));
}

// Which character of a run of text point `p` falls in, and where in it (`uv`). The run is a
// word or a brand's name: where it starts in WORD_TEXT and how long it is. `p` is measured in
// characters from the top-left corner of the first one, across and down. A vertical word runs
// down, and its long vowel mark stands upright as it does in vertical writing.
uint TextChar(float2 p, uint2 w, float vertical, out float2 uv)
{
    float slot = clamp(floor((vertical > 0.5) ? p.y : p.x), 0.0, w.y - 1.0);
    uint g = WORD_TEXT[w.x + (uint)slot];
    uv = (vertical > 0.5) ? float2(p.x, p.y - slot) : float2(p.x - slot, p.y);
    if ((vertical > 0.5) && (g == GLYPH_DASH))
    {
        uv = uv.yx;
    }
    return g;
}

// Which character of the tickers' text point `p` falls in, the text slid along by `slide`
// characters, and where in it (`uv`); TICKER_BLANK in the gaps between words.
uint TickerChar(float2 p, float slide, out float2 uv)
{
    float at = p.x + slide;
    float slot = floor(at);
    float k = slot - (floor(slot / TICKER_LENGTH) * TICKER_LENGTH);
    uv = float2(at - slot, p.y);
    return ((p.y < 0.0) || (p.y > 1.0)) ? TICKER_BLANK : TICKER_TEXT[(uint)k];
}

// A word of no more than `most` characters for thing `id`, or WORD_COUNT when none of those
// tried fits. Each try is a fresh pick, so every word that fits is as likely as any other.
// Words of two characters or more are tried first where they fit, so single kanji stay a
// scattering.
uint PickWord(float id, uint salt, float most)
{
    float least = min(most, 2.0);
    [loop]
    for (uint k = 0; k < 8; k++)
    {
        uint word = min((uint)(Pick(id, salt + k) * WORD_SIGNS), WORD_SIGNS - 1);
        float n = WORDS[word].y;
        if ((n <= most) && ((n >= least) || (k >= 5)))
        {
            return word;
        }
    }
    return WORD_COUNT;
}

// ---------------------------------------------------------------------------------------------
// The near buildings. Here a point on a facade is `p`: how far across its place from the
// place's left edge, and how high above the street, both in units of the ring's own distance.

// ---------------------------------------------------------------------------------------------
// Round towers. Some of the near rings' places hold a tall round tower instead of a flat facade:
// a stack of upright cylinders on one axis, ringed with continuous bands of windows between dark
// spandrels, a ledge standing out where each tier steps in, a crown drum with a dome and masts on
// top. Round some, part way up, a wraparound LED screen shows a music spectrum under a ticker;
// down the face of others runs a tall neon sign; and on some crowns a lit sphere stands in place
// of the dome. The screen and the sign are drawn after the rings, as the flat buildings'
// signs are: TOWER_Draw says where they are, and TOWER_Sign makes them signs.
//
// A tower's axis stands on the bearing of its place's middle, its radius beyond the ring, so its
// front just touches the ring. The view ray meets each cylinder exactly: `t` is how far out along
// the ground it meets it, so the point there is `t * tan(e) + EYE` high, and its angle round the
// tower and how squarely it faces the eye follow from how far beside the axis the ray passes.
// Only the near side is ever met; the far side is always behind it.
//
// Angles round a tower are measured from the line to the eye (0), growing with the bearing. The
// eye never moves, so that line is fixed on the tower, and so is everything drawn by angle.
//
// Every tower's roof is seen from 45 to 55 degrees below, wherever it stands, so a dome sitting
// on the roof would hide behind the roof's front edge; the crown is a narrower drum standing up
// out of the roof, with the dome on that.
//
// These need Pick, Pick3, Ease, Switching, Beacon, Neon, BoxCover, NO_BOX, AUDIO_Light, Noise2,
// EYE, GROUND, HAZE and NEON.

// How many of the city's places hold a round tower.
static const float TOWER_CHANCE = 0.14;
// Each tier is this much narrower than the one under it.
static const float TOWER_STEP = 0.80;
// The ledge round the top of each tier: how far it stands out, as a share of the tier's radius,
// and how tall it is.
static const float TOWER_LIP = 0.035;
static const float TOWER_LIP_HEIGHT = 0.012;
// How far the LED band's housing stands out from the wall, as a share of the radius.
static const float TOWER_BAND_OUT = 0.06;
// How far each floor's slab and each bay's fins stand out in front of the glass.
static const float TOWER_SLAB = 0.006;
static const float TOWER_FIN = 0.005;

// One round tower: all of it that does not depend on the view.
struct Tower
{
    float id;
    float bearing;   // the axis's bearing, in radians
    float Dc;        // how far the axis is from the eye, along the ground
    float R;         // the lowest tier's radius
    float top;       // the top tier's roof, above the street
    float tiers;     // 1 to 3, each TOWER_STEP narrower than the one below
    uint style;      // 0 plain bands, 1 tiers under a lit glass lantern, 2 an LED band part way up
    float storey;    // one floor's height
    float bay;       // a window bay's width round the wall
    float warm;      // 1 for amber windows, 0 for cool white
    float busy;      // how many of its floors are lit
    float key;       // the angle round it the city's light falls from
    float3 neon;     // its neon: the lantern's glow and the ledges' lights
    float rtop;      // the top tier's radius
    float rcrown;    // the crown drum's radius and height above the roof
    float hcrown;
    float dome;      // the dome's height, on the crown drum
    float mast;      // the mast's height, on the dome
    float band0;     // the LED band's bottom and top, above the street (style 2)
    float band1;
    float4 sign;     // the neon sign (styles 0 and 1): the angle round the tower its middle stands
                     // at, its characters' height (0 for none), and its bottom and top above the
                     // street
    float sign_r;    // the radius of the tier it hangs on
    uint word;       // its word
    float orb;       // the lit sphere on the crown (styles 0 and 2): its radius, 0 for none,
    float3 orb_light; // and its light
};

// Whether the place numbered `id` (as the near rings number them) holds a round tower.
// (Never ring 1's place 12, id 1109: the crane hologram's projector stands on its flat roof.)
bool TOWER_Here(float id, float chance)
{
    return (Pick(id, 956u) < chance) && (id != 1109.0);
}

// The tower in a place `width` across, `D` away, whose middle is at `bearing`, in a ring whose
// buildings stand `low` to `high` tall. Round towers are landmarks, so they are mostly tall.
Tower TOWER_Make(float id, float bearing, float D, float width, float low, float high)
{
    Tower w;
    w.id = id;
    w.bearing = bearing;
    w.R = width * (0.30 + (0.15 * Pick(id, 957u)));
    w.Dc = D + w.R;
    w.top = low + ((high - low) * (0.45 + (0.50 * sqrt(Pick(id, 958u)))));
    float style = Pick(id, 961u);
    w.style = (style < 0.36) ? 0 : ((style < 0.70) ? 1 : 2);
    w.tiers = (w.style == 1) ? 3.0 : ((w.style == 0) ? (1.0 + step(0.5, Pick(id, 962u))) : 1.0);
    w.storey = 0.046 + (0.012 * Pick(id, 963u));
    w.bay = 0.040 + (0.024 * Pick(id, 964u));
    w.warm = step(Pick(id, 965u), 0.5);
    w.busy = 0.60 + (0.30 * Pick(id, 976u));
    w.key = (Pick(id, 966u) < 0.5) ? -0.8 : 0.8;
    w.neon = Neon(Pick(id, 975u)) * 0.8 * NEON;
    w.rtop = w.R * pow(TOWER_STEP, w.tiers - 1.0);
    // A tall glass lantern on the tiered towers; a lower drum of louvres on the others.
    w.rcrown = w.rtop * ((w.style == 1) ? 0.74 : 0.84);
    w.hcrown = w.rcrown * ((w.style == 1) ? 1.25 : 0.50);
    w.dome = w.rcrown * ((w.style == 1) ? 0.75 : 0.35);
    w.mast = min(w.rtop * (1.2 + (1.2 * Pick(id, 974u))), 0.30);
    // The LED band wraps the tower part way up, where it is seen looking along the street.
    w.band0 = w.top * (0.12 + (0.14 * Pick(id, 984u)));
    w.band1 = w.band0 + clamp(w.top * 0.15, 0.13, 0.48);
    // The neon sign: a word of three or four characters running down (wind, forest, fire and
    // mountain; hotel; karaoke; games; izakaya), hanging from just under the top of the top tier
    // (the middle one, under a lantern), high enough to be seen over most of the nearer
    // buildings. Its middle stands to one side of the line to the eye, by up to 40 degrees, so it
    // is always seen nearly square on. On a short tier its characters are smaller; where they
    // would be too small, there is no sign. Its foot stays clear of the wider tier below, which
    // from below hides the foot of the tier above it.
    float word = floor(Pick(id, 981u) * 5.0);
    w.word = (word < 1.0) ? 50u : ((word < 2.0) ? 4u : ((word < 3.0) ? 2u : ((word < 4.0) ? 44u : 5u)));
    float n = ((word == 1.0) || (word >= 3.0)) ? 3.0 : 4.0;
    float k = w.tiers - ((w.style == 1) ? 2.0 : 1.0);
    w.sign_r = w.R * pow(TOWER_STEP, k);
    float top = (w.top * (1.0 - (0.24 * (w.tiers - k - 1.0)))) - ((1.6 + (1.5 * Pick(id, 980u))) * w.storey);
    float foot = (k < 0.5) ? (GROUND + w.storey) : ((w.top * (1.0 - (0.24 * (w.tiers - k)))) + (0.35 * w.sign_r / TOWER_STEP));
    // (0.44: the margin above and below the word, PAD each.)
    float size = min(w.sign_r * 0.46, (top - foot) / (n + 0.44));
    w.sign = float4((Pick(id, 983u) - 0.5) * 1.4, ((w.style != 2) && (Pick(id, 982u) < 0.75) && (size > (w.sign_r * 0.28))) ? size : 0.0, top - ((n + 0.44) * size), top);
    // The lit sphere, in place of the dome, on many of the towers whose crown is no lantern: a
    // little wider than the crown drum, held up on a short stalk, a shortened mast above it. It
    // must stay under the slope above which Facade draws nothing of the ring (`high` + 0.35 at
    // the ring's distance), so on the tallest towers, where it would reach over that, there is
    // none. Reflections keep the dome, which keeps them quick to build.
    float orb = w.rcrown * 1.15;
    float middle = w.top + w.hcrown + (1.35 * orb);
    // (Its top as near as its front, a bound on the steepest it is seen; and the mast's tip.)
    bool fits = max((middle + orb - EYE) / (w.Dc - orb), (middle + orb + (0.4 * w.mast) - EYE) / w.Dc) < ((high + 0.32 - EYE) / D);
#if ENV
    w.orb = 0.0;
#else
    w.orb = ((w.style != 1) && (Pick(id, 986u) < 0.6) && fits) ? orb : 0.0;
#endif
    w.orb_light = Neon(Pick(id, 994u));
    return w;
}

// The parts of a tower, bottom up: its tiers (0 to tiers - 1), then the crown drum (part
// `tiers`). Where each starts and ends above the street, and its radius. The upper tiers share
// the top half.
float TOWER_PartBase(Tower w, float i)
{
    return (i < 0.5) ? 0.0 : ((i >= w.tiers) ? w.top : (w.top * (1.0 - (0.24 * (w.tiers - i)))));
}

float TOWER_PartTop(Tower w, float i)
{
    return (i >= w.tiers) ? (w.top + w.hcrown) : (((i + 1.0) >= w.tiers) ? w.top : TOWER_PartBase(w, i + 1.0));
}

float TOWER_PartRadius(Tower w, float i)
{
    return (i >= w.tiers) ? w.rcrown : (w.R * pow(TOWER_STEP, i));
}

// Where the ray meets an upright cylinder `r` round the axis, given how far beside the axis it
// passes (`x`) and how far along the ground it is when it passes it (`along`): how far out it
// goes in and comes out again. A ray that misses is taken to graze the edge.
float2 TOWER_Cylinder(float x, float along, float r)
{
    float q = sqrt(max((r * r) - (x * x), 0.0));
    return float2(along - q, along + q);
}

// How much of the pixel a solid upright cylinder `r` round the axis covers, from `y0` up to `y1`:
// within its sides, where the ray's height while inside it overlaps those heights. `ray` is the
// ray's climb per unit along the ground and the eye's height; `aa` a screen pixel per unit of
// distance, across and up.
float TOWER_Solid(float x, float along, float r, float y0, float y1, float2 ray, float2 aa)
{
    float2 t = TOWER_Cylinder(x, along, r);
    float2 h = (t * ray.x) + ray.y;
    float side = saturate(0.5 + ((r - abs(x)) / (aa.x * along)));
    return side * saturate(0.5 + ((y1 - min(h.x, h.y)) / (aa.y * t.x))) * saturate(0.5 + ((max(h.x, h.y) - y0) / (aa.y * t.y)));
}

// A ring standing out round a wall `r` round, `rr` round itself, from `y0` up to `y1`: how much
// of the pixel its face covers (.x) and, seen from below, its underside (.y). Where its face is
// met is handed back in `t`, and that point's height in `h`.
float2 TOWER_Ring(float x, float along, float r, float rr, float y0, float y1, float2 ray, float2 aa, out float t, out float h)
{
    t = TOWER_Cylinder(x, along, rr).x;
    h = (t * ray.x) + ray.y;
    float side = saturate(0.5 + ((rr - abs(x)) / (aa.x * along)));
    float face = side * saturate(0.5 + ((y1 - h) / (aa.y * t))) * saturate(0.5 + ((h - y0) / (aa.y * t)));
    // A rising ray that passes under the rim reaches the underside if it gets to that height
    // before it reaches the wall.
    float tu = (y0 - ray.y) / max(ray.x, 0.0001);
    float s = sqrt((x * x) + ((tu - along) * (tu - along)));
    float edge = (aa.y * tu / max(ray.x, 0.05)) + (aa.x * tu);
    float under = saturate(0.5 + ((rr - s) / edge)) * saturate(0.5 + ((s - r) / edge));
    under *= step(tu, along) * step(0.0, ray.x) * saturate(0.5 + ((y0 - h) / (aa.y * t)));
    return float2(face, under);
}

// How much of the pixel a thin upright mast covers (.x), and the lamp at its tip (.y). The ray
// passes `across` beside it, `t` along the ground; it stands from `y0` to `y1` and is `r` thick.
float2 TOWER_Mast(float across, float t, float y0, float y1, float r, float2 ray, float2 aa)
{
    float h = (t * ray.x) + ray.y;
    float ax = aa.x * t;
    float ay = aa.y * t;
    // A mast thinner than a pixel is drawn a pixel wide and fainter, so it does not break up.
    float half_ = max(r, 0.5 * ax);
    float cover = saturate(0.5 + ((half_ - abs(across)) / ax)) * (r / half_);
    cover *= saturate(0.5 + ((y1 - h) / ay)) * saturate(0.5 + ((h - y0) / ay)) * step(0.0, t);
    float2 tip = float2(across / max(ax, 0.003), (h - y1) / max(ay, 0.003));
    return float2(cover, saturate(exp(-dot(tip, tip) / 2.5) * 1.4));
}

// The upright streak of light glinting off a tower's metal and glass at angle `theta`, where the
// city's light is mirrored toward the eye.
float3 TOWER_Glint(Tower w, float theta)
{
    return float3(0.30, 0.36, 0.55) * 0.11 * pow(saturate(cos(theta - (w.key * 0.45))), 24.0);
}

// How the metal of a tower is lit at angle `theta` round it, facing the eye by `facing` (1 square
// on, 0 edge on): the city's light from one side and less from the other, the glint, and the
// purple haze along its edges. This shading is much of what makes it read round.
float3 TOWER_Metal(Tower w, float3 metal, float theta, float facing)
{
    float lit = saturate(cos(theta - w.key));
    float3 colour = metal * (0.30 + (1.25 * lit));
    colour += TOWER_Glint(w, theta);
    colour += HAZE * 0.40 * pow(saturate(1.0 - facing), 2.5);
    return colour;
}

// The lit sphere on a crown, where it faces the eye by `facing`, `theta` round it from the line
// to the eye and `lat` up from its middle (radians): frosted glass lit from inside, wound round
// both ways with fine bright lines, bolder one way than the other, over soft bands of light, so
// it reads as a glowing lattice; the whole turns slowly to and fro with the clock. It glows most toward
// its middle and has a thin lit rim, as a glass ball lit from within does. `px` is a screen
// pixel on its surface as a share of its radius: lines and bands under a few pixels apart fade to
// their average, so it does not shimmer far off or toward its poles.
float3 TOWER_Orb(Tower w, float theta, float lat, float facing, float px, float clock)
{
    float spin = theta + (0.40 * Ease(clock)) + (w.id * 0.37);
    // Ten each way, each winding a quarter of the way round from its foot to its top.
    float2 g = float2(spin + (0.5 * lat), spin - (0.5 * lat)) * (10.0 / TAU);
    float pitch = (10.0 / TAU) * px / max(cos(lat), 0.2);
    float fine = saturate(((0.25 / pitch) - 2.0) / 2.0);
    float band = lerp(0.5, 0.5 + (0.5 * cos(TAU * g.x)), fine);
    float2 strand = saturate(0.5 + ((float2(0.025, 0.045) - abs(frac(g) - 0.5)) / pitch));
    strand = lerp(float2(0.05, 0.09), strand, fine);
    float lit = max(strand.y, 0.6 * strand.x);
    float3 light = w.orb_light * (0.20 + (0.14 * band) + (0.42 * lit)) * (0.70 + (0.30 * facing));
    return light + (w.orb_light * 0.25 * pow(saturate(1.0 - facing), 4.0));
}

// The wall of part `part` (radius `r`) at angle `theta` round the tower and `h` above the street:
// floors of continuous window bands between dark spandrels, a lobby at the foot, a plain band at
// the top; or the crown drum. `aa` is a screen pixel round the tower (radians) and up; `lean` the
// tangent of how far the wall turns away sideways from the eye (signed), `rise` of how steeply the
// ray climbs against it; `facing` how squarely it faces the eye; `local` the signs' light round it.
float3 TOWER_Wall(Tower w, float part, float r, float theta, float h, float2 aa, float lean, float rise, float facing, float clock, float3 local)
{
    float3 metal = float3(0.058, 0.060, 0.078) * (0.85 + (0.30 * Pick(w.id, 967u)));
    // A little uneven and streaked by the rain, and lit from the street below.
    metal *= 0.85 + (0.30 * Noise2(float2(theta * r * 9.0, h * 5.0) + (w.id * 0.37)));
    metal *= 1.0 + (1.4 * exp(-h / 0.12));
    float3 wall = TOWER_Metal(w, metal, theta, facing) + (local * 0.45);
    // The glass gives back the night, more of it the more slantwise it is seen.
    float fresnel = 0.04 + (0.96 * pow(saturate(1.0 - facing), 5.0));
    float3 sheen = lerp(float3(0.026, 0.022, 0.052), HAZE * 0.75, fresnel) + (TOWER_Glint(w, theta) * 0.8);
    [branch]
    if (part >= w.tiers)
    {
        // The crown drum. On the tiered towers a glass lantern lit softly in the tower's neon,
        // brighter low down, behind upright ribs and a ring halfway up; on the others metal
        // louvres. Fine lines fade to their average once they are too small to draw.
        float up = (h - w.top) / w.hcrown;
        float rib = abs(frac(theta * 16.0 / TAU) - 0.5);
        float ribs = saturate(0.5 + ((rib - 0.42) * TAU * r / (16.0 * aa.x * r)));
        ribs = lerp(0.16, ribs, saturate(((TAU * r / (16.0 * aa.x * r)) - 3.0) / 3.0));
        float ring = saturate(0.5 + ((0.004 - abs(h - (w.top + (0.5 * w.hcrown)))) / aa.y));
        float3 lantern = (w.neon * (0.28 + (0.25 * saturate(1.0 - up)))) + (sheen * 0.5);
        float louvre = 0.75 + (0.25 * step(0.5, frac(h / 0.006)));
        louvre = lerp(0.87, louvre, saturate(((0.006 / aa.y) - 3.0) / 3.0));
        float3 drum = wall * louvre;
        return (w.style == 1) ? lerp(lantern, wall * 0.8, max(ribs, ring)) : drum;
    }
    float bays = max(8.0, round(TAU * r / w.bay));
    float slot = TAU / bays;
    float2 g = float2(theta / slot, (h - GROUND) / w.storey);
    float2 cell = floor(g);
    float2 f = g - cell;
    // A screen pixel in bays and floors, and how finely they can be drawn: under about three
    // pixels a bay or a floor fades to its average, so the wall does not shimmer.
    float2 px = float2(aa.x / slot, aa.y / w.storey);
    float2 fine = saturate(((1.0 / px) - 2.5) / 2.5);
    bool crowned = (part + 1.0) >= w.tiers;
    float last = floor((TOWER_PartTop(w, part) - TOWER_LIP_HEIGHT - GROUND) / w.storey) - (crowned ? 1.0 : 0.0);
    float3 light = (w.warm > 0.5) ? lerp(float3(1.00, 0.58, 0.26), float3(1.00, 0.76, 0.46), lerp(0.5, Pick3(cell, w.id, 968u), fine.y))
                                  : lerp(float3(0.60, 0.78, 1.00), float3(0.90, 0.95, 1.00), lerp(0.5, Pick3(cell, w.id, 968u), fine.y));
    light *= 0.36 + (0.20 * lerp(0.5, Pick3(cell, w.id, 969u), fine.y));
#if ENV
    // Reflections are small and soft: the floors show as their average light.
    return (h < GROUND) ? (wall + (light * 0.4)) : ((cell.y < last) ? lerp(wall, (light * 0.5) + sheen, 0.35) : wall);
#else
    [branch]
    if (h < GROUND)
    {
        // The lobby: shops and an entrance behind glass between pillars, every other bay, some
        // lit warm and some dim, under a dark fascia with a line of light along it.
        float2 shop = float2(floor(g.x * 0.5), 0.0);
        float bx = frac(g.x * 0.5);
        float glass = saturate(0.5 + (min(bx - 0.06, 0.94 - bx) / (px.x * 0.5))) * saturate(0.5 + ((GROUND - 0.024 - h) / aa.y));
        glass = lerp(0.85 * saturate(0.5 + ((GROUND - 0.024 - h) / aa.y)), glass, fine.x);
        float open = step(Pick3(shop, w.id, 977u), 0.65);
        float3 inside = lerp(float3(0.05, 0.045, 0.05), lerp(float3(0.36, 0.26, 0.16), float3(0.26, 0.30, 0.34), Pick3(shop, w.id, 978u)), open);
        // Lit from its ceiling, behind three panes in thin frames.
        inside *= 0.55 + (0.55 * saturate(h / (GROUND - 0.024)));
        float frame = saturate(0.5 + ((abs(frac(bx * 3.0) - 0.5) - 0.47) / (px.x * 1.5))) * fine.x;
        glass *= 1.0 - (0.8 * frame);
        float strip = saturate(0.5 + ((0.0018 - abs(h - (GROUND - 0.012))) / aa.y));
        return lerp(lerp(wall * 0.55, inside + (sheen * 0.4), glass), light * 0.9, strip);
    }
    [branch]
    if (cell.y >= last)
    {
        // The band above the top floor of a tier: plain metal, with a slot of light along it
        // under the roof.
        float slot_light = saturate(0.5 + ((0.0025 - abs(h - (TOWER_PartTop(w, part) - TOWER_LIP_HEIGHT - (0.55 * w.storey)))) / aa.y));
        return wall + (light * 0.6 * slot_light * (crowned ? 1.0 : 0.0));
    }
    // A floor: the slab edge standing out at the bottom, and below it, looking up, the slab's
    // underside; then the spandrel, the glass and a dark head. The slab hides more of the
    // floor's foot the more steeply it is looked up at.
    float shift = clamp(TOWER_SLAB * max(rise, 0.0) / w.storey, 0.0, 0.18);
    float sill = 0.30 + (0.08 * Pick(w.id, 970u));
    float head = 0.90;
    float slab = saturate(0.5 + ((shift + 0.10 - f.y) / px.y)) * saturate(0.5 + ((f.y - shift) / px.y));
    float soffit = saturate(0.5 + ((shift - f.y) / px.y));
    // Upright fins stand out between the bays: seen slantwise toward the tower's edges they hide
    // more and more of each bay's glass, so the windows thin toward the edges.
    float fin = clamp(TOWER_FIN * abs(lean) / (slot * r), 0.0, 0.85);
    float2 span = (lean > 0.0) ? float2(0.05 + fin, 0.95) : float2(0.05, 0.95 - fin);
    float gx = saturate(0.5 + (min(f.x - span.x, span.y - f.x) / px.x));
    float gy = saturate(0.5 + (min(f.y - (sill + shift), head - f.y) / px.y));
    gx = lerp(max(span.y - span.x, 0.0), gx, fine.x);
    gy = lerp(head - sill, gy, fine.y);
    // Whole floors are lit, but for runs of bays here and there; each window now and then goes
    // on or off. Too small to see one by one, they show as their floor's average.
    float floor_lit = step(Pick3(float2(part, cell.y), w.id, 971u), w.busy);
    float run = step(Pick3(float2(floor(cell.x / 5.0), cell.y), w.id, 972u), 0.14);
    float lit = Switching(floor(Pick3(float2(cell.x, cell.y + (part * 131.0)), w.id, 973u) * 1048576.0), clock, abs(floor_lit - run));
    lit = lerp(abs(floor_lit - 0.14), lit, fine.x);
    lit = lerp(w.busy, lit, fine.y);
    // The ceiling's light strip along the top of the glass.
    light *= 0.85 + (0.45 * fine.y * exp(-pow((f.y - (head - 0.06)) / 0.05, 2.0)));
    float3 glass = lerp(sheen, light + (sheen * 0.5), lit);
    float3 under = (metal * 0.6) + float3(0.07, 0.035, 0.055) + (local * 0.5);
    float3 colour = wall * 0.75;
    colour = lerp(colour, wall * 1.35, slab * fine.y);
    colour = lerp(colour, under, soffit * fine.y);
    return lerp(colour, glass, gx * gy);
#endif
}

// The sign a tower carries at a point, for the city to draw after the rings as it draws the
// flat buildings' signs: the LED band (an audio screen) or the neon sign down its face.
struct TowerScreen
{
    float4 box;      // its box, round the tower (along its face, from the line to the eye) and up
    float2 p;        // the point on it, in the same units
    float2 aa;       // a screen pixel there, across and up
    float cover;     // how much of the pixel it covers
    float size;      // a character's height; the band's height
    uint look;       // 8 for the LED band; else the neon sign, dressed as the city's word signs are
    uint word;       // the neon sign's word
    float id;        // the sign's own number
};

// Lays colour `colour` covering `cover` over premultiplied `under`.
float4 TOWER_Over(float4 under, float3 colour, float cover)
{
    return float4((under.rgb * (1.0 - cover)) + (colour * cover), under.a + ((1.0 - under.a) * cover));
}

// Round tower `w` seen at bearing `phi`, elevation `e`. `local` is the signs' light round it. Returns
// its colour (not premultiplied) and how much of the pixel it covers, as Facade does; adds the
// light it throws to `glow`; `screen` says where its LED band or neon sign is, for the city to
// draw after the rings.
// Below the street it is seen again, in the wet asphalt, as Facade's buildings are.
float4 TOWER_Draw(Tower w, float phi, float e, float pixel, float clock, float3 local, inout float3 glow, out TowerScreen screen)
{
    screen = (TowerScreen)0;
    screen.box = NO_BOX;
    float ce = max(cos(e), 0.05);
    float slope = tan(clamp(e, -1.3, 1.45));
    float turn = phi - w.bearing;
    turn -= TAU * round(turn / TAU);
    // How far beside the axis the ray passes, and how far out it is when it passes it.
    float x = w.Dc * sin(turn);
    float along = w.Dc * cos(turn);
    // Where the ray reaches the wet street before the tower, the tower is seen mirrored: from an
    // eye as far below the street, looking up as steeply; blurred, rippled and dimmer.
    float mirrored = ((slope < 0.0) && ((EYE / -slope) < TOWER_Cylinder(x, along, w.R).x)) ? 1.0 : 0.0;
    float2 ray = (mirrored > 0.5) ? float2(-slope, -EYE) : float2(slope, EYE);
    float2 aa = float2(pixel / ce, pixel / (ce * ce)) * ((mirrored > 0.5) ? float2(3.0, 6.0) : float2(1.0, 1.0));
    float shine = lerp(1.0, 0.10 + (0.42 * exp(e / 0.10)), mirrored);
    float roof = w.top + w.hcrown;
    float crown = roof + ((w.orb > 0.0) ? ((2.35 * w.orb) + (0.4 * w.mast)) : (w.dome + w.mast));
    // Nothing of it beside it, or above the tip of its mast.
    float wide = w.R * (1.0 + TOWER_BAND_OUT);
    [branch]
    if ((abs(x) > wide + (2.0 * aa.x * along)) || ((((along - wide) * ray.x) + ray.y) > crown + (2.0 * aa.y * along)))
    {
        return float4(0.0, 0.0, 0.0, 0.0);
    }
    float4 acc = float4(0.0, 0.0, 0.0, 0.0);

    // The masts, behind the dome: a tall one on the axis with a blinking red lamp, and two short
    // ones toward the front of the crown. Grey steel, lit a little from below, so they show
    // against the night.
    float2 m = TOWER_Mast(x, along, roof, crown, 0.0032, ray, aa);
    float lamp = m.y * Beacon(w.id, clock);
    [unroll]
    for (int k = 0; k < 2; k++)
    {
        float a = turn + ((k == 0) ? -0.9 : 0.9);
        float2 s = TOWER_Mast(x - (0.5 * w.rcrown * sin(a)), along - (0.5 * w.rcrown * cos(a)), roof, roof + (0.85 * w.dome) + (w.mast * (0.30 + (0.15 * k))), 0.0020, ray, aa);
        m.x = max(m.x, s.x);
    }
    // The lit sphere's stalk.
    [branch]
    if (w.orb > 0.0)
    {
        m.x = max(m.x, TOWER_Mast(x, along, roof, roof + (1.35 * w.orb), 0.22 * w.orb, ray, aa).x);
    }
    acc = TOWER_Over(acc, float3(0.095, 0.088, 0.110) + (local * 0.3), m.x);
    acc = TOWER_Over(acc, float3(1.0, 0.16, 0.12), lamp);

    // The dome: the top half of a squat ellipsoid on the crown drum, `a` round and `b` high. On
    // the tiered towers it is lit glass with ribs, like the lantern under it; on the others metal.
    // Or the lit sphere in its place, a little wider than the drum, held up on a short stalk so
    // that from below it shows as a ball, not a dome behind the drum's edge.
    {
        bool orb = w.orb > 0.0;
        float a = orb ? w.orb : (w.rcrown * 0.97);
        float b = orb ? w.orb : w.dome;
        float middle = roof + (orb ? (1.35 * w.orb) : 0.0);
        float k2 = (a * a) / (b * b);
        float c0 = ray.y - middle;
        float A = 1.0 + (k2 * ray.x * ray.x);
        float B = (-2.0 * along) + (2.0 * k2 * ray.x * c0);
        float C = (along * along) + (x * x) + (k2 * c0 * c0) - (a * a);
        float near = -B / (2.0 * A);
        float miss = sqrt(max(C + (a * a) - ((B * B) / (4.0 * A)), 0.0));
        float t = near - (sqrt(max((B * B) - (4.0 * A * C), 0.0)) / (2.0 * A));
        float up = ((near * ray.x) + c0) * sqrt(k2) / a;
        float cover = saturate(0.5 + ((a - miss) / (aa.x * near * lerp(1.0, sqrt(k2), saturate(abs(up)))))) * step(0.0, near);
        float hy = (t * ray.x) + ray.y - middle;
        float3 normal = normalize(float3(x / (a * a), hy / (b * b), (along - t) / (a * a)));
        float theta = atan2(x, along - t) - turn;
        float facing = saturate(dot(normal, float3(0.0, -ray.x, 1.0)) / sqrt(1.0 + (ray.x * ray.x)));
        float3 colour = TOWER_Metal(w, float3(0.050, 0.050, 0.064), theta, facing) + (float3(0.02, 0.02, 0.05) * normal.y);
        [branch]
        if (w.style == 1)
        {
            float ribs = saturate(0.5 + ((abs(frac(theta * 8.0 / TAU) - 0.5) - 0.44) * TAU * a / (8.0 * aa.x * t)));
            colour = lerp((w.neon * 0.30 * (1.0 - (0.5 * saturate(hy / b)))) + (colour * 0.4), colour, ribs * 0.85);
        }
        else if (orb)
        {
            colour = TOWER_Orb(w, theta, asin(clamp(normal.y, -1.0, 1.0)), facing, aa.x * t / (a * max(facing, 0.2)), clock);
            // A little of its light in the air close round it.
            glow += w.orb_light * 0.05 * exp(-max(miss - a, 0.0) / (0.15 * a)) * shine;
        }
        acc = TOWER_Over(acc, colour, cover);
        // Seen from below, the sphere hides the mast's tip, lamp and all.
        lamp *= 1.0 - cover;
    }

    // The tiers' walls and the crown drum: the lowest the ray meets is in front.
    float body = 0.0;
    float pick = 0.0;
    float picked = 0.0;
    float2 rim = float2(0.0, 0.0);
    float3 rim_colour = float3(0.0, 0.0, 0.0);
    [loop]
    for (int i = 0; i < 4; i++)
    {
        if (i > w.tiers)
        {
            break;
        }
        float r = TOWER_PartRadius(w, i);
        float y1 = TOWER_PartTop(w, i);
        float c = TOWER_Solid(x, along, r, TOWER_PartBase(w, i), y1, ray, aa);
        if ((picked < 0.5) && (c > picked))
        {
            pick = i;
            picked = c;
        }
        body = 1.0 - ((1.0 - body) * (1.0 - c));
        // The ledge round its top, standing out, its underside lit by the street; on the tiered
        // towers above the first, a ring of neon with lights chasing round it.
        float t;
        float h;
        float rr = r * (1.0 + TOWER_LIP);
        float2 ledge = TOWER_Ring(x, along, r, rr, y1 - TOWER_LIP_HEIGHT, y1, ray, aa, t, h);
        float theta = asin(clamp(x / rr, -1.0, 1.0)) - turn;
        float facing = sqrt(saturate(1.0 - ((x * x) / (rr * rr))));
        float3 face = TOWER_Metal(w, float3(0.085, 0.085, 0.10), theta, facing) + (local * 0.4);
        float lights = ((w.style == 1) && (i >= 1)) ? 1.0 : 0.0;
        float chase = 0.55 + (0.45 * cos((theta * 40.0) - (Ease(clock) * TAU * 3.0)));
        float tube = saturate(0.5 + ((0.0035 - abs(h - (y1 - (0.5 * TOWER_LIP_HEIGHT)))) / (aa.y * t))) * lights;
        face = lerp(face, w.neon * lerp(0.55, chase, saturate((rr * 0.16 / (aa.x * along)) - 1.0)), tube);
        float3 under = float3(0.06, 0.035, 0.05) + (local * 0.5) + (w.neon * 0.12 * lights);
        float cover = ledge.x + ledge.y;
        if (cover > rim.x + rim.y)
        {
            rim = ledge;
            rim_colour = lerp(under, face, ledge.x / max(cover, 0.0001));
        }
    }
    float r = TOWER_PartRadius(w, pick);
    float2 t = TOWER_Cylinder(x, along, r);
    float h = (t.x * ray.x) + ray.y;
    float q = max(t.y - along, 0.02 * r);
    float theta = asin(clamp(x / r, -1.0, 1.0)) - turn;
    // Where the ray meets the wall, a screen pixel round it grows toward the edges, where the
    // wall turns away; up it, it grows with the distance.
    float2 wall_aa = float2(aa.x * abs((along / q) - 1.0), aa.y * t.x);
    if (mirrored > 0.5)
    {
        theta += (0.002 / r) * sin((h * 150.0) + (Ease(clock) * TAU * 2.0));
    }
    float3 colour = TOWER_Wall(w, pick, r, theta, h, wall_aa, x / q, ray.x * r / q, q / r, clock, local);
    acc = TOWER_Over(acc, colour, body);
    acc = TOWER_Over(acc, rim_colour, saturate(rim.x + rim.y));

    // The LED band part way up: a screen in a housing that stands out from the wall, with a dark
    // frame above and below and its underside lit by the screen. Or the neon sign, on a thin
    // panel just off the wall of its tier. Each is drawn after the rings, from what `screen`
    // says; here the tower only leaves a dark gap for it. The band runs right round, but only its
    // near half and a little round the sides is ever seen, so its picture is laid out over that.
    [branch]
    if (w.style == 2)
    {
        float rb = w.rtop * (1.0 + TOWER_BAND_OUT);
        float frame = 0.06 * (w.band1 - w.band0);
        float tb;
        float hb;
        float2 band = TOWER_Ring(x, along, w.rtop, rb, w.band0 - frame, w.band1 + frame, ray, aa, tb, hb);
        float qb = max(along - tb, 0.02 * rb);
        float around = asin(clamp(x / rb, -1.0, 1.0)) - turn;
        float reach = ((0.5 * PI) + asin(saturate(rb / w.Dc))) * rb;
        screen.box = float4(-reach, reach, w.band0, w.band1);
        screen.p = float2(around * rb, hb);
        screen.aa = float2(aa.x * abs((along / qb) - 1.0) * rb, aa.y * tb);
        float inside = saturate(0.5 + (min(hb - w.band0, w.band1 - hb) / screen.aa.y));
        screen.cover = band.x * inside;
        // (Under 0.162 high, an audio screen shows a spectrum or a wave, never a ring of bars.)
        screen.size = min(w.band1 - w.band0, 0.16);
        screen.look = 8;
        screen.id = w.id + 17.0;
        float3 bezel = TOWER_Metal(w, float3(0.030, 0.030, 0.038), around, qb / rb) + (local * 0.3);
#if ENV
        // Reflections get the screen's average light.
        float3 face = lerp(bezel, AUDIO_Light(Pick(screen.id, 520u)) * 0.25 * NEON, inside);
#else
        float3 face = bezel * (1.0 - inside);
#endif
        float3 under = float3(0.10, 0.08, 0.17) + (local * 0.5);
        acc = TOWER_Over(acc, lerp(under, face, band.x / max(band.x + band.y, 0.0001)), saturate(band.x + band.y));
        // Its light in the air just round it, in its palette's colour.
        float2 off = float2(max(abs(x) - rb, 0.0), max(max(w.band0 - h, h - w.band1), 0.0));
        glow += AUDIO_Light(Pick(screen.id, 520u)) * 0.05 * exp(-length(off) / (0.03 + (0.01 * along))) * shine;
    }
#if !ENV
    else if (w.sign.y > 0.0)
    {
        // The panel stands just off the tier it hangs on.
        float rs = w.sign_r * 1.012;
        float ts = TOWER_Cylinder(x, along, rs).x;
        float qs = max(along - ts, 0.02 * rs);
        // Its width: a character and PAD either side.
        float half_ = 0.72 * w.sign.y;
        screen.box = float4(-half_, half_, w.sign.z, w.sign.w);
        screen.p = float2((asin(clamp(x / rs, -1.0, 1.0)) - turn - w.sign.x) * rs, (ts * ray.x) + ray.y);
        screen.aa = float2(aa.x * abs((along / qs) - 1.0) * rs, aa.y * ts);
        screen.cover = BoxCover(screen.p, screen.box, screen.aa) * saturate(0.5 + ((rs - abs(x)) / (aa.x * along)));
        screen.size = w.sign.y;
        screen.word = w.word;
        screen.id = w.id + 7.0;
        acc = TOWER_Over(acc, float3(0.0, 0.0, 0.0), screen.cover);
        // Its light on the wall round it and in the air, in its neon (as Dress picks it).
        glow += Neon(Pick(screen.id, 324u)) * 0.12 * exp(-BoxOutside(screen.p, screen.box) / 0.03) * shine;
    }
#endif
    // The lantern and the neon ledges, and the mast's lamp, light the air a little round them.
    float2 near_crown = float2(max(abs(x) - w.rtop, 0.0), max(abs(h - (w.top + (0.5 * w.hcrown))) - (0.5 * w.hcrown), 0.0));
    glow += ((w.style == 1) ? (w.neon * 0.06 * exp(-length(near_crown) / (0.02 + (0.008 * along)))) : float3(0.0, 0.0, 0.0)) * shine;
    glow += float3(1.0, 0.16, 0.12) * 0.25 * lamp * shine;

    float3 shown = acc.rgb / max(acc.a, 0.0001);
    // Mist low in the street, catching the neon; and in the street the reflection is laid over
    // the dark wet asphalt.
    float low = (mirrored > 0.5) ? -((along * slope) + EYE) : ((along * ray.x) + ray.y);
    shown = lerp(shown, (HAZE * 0.55) + (local * 2.0), 0.22 * exp(-max(low, 0.0) / 0.20));
    shown = lerp(float3(0.020, 0.017, 0.030), shown, shine);
    return float4(shown, acc.a);
}

// One building of a near ring.
struct Block
{
    float id;
    float present;   // 0 where the place is an open street
    float l;         // its sides, from the place's left edge
    float r;
    float top;       // its roof, above the street
    uint kind;       // 0 offices, 1 flats, 2 a narrow bar building, 3 an old concrete block,
                     // 4 a tower covered in billboards and screens, 5 a round tower
    float storey;    // one floor's height
    float bays;      // windows across
};

Block NearBlock(float id, float width, float low, float high)
{
    Block b;
    b.id = id;
    b.present = step(0.10, Pick(id, 1u));
    float kind = Pick(id, 5u);
    b.kind = (kind < 0.24) ? 0 : ((kind < 0.42) ? 1 : ((kind < 0.64) ? 2 : ((kind < 0.78) ? 3 : 4)));
    // Some places hold a round tower instead (drawn by TOWER_Draw): no flat building stands
    // there, so it has none of their signs.
    if (TOWER_Here(id, TOWER_CHANCE))
    {
        b.kind = 5;
        b.present = 0.0;
    }
    b.l = width * (0.02 + (0.10 * Pick(id, 2u)));
    b.r = width * (1.0 - (0.02 + (0.10 * Pick(id, 3u))));
    // A bar building is narrow, wedged in beside an alley.
    if (b.kind == 2)
    {
        b.r = b.l + ((b.r - b.l) * (0.55 + (0.25 * Pick(id, 4u))));
    }
    b.top = low + ((high - low) * pow(Pick(id, 6u), 1.6));
    b.storey = 0.050 + (0.014 * Pick(id, 7u));
    float bay = ((b.kind == 0) || (b.kind == 4)) ? 0.055 : ((b.kind == 1) ? 0.085 : ((b.kind == 2) ? 1.0 : 0.065));
    b.bays = max(1.0, round((b.r - b.l) / bay));
    return b;
}

// Whether a block of offices steps in near its top.
bool Setback(Block b)
{
    return (b.kind == 0) && (Pick(b.id, 9u) < 0.4);
}

// A sign on a near building.
struct Sign
{
    float4 box;       // left, right, bottom, top
    float size;       // a character's height
    uint word;        // WORD_COUNT until it is picked, when the sign is drawn
    float vertical;   // 1 for a word that runs down; 2 on a round tower's face (TOWER_Sign), where
                      // a word runs down and is never a restaurant's board, and an audio screen
                      // runs a ticker along its top instead of its word
    uint look;        // 0 neon tube, 1 filled neon, 2 ink on a lit box, 3 dots of light,
                      // 4 a stack of small tenants' signs, 5 a video screen, 6 an LED ticker,
                      // 7 an advert poster, 8 an audio screen (a music spectrum, a wave or
                      // a ring of bars, with its word along the top), 9 the ramen shop's big
                      // sign, 10 the high score board. A share of looks 0, 1 and 3 are drawn as restaurants' boards.
    float3 colour;    // the light; on a lit box, the box's
    float3 trim;      // the tube round the edge; on a lit box, the ink
    float id;         // for its flicker, its word and what a screen shows
};

// The margin round the words on a sign, in characters.
static const float PAD = 0.22;

Sign Blank()
{
    Sign s;
    s.box = NO_BOX;
    s.size = 1.0;
    s.word = WORD_COUNT;
    s.vertical = 0.0;
    s.look = 0;
    s.colour = float3(0.0, 0.0, 0.0);
    s.trim = float3(0.0, 0.0, 0.0);
    s.id = 0.0;
    return s;
}

// Whether a sign is there at all.
bool Shown(Sign s)
{
    return s.box.z < s.box.w;
}

// How a sign is lit, and in what colours.
void Dress(inout Sign s, float id)
{
    float pick = Pick(id, 313u);
    s.look = (pick < 0.34) ? 0 : ((pick < 0.66) ? 1 : ((pick < 0.84) ? 2 : 3));
    s.colour = Neon(Pick(id, 324u));
    s.trim = Neon(Pick(id, 335u));
    s.id = id;
    if (s.look == 2)
    {
        // A pale box, lit from inside, with red or near-black lettering.
        s.colour = lerp(float3(0.96, 0.93, 0.92), s.colour, 0.14);
        s.trim = (Pick(id, 346u) < 0.6) ? float3(0.72, 0.05, 0.10) : float3(0.07, 0.05, 0.09);
    }
}

// ---------------------------------------------------------------------------------------------
// Restaurant signs: neon-tube pictograms of food and drink, the boards they hang on, and the name
// board of an original ramen shop, Menya Yugemaru ("the steam-round noodle shop"), with a giant
// bowl of ramen sitting on it (the bowl and its mascot are in neotokyo_holograms.hlsl).
//
// These are faces: each gives the colour of one point of a sign, and the city draws the sign as
// it draws a poster (look 7 in SignFace), its words over the picture. Words are not drawn here:
// each face hands back the box its words go in, for the city's one lookup of the characters.
//
// Everything moves with the eased sky clock in ways that read either way round, as the clock
// swings up and back down: steam sways, runs of tubes light one after
// another and hold (and go out one after another as the clock comes back), bulbs chase.
//
// Two parts, for two places in neotokyo_functions.hlsl. The first, the names and numbers, goes
// after Dress(), so TowerSign can place the ramen shop's sign. The second, the faces, goes just
// before SignFace(), after the helpers it uses: Ease, Neon, Pick, Fill, RoundBox, Segment,
// SparkleShape, BoxCover, BoxDepth, NO_BOX, TAU and PI. A share of the city's word signs is
// drawn as restaurants' boards where the signs are drawn (FOOD_IsBoard), so the rings' loop,
// where signs are laid out, barely changes. Every board path costs compile time, so there are
// few pictograms and boards, and each pictogram draws its tubes from four calls.

// =============================================================================================
// FOOD PART 1: after Dress().

// The pictograms, by number. (FOOD_WORD, written with the glyph table, has a word for each.)
static const uint FOOD_RAMEN = 0;      // a bowl, chopsticks lifting noodles, steam
static const uint FOOD_SUSHI = 1;      // a piece of nigiri
static const uint FOOD_YAKITORI = 2;   // a skewer of chicken and leek
static const uint FOOD_BEER = 3;       // a mug of beer
static const uint FOOD_COFFEE = 4;     // a cup of coffee on its saucer
static const uint FOOD_ICONS = 5;

// The sign boards, by number.
static const uint FOOD_UPRIGHT = 0;    // tall: the pictogram at the top, one word running down
static const uint FOOD_WIDE = 1;       // long: the pictogram at the left, a word, a short line under it
static const uint FOOD_LANTERN = 2;    // a small red paper lantern with a word running down it

// The tubes' colours, held at or below 0.85 (green and cyan lower, as the eye takes them for
// brighter) so they do not glare under the game's bloom.
static const float3 FOOD_PINK = float3(0.85, 0.22, 0.50);
static const float3 FOOD_RED = float3(0.85, 0.16, 0.14);
static const float3 FOOD_AMBER = float3(0.85, 0.50, 0.14);
static const float3 FOOD_YELLOW = float3(0.80, 0.68, 0.22);
static const float3 FOOD_WHITE = float3(0.72, 0.74, 0.84);
static const float3 FOOD_CYAN = float3(0.16, 0.58, 0.80);
static const float3 FOOD_GREEN = float3(0.22, 0.66, 0.32);
static const float3 FOOD_VIOLET = float3(0.56, 0.32, 0.85);
static const float3 FOOD_SALMON = float3(0.85, 0.40, 0.24);

// A pictogram's tube radius, where the pictogram spans -1 to 1.
static const float FOOD_TUBE = 0.045;
// A distance that stands for no tube at all: far enough that not even a far sign's halo reaches.
static const float FOOD_NONE = 100.0;

// The light the ramen shop's sign throws into the air round it: warm, from its disc and board.
static const float3 FOOD_RAMEN_LIGHT = float3(0.80, 0.36, 0.22);
// The ramen shop's building: an office block of the second ring, 1.55 tall, at about 13 to 35
// degrees round, seen across the open street in the first ring (which has no buildings from 16
// to 103 degrees). Its only big sign is the shop's name board, low on its face, with the giant
// bowl of ramen on it and the mascot over that (the fifth hologram) before the floors above.
static const float FOOD_RAMEN_BLOCK = 1105.0;

// Which board suits a sign box `size` across and up: a tall narrow box an upright board, a
// squatter upright one a lantern (FOOD_IsBoard keeps lanterns small), a long one a neon board.
uint FOOD_LayoutFor(float2 size)
{
    return (size.x < 0.45 * size.y) ? FOOD_UPRIGHT : ((size.x < size.y) ? FOOD_LANTERN : FOOD_WIDE);
}

// A restaurant board's pictogram, and the number its animations start from, from its sign's id.
// Its board follows from the shape of its box (FOOD_LayoutFor).
uint FOOD_IconOf(float id)
{
    return min((uint)(Pick(id, 930u) * FOOD_ICONS), FOOD_ICONS - 1);
}

float FOOD_SeedOf(float id)
{
    return Pick(id, 932u);
}

// Which made-up brand an advert is for: 0 Kira Cola, 1 ZAPP, 2 HOSHI, 3 a cup of ramen.
uint Brand(Sign s)
{
    return min((uint)(Pick(s.id, 700u) * 8.0), 7u);
}

// Each brand's poster colour and the colour of its lettering: Kira Cola, ZAPP, HOSHI, KURO
// Coffee, Sora Beer, BIG BUN, ONPU and the ramen.
static const float3 BRAND_GROUND[8] = {
    float3(0.80, 0.04, 0.08), float3(0.02, 0.02, 0.025), float3(0.05, 0.08, 0.32), float3(0.20, 0.10, 0.05),
    float3(0.10, 0.36, 0.72), float3(0.92, 0.40, 0.06), float3(0.28, 0.07, 0.42), float3(0.90, 0.66, 0.08) };
static const float3 BRAND_INK[8] = {
    float3(0.98, 0.97, 0.95), float3(0.55, 1.00, 0.15), float3(0.86, 0.95, 1.00), float3(0.98, 0.80, 0.45),
    float3(0.98, 0.98, 1.00), float3(1.00, 0.96, 0.86), float3(1.00, 0.48, 0.80), float3(0.85, 0.08, 0.06) };

// Makes `s` an advert for its brand: look, colours and lettering.
void Advertise(inout Sign s, float id, float height)
{
    s.look = 7;
    s.id = id;
    s.size = height;
    uint brand = Brand(s);
    s.colour = BRAND_GROUND[brand];
    s.trim = BRAND_INK[brand];
}

// The big sign near the top of tall buildings: one to three characters nearly as wide as the
// building, or a video screen; on a billboard tower, a screen wrapped right across its face.
Sign TowerSign(Block b)
{
    Sign s = Blank();
    // The high score board (look 10, SCORE_Board), low on the face of the first ring's billboard
    // tower at -60 to -20 degrees, where it is seen looking along the street.
    if ((b.id == 1003.0) && (b.present > 0.5))
    {
        float across = 0.62 * (b.r - b.l);
        float top = min(b.top - 0.06, 0.60);
        float middle = (b.l + b.r) * 0.5;
        s.box = float4(middle - (across * 0.5), middle + (across * 0.5), top - (1.14 * across), top);
        s.look = 10;
        s.id = b.id;
        s.size = 1.14 * across;
        s.colour = float3(0.50, 0.20, 0.55);
        s.trim = s.colour;
        return s;
    }
    // The ramen shop Menya Yugemaru's name board (look 9), low across its face, its top where
    // the giant bowl sits on it (at HOLO_PLACES[4].w, and the cut-off's height over that).
    if ((b.id == FOOD_RAMEN_BLOCK) && (b.present > 0.5))
    {
        float across = 0.94 * (b.r - b.l);
        float top = 0.312;
        float middle = (b.l + b.r) * 0.5;
        s.box = float4(middle - (across * 0.5), middle + (across * 0.5), top - (0.27 * across), top);
        s.look = 9;
        s.id = b.id;
        s.size = 0.27 * across;
        s.colour = FOOD_RAMEN_LIGHT;
        s.trim = FOOD_RAMEN_LIGHT;
        return s;
    }
    if ((b.present < 0.5) || (b.kind == 1) || (b.top < 0.45))
    {
        return s;
    }
    float w = b.r - b.l;
    if (Setback(b))
    {
        w *= 0.64;
    }
    float middle = (b.l + b.r) * 0.5;
    // A tall advert poster for a made-up brand on many, most often on the blank face of an old
    // concrete block.
    if ((b.top > 0.55) && (Pick(b.id, 44u) < ((b.kind == 3) ? 0.72 : 0.42)))
    {
        float across = w * ((b.kind == 2) ? 0.62 : 0.66);
        float height = min(across * 2.0, b.top * 0.55);
        float top = b.top - 0.06;
        s.box = float4(middle - (across * 0.5), middle + (across * 0.5), top - height, top);
        Advertise(s, b.id + 11.0, height);
        return s;
    }
    if ((b.kind == 3) || (b.top < ((b.kind == 4) ? 0.45 : 0.75)) || ((b.kind != 4) && (Pick(b.id, 40u) > 0.75)))
    {
        return s;
    }
    if ((b.kind == 4) || ((b.kind == 0) && (Pick(b.id, 41u) < 0.45)))
    {
        float height = ((b.kind == 4) ? 0.44 : 0.46) * w;
        float span = (b.kind == 4) ? (0.5 * w) + 0.004 : 0.45 * w;
        float top = (b.kind == 4) ? (b.top - 0.03) : (b.top * (0.62 - (0.10 * Pick(b.id, 43u))));
        s.box = float4(middle - span, middle + span, top - height, top);
        Dress(s, b.id + 3.0);
        s.look = 5;
        s.size = height;
        // On half of them, an audio screen, lit in a neon close to its bars' colour, so the
        // light it throws and its reflection match them.
        if ((b.kind == 4) && (Pick(b.id, 48u) < 0.5))
        {
            s.look = 8;
            s.colour = AUDIO_Light(Pick(s.id, 520u));
            s.trim = s.colour;
        }
        return s;
    }
    float size = 0.40 * w;
    uint word = PickWord(b.id, 440u, min(floor(((b.top * 0.40) / size) - (2.0 * PAD)), 3.0));
    if (word >= WORD_COUNT)
    {
        return s;
    }
    float n = WORDS[word].y;
    float across = (1.0 + (2.0 * PAD)) * size;
    float top = b.top - 0.05;
    s.box = float4(middle - (across * 0.5), middle + (across * 0.5), top - ((n + (2.0 * PAD)) * size), top);
    s.size = size;
    s.word = word;
    s.vertical = 1.0;
    Dress(s, b.id + 3.0);
    return s;
}

// The signs that hang out from the sides of buildings, upright, reaching past the wall: one on
// most buildings (`which` 0), and on many a second on the other side (`which` 1), a little
// smaller or larger and starting at its own height. On a bar building the first is a tall stack
// of the tenants' small signs; its other side has the fire escape, so it has no second.
Sign SideSign(Block b, float width, Sign tower, uint which)
{
    Sign s = Blank();
    float chance = (which == 0) ? ((b.kind == 2) ? 1.0 : 0.85) : ((b.kind == 2) ? 0.0 : 0.55);
    if ((b.present < 0.5) || (b.top < ((which == 0) ? 0.30 : 0.45)) || (Pick(b.id, 50u + (which * 7u)) > chance))
    {
        return s;
    }
    float w = b.r - b.l;
    float size = clamp(0.15 * w, 0.030, 0.056) * ((which == 0) ? 1.0 : (0.8 + (0.35 * Pick(b.id, 58u))));
    float across = (1.0 + (2.0 * PAD)) * size;
    bool on_left = (Pick(b.id, 51u) < 0.5) == (which == 0);
    float left = on_left ? (b.l - (0.30 * across)) : (b.r - (0.70 * across));
    left = clamp(left, 0.005, width - across - 0.005);
    float bottom = GROUND + 0.035 + ((which == 0) ? 0.0 : (b.top * 0.15 * Pick(b.id, 59u)));
    float top = min(b.top - 0.04, bottom + (b.top * (0.45 + (0.35 * Pick(b.id, 52u + which)))));
    top = Shown(tower) ? min(top, tower.box.z - 0.012) : top;
    if (top - bottom < 2.0 * size)
    {
        return s;
    }
    s.size = size;
    s.vertical = 1.0;
    s.id = b.id + 5.0 + (which * 2.0);
    if ((b.kind == 2) && (which == 0))
    {
        s.look = 4;
        s.box = float4(left, left + across, bottom, top);
        return s;
    }
    uint word = PickWord(b.id, 530u + (which * 30u), min(floor(((top - bottom) / size) - (2.0 * PAD)), 5.0));
    if (word >= WORD_COUNT)
    {
        return s;
    }
    float n = WORDS[word].y;
    s.box = float4(left, left + across, top - ((n + (2.0 * PAD)) * size), top);
    s.word = word;
    Dress(s, s.id);
    return s;
}

// The board that stands on the roof of some lower buildings, the word running across it. Not
// on a building that has a tower sign.
Sign RoofSign(Block b, float width, Sign tower)
{
    Sign s = Blank();
    if ((b.present < 0.5) || (b.top > 1.1) || (Pick(b.id, 60u) > 0.65) || Shown(tower))
    {
        return s;
    }
    float w = b.r - b.l;
    // Some roofs carry an advert billboard rather than a word.
    if (Pick(b.id, 63u) < 0.45)
    {
        float wide = min(0.94 * w, width - 0.01);
        float tall = clamp(0.40 * wide, 0.07, 0.16);
        float centre = clamp((b.l + b.r) * 0.5, (wide * 0.5) + 0.005, width - (wide * 0.5) - 0.005);
        float foot = b.top + 0.03;
        s.box = float4(centre - (wide * 0.5), centre + (wide * 0.5), foot, foot + tall);
        Advertise(s, b.id + 13.0, tall);
        return s;
    }
    float size = 0.045 + (0.035 * Pick(b.id, 61u));
    uint word = PickWord(b.id, 620u, floor(((0.98 * w) / size) - (2.0 * PAD)));
    if (word >= WORD_COUNT)
    {
        return s;
    }
    float n = WORDS[word].y;
    size = min(size, (0.98 * w) / (n + (2.0 * PAD)));
    float across = (n + (2.0 * PAD)) * size;
    float middle = clamp((b.l + b.r) * 0.5, (across * 0.5) + 0.005, width - (across * 0.5) - 0.005);
    float bottom = b.top + 0.03;
    s.box = float4(middle - (across * 0.5), middle + (across * 0.5), bottom, bottom + ((1.0 + (2.0 * PAD)) * size));
    s.size = size;
    s.word = word;
    Dress(s, b.id + 6.0);
    return s;
}

// How tall a band of floors is on a building whose face is covered in panels.
float BandHeight(Block b)
{
    return b.storey * (2.0 + floor(Pick(b.id, 90u) * 2.0));
}

// The panel on the band of floors at height `h`: a billboard with a word, a small video screen,
// or an LED ticker along the ledge, on most bands of a billboard tower and on some bands of the
// others. Panels stay below `ceiling`, where the tower sign starts, and clear of the side sign.
// The billboard's word is picked when it is drawn.
Sign BandSign(Block b, float h, float ceiling, Sign side, Sign other)
{
    Sign s = Blank();
    float chance = (b.kind == 4) ? 0.95 : ((b.kind == 2) ? 0.55 : ((b.kind == 0) ? 0.45 : ((b.kind == 3) ? 0.42 : 0.20)));
    float band = BandHeight(b);
    float k = floor((h - GROUND - 0.02) / band);
    float bottom = GROUND + 0.02 + (k * band);
    float roof = Setback(b) ? (b.top * 0.80) : (b.top - 0.05);
    float band_id = (b.id * 64.0) + k;
    if ((b.present < 0.5) || (k < 0.0) || (bottom + band > min(roof, ceiling)) || (Pick(band_id, 91u) > chance))
    {
        return s;
    }
    float l = b.l + 0.006;
    float r = b.r - 0.006;
    [unroll]
    for (int k2 = 0; k2 < 2; k2++)
    {
        // (HLSL cannot choose between two structs with ?:.)
        Sign upright = side;
        if (k2 == 1)
        {
            upright = other;
        }
        if (Shown(upright) && (upright.box.w > bottom) && (upright.box.z < bottom + band))
        {
            if (upright.box.x < (b.l + b.r) * 0.5)
            {
                l = max(l, upright.box.y + 0.008);
            }
            else
            {
                r = min(r, upright.box.x - 0.008);
            }
        }
    }
    if (r - l < 0.06)
    {
        return s;
    }
    float pick = Pick(band_id, 92u);
    if (pick < 0.22)
    {
        // An LED ticker along the ledge, its text sliding to and fro with the clock as some
        // LED signs bounce a message.
        float height = band * 0.26;
        float base = bottom + (band * 0.04);
        s.box = float4(l, r, base, base + height);
        s.size = height * 0.80;
        s.look = 6;
        s.id = band_id;
        float hue = Pick(band_id, 93u);
        s.colour = (hue < 0.5) ? float3(1.00, 0.62, 0.16) : ((hue < 0.8) ? float3(1.00, 0.20, 0.14) : float3(0.30, 1.00, 0.45));
        s.trim = s.colour;
        return s;
    }
    float share = (b.kind == 4) ? 1.0 : (0.55 + (0.45 * Pick(band_id, 94u)));
    float across = (r - l) * share;
    float left = l + (((r - l) - across) * Pick(band_id, 95u));
    float height = band * (0.62 + (0.22 * Pick(band_id, 96u)));
    float base = bottom + ((band - height) * 0.5);
    s.box = float4(left, left + across, base, base + height);
    Dress(s, band_id);
    if (pick < 0.38)
    {
        s.look = 5;
        s.size = height;
        if (Pick(band_id, 98u) < 0.45)
        {
            s.look = 8;
            s.colour = AUDIO_Light(Pick(s.id, 520u));
            s.trim = s.colour;
        }
    }
    else if (pick < 0.62)
    {
        Advertise(s, band_id + 0.5, height);
    }
    else
    {
        s.size = height / (1.0 + (2.0 * PAD));
    }
    return s;
}

// How many shops share the ground floor.
float Shops(Block b)
{
    return 1.0 + floor(Pick(b.id, 20u) * 3.0);
}

// The sign over the shop the point is in front of.
Sign ShopSign(Block b, float x)
{
    Sign s = Blank();
    float shops = Shops(b);
    float span = (b.r - b.l) / shops;
    float k = clamp(floor((x - b.l) / span), 0.0, shops - 1.0);
    float shop = (b.id * 4.0) + k;
    if ((b.present < 0.5) || (Pick(shop, 70u) > 0.95))
    {
        return s;
    }
    float size = 0.022 / (1.0 + (2.0 * PAD));
    uint word = PickWord(shop, 700u, floor(((0.9 * span) / size) - (2.0 * PAD)));
    if (word >= WORD_COUNT)
    {
        return s;
    }
    float across = (WORDS[word].y + (2.0 * PAD)) * size;
    float middle = b.l + ((k + 0.5) * span);
    s.box = float4(middle - (across * 0.5), middle + (across * 0.5), GROUND - 0.026, GROUND - 0.004);
    s.size = size;
    s.word = word;
    Dress(s, shop + 9.0);
    return s;
}

// ---------------------------------------------------------------------------------------------
// What the video screens show: an idol's smiling face, a waving rice-ball mascot, a cold drink,
// or slow waves of colour, each swaying, blinking or waving with the eased clock. `c` is the
// point against the picture, -1 to 1 across and up, and `px` a screen pixel in those units.

// How much of a shape covers a point, from its distance `d` (negative inside), a pixel `px` wide.
float Fill(float d, float px)
{
    return saturate(0.5 - (d / px));
}

// An idol's face, smiling and blinking now and then, her head tilting a little.
float3 Idol(float2 c, float px, float clock, float seed, float3 background)
{
    float sway = Ease(clock) * TAU;
    c.y -= 0.04 * sin((sway * 2.0) + (seed * 3.0));
    float tilt = 0.10 * sin((sway * 1.3) + (seed * 6.0));
    c = float2((c.x * cos(tilt)) - (c.y * sin(tilt)), (c.x * sin(tilt)) + (c.y * cos(tilt)));
    float hue = frac(seed * 7.3);
    float3 hair = (hue < 0.3) ? float3(0.18, 0.09, 0.07) : ((hue < 0.55) ? float3(0.95, 0.48, 0.68) : ((hue < 0.8) ? float3(0.07, 0.07, 0.15) : float3(0.95, 0.80, 0.48)));
    float3 skin = float3(1.00, 0.86, 0.77);
    float3 colour = background;
    // Hair behind the face, down to the shoulders, and her shoulders in a bright top.
    float crown = length((c - float2(0.0, 0.12)) / float2(0.92, 0.92)) - 1.0;
    float2 fall = abs(c - float2(0.0, -0.38)) - float2(0.86, 0.52);
    float behind = min(crown, length(max(fall, 0.0)) + min(max(fall.x, fall.y), 0.0) - 0.06);
    colour = lerp(colour, hair * 0.85, Fill(behind, px));
    float shoulders = length((c - float2(0.0, -1.35)) / float2(1.05, 0.55)) - 1.0;
    colour = lerp(colour, lerp(float3(1.0, 1.0, 1.0), Neon(frac(seed * 3.1)), 0.5) * 0.9, Fill(shoulders * 0.5, px));
    // The face.
    float face = (length((c - float2(0.0, -0.08)) / float2(0.68, 0.80)) - 1.0) * 0.7;
    colour = lerp(colour, skin, Fill(face, px));
    // A fringe over the forehead, cut in soft points.
    float fringe = (0.32 - (0.07 * abs(sin(c.x * 7.5)))) - c.y;
    colour = lerp(colour, hair, Fill(max(fringe, crown), px));
    // Eyes, both from one: big and dark with a bright catch-light, closing for a blink.
    float beat = frac((Ease(clock) * 3.0) + seed);
    float open = 1.0 - (0.88 * smoothstep(0.80, 0.84, beat) * (1.0 - smoothstep(0.88, 0.92, beat)));
    float2 e = float2(abs(c.x), c.y) - float2(0.29, 0.02);
    float eye = (length(e / float2(0.13, (0.17 * open) + 0.015)) - 1.0) * 0.13;
    colour = lerp(colour, float3(0.10, 0.06, 0.16), Fill(eye, px));
    float iris = (length((e + float2(0.0, 0.03)) / float2(0.095, (0.12 * open) + 0.01)) - 1.0) * 0.095;
    colour = lerp(colour, lerp(float3(0.55, 0.30, 0.85), float3(0.20, 0.10, 0.40), saturate((e.y + 0.1) * 4.0)), Fill(iris, px) * step(0.3, open));
    float catchlight = length(e - float2(0.035, 0.06)) - 0.035;
    colour = lerp(colour, float3(1.0, 1.0, 1.0), Fill(catchlight, px) * step(0.3, open));
    // Pink cheeks and an open smile.
    colour += float3(0.30, 0.04, 0.08) * exp(-dot(e - float2(0.12, -0.26), e - float2(0.12, -0.26)) / 0.012);
    float2 m = (c - float2(0.0, -0.40)) / float2(0.15, 0.11);
    float smile = max(length(m) - 1.0, m.y) * 0.11;
    colour = lerp(colour, float3(0.62, 0.12, 0.18), Fill(smile, px));
    float tongue = (length((c - float2(0.0, -0.48)) / float2(0.08, 0.04)) - 1.0) * 0.04;
    colour = lerp(colour, float3(1.0, 0.45, 0.50), Fill(max(tongue, smile), px));
    return colour;
}

// The distance to a rounded triangle, pointing up, `r` across: the shape of a rice ball.
float RiceBall(float2 p, float r)
{
    float k = sqrt(3.0);
    p.x = abs(p.x) - r;
    p.y = p.y + (r / k);
    if ((p.x + (k * p.y)) > 0.0)
    {
        p = float2(p.x - (k * p.y), (-k * p.x) - p.y) / 2.0;
    }
    p.x -= clamp(p.x, -2.0 * r, 0.0);
    return -length(p) * sign(p.y);
}

// A rice-ball mascot, hopping and waving.
float3 Mascot(float2 c, float px, float clock, float seed, float3 background)
{
    float sway = Ease(clock) * TAU;
    c.y -= 0.06 * abs(sin((sway * 2.5) + (seed * 5.0)));
    float3 colour = background;
    // A little arm, waving.
    float wave = 0.6 + (0.5 * sin((sway * 3.0) + seed));
    float2 a = c - float2(0.55, -0.20);
    a = float2((a.x * cos(wave)) + (a.y * sin(wave)), (-a.x * sin(wave)) + (a.y * cos(wave)));
    float arm = length(a - float2(0.0, clamp(a.y, 0.0, 0.30))) - 0.08;
    colour = lerp(colour, float3(0.97, 0.96, 0.92), Fill(arm, px));
    // The body, and its strip of seaweed.
    float body = RiceBall(c - float2(0.0, -0.10), 0.62) - 0.20;
    colour = lerp(colour, float3(0.97, 0.96, 0.92), Fill(body, px));
    float2 band = abs(c - float2(0.0, -0.62)) - float2(0.30, 0.20);
    float nori = max(length(max(band, 0.0)) + min(max(band.x, band.y), 0.0), body);
    colour = lerp(colour, float3(0.06, 0.12, 0.08), Fill(nori, px));
    // Dot eyes, a small smile and pink cheeks.
    float2 e = float2(abs(c.x), c.y) - float2(0.19, -0.02);
    float eye = length(e / float2(0.055, 0.075)) - 1.0;
    colour = lerp(colour, float3(0.05, 0.05, 0.06), Fill(eye * 0.055, px));
    colour = lerp(colour, float3(1.0, 1.0, 1.0), Fill(length(e - float2(0.015, 0.025)) - 0.018, px));
    float mouth = abs(length(c - float2(0.0, -0.10)) - 0.09) - 0.018;
    colour = lerp(colour, float3(0.45, 0.10, 0.12), Fill(max(mouth, c.y + 0.10), px));
    colour += float3(0.35, 0.05, 0.10) * exp(-dot(e - float2(0.12, -0.16), e - float2(0.12, -0.16)) / 0.006) * Fill(body, px);
    return colour;
}

// A cold can of drink with a shine running down it and a few bubbles round it.
float3 Drink(float2 c, float px, float clock, float seed, float3 background, float3 brand)
{
    float sway = Ease(clock) * TAU;
    float3 colour = background;
    float2 can = abs(c - float2(0.0, -0.02)) - float2(0.30, 0.68);
    float shape = length(max(can, 0.0)) + min(max(can.x, can.y), 0.0) - 0.08;
    float3 metal = lerp(float3(0.55, 0.58, 0.62), float3(0.95, 0.96, 0.98), 0.5 + (0.5 * cos(c.x * 6.0)));
    metal = lerp(metal, brand, step(abs(c.y + 0.05), 0.30) * 0.85);
    metal += 0.5 * exp(-pow((c.x + 0.14 + (0.04 * sin(sway))) / 0.05, 2.0));
    colour = lerp(colour, metal, Fill(shape, px));
    // Bubbles round it.
    float2 cell = floor((c + 2.0) * 3.0);
    float2 local = frac((c + 2.0) * 3.0) - 0.5;
    float2 jitter = (float2(Pick3(cell, seed * 97.0, 61u), Pick3(cell, seed * 97.0, 62u)) - 0.5) * 0.5;
    float bubble = abs(length(local - jitter) - 0.12) - 0.02;
    colour = lerp(colour, float3(0.9, 0.97, 1.0), Fill(bubble / 3.0, px) * step(0.55, Pick3(cell, seed * 97.0, 63u)) * step(0.0, shape));
    return colour;
}

// What a screen shows at point `c`, -1 to 1 across and up a square picture.
float3 Picture(Sign s, float2 c, float px, float clock)
{
    float sway = Ease(clock) * TAU;
    float seed = Pick(s.id, 500u);
    float choice = Pick(s.id, 501u);
    // Behind everything, a soft gradient in the screen's colours with a slow sheen.
    float3 background = lerp(s.colour, s.trim, saturate(0.5 + (0.35 * (c.x + c.y)) + (0.15 * sin(sway + (c.y * 2.0)))));
    background = lerp(background, float3(1.0, 1.0, 1.0), 0.10) * 0.55;
    float3 colour;
    [branch]
    if (choice < 0.38)
    {
        colour = Idol(c, px, clock, seed, background);
    }
    else if (choice < 0.68)
    {
        colour = Mascot(c, px, clock, seed, background);
    }
    else if (choice < 0.86)
    {
        colour = Drink(c, px, clock, seed, background, Neon(frac(seed * 5.7)));
    }
    else
    {
        float wave = sin((c.x * 2.6) + (sway * 1.2) + (1.5 * sin((c.y * 3.0) + (sway * 0.7))));
        colour = lerp(s.colour, s.trim, 0.5 + (0.5 * wave)) * 0.65;
    }
    return colour;
}

// ---------------------------------------------------------------------------------------------
// The adverts' products. `c` is the point against the product, -1 to 1 across, and `px` a
// screen pixel in those units.

// The distance to a box `half_` across and up round the origin, its corners rounded by `r`.
float RoundBox(float2 p, float2 half_, float r)
{
    float2 q = abs(p) - half_ + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// Two shapes joined smoothly over `k`.
float SmoothMin(float a, float b, float k)
{
    float h = saturate(0.5 + (0.5 * (b - a) / k));
    return lerp(b, a, h) - (k * h * (1.0 - h));
}

// The distance to the line from `a` to `b`.
float Segment(float2 p, float2 a, float2 b)
{
    float2 pa = p - a;
    float2 ba = b - a;
    return length(pa - (ba * saturate(dot(pa, ba) / dot(ba, ba))));
}

// A sparkle of light here and there round a product, each brightening and fading at its own
// pace with the clock.
float Sparkles(float2 c, float px, float clock, float density, uint salt)
{
    float2 cell = floor(c * density);
    float2 f = frac(c * density) - 0.5;
    float2 spot = (float2(Pick3(cell, 7.0, salt), Pick3(cell, 7.0, salt + 1u)) - 0.5) * 0.5;
    float pulse = 0.5 + (0.5 * cos((Ease(clock) * TAU * 2.0) + (Pick3(cell, 7.0, salt + 2u) * TAU)));
    float dot_ = length(f - spot) - 0.10;
    return Fill(dot_ / density, px) * step(0.6, Pick3(cell, 7.0, salt + 3u)) * pulse;
}

// Where a point `x` across the face of a cylinder `r` across lies round it, as an angle from
// the front, once the cylinder has turned by `turn`: -PI to PI.
float Around(float x, float r, float turn)
{
    float a = asin(clamp(x / r, -1.0, 1.0)) + turn;
    return atan2(sin(a), cos(a));
}

// The distance to a four-pointed sparkle `r` across.
float SparkleShape(float2 p, float r)
{
    return length(p) - (r * (0.22 + (0.78 * pow(abs(cos(atan2(p.y, p.x) * 2.0)), 6.0))));
}

// What an advert poster shows behind its lettering: the brand's colour, lighter toward the
// middle with rays behind the product, and its product in the middle.
//
// The product spins in as the clock swings up past this poster's own point in the swing (from
// `seed`), growing from nothing through two quick turns to a stop with a little overshoot and
// a burst of light, and spins out again as the clock comes back down; so where the clock turns
// round at zero it is not there, and the posters do not all spin at once. Settled, it turns
// slowly to and fro like a display stand, showing its label: the label and its marks move
// round the bottle or can while the light on it stays where it is.
float3 Advert(uint brand, float2 c, float px, float clock, float3 ground, float seed)
{
    float sway = Ease(clock) * TAU;
    float3 colour = ground * (0.72 + (0.40 * exp(-dot(c, c) * 0.6)));
    float rays = 0.5 + (0.5 * sin((atan2(c.y - 0.1, c.x) * 16.0) + (sway * 0.3)));
    colour *= 0.90 + (0.12 * rays);
    float grow = saturate((clock - (0.04 + (0.26 * seed))) / 0.14);
    float settle = grow * grow * (3.0 - (2.0 * grow));
    [branch]
    if (settle <= 0.0)
    {
        return colour;
    }
    float scale = max(settle + (0.12 * sin(settle * PI)), 0.02);
    float turn = ((1.0 - settle) * (1.0 - settle) * TAU * 2.0) + (0.8 * sin((sway * 0.8) + (seed * TAU)));
    float2 q = c / scale;
    float qx = px / scale;
    [branch]
    if (brand == 0)
    {
        // Kira Cola: a cold glass bottle with a gold label marked front and back with a white
        // sparkle (kira), beaded with condensation, and bubbles sparkling round it. Its own
        // look, so it is not taken for any real cola.
        float neck = RoundBox(q - float2(0.0, 0.42), float2(0.085, 0.25), 0.04);
        float body = RoundBox(q - float2(0.0, -0.32), float2(0.27, 0.55), 0.13);
        float bottle = SmoothMin(body, neck, 0.18);
        float cap = RoundBox(q - float2(0.0, 0.70), float2(0.10, 0.04), 0.015);
        float r = lerp(0.27, 0.085, smoothstep(-0.02, 0.30, q.y));
        float u = Around(q.x, r, turn);
        float facing = sqrt(saturate(1.0 - ((q.x / r) * (q.x / r))));
        float3 glass = lerp(float3(0.22, 0.07, 0.04), float3(0.50, 0.18, 0.08), saturate(0.5 + (q.x * 2.5)));
        glass += float3(0.9, 0.85, 0.8) * 0.75 * exp(-pow((q.x + 0.12) / 0.035, 2.0));
        glass += float3(0.9, 0.85, 0.8) * 0.25 * exp(-pow((q.x - 0.16) / 0.025, 2.0));
        float label = step(abs(q.y + 0.30), 0.16);
        glass = lerp(glass, lerp(float3(0.70, 0.48, 0.10), float3(1.0, 0.86, 0.45), facing * saturate(0.6 - q.x)), label);
        float sparkle = min(SparkleShape(float2(u * r, q.y + 0.30), 0.11), SparkleShape(float2(Around(q.x, r, turn + PI) * r, q.y + 0.30), 0.11));
        glass = lerp(glass, float3(1.0, 1.0, 0.98), Fill(sparkle * max(facing, 0.2), qx) * label);
        glass += 0.30 * Sparkles(float2(u * r, q.y), qx, 0.0, 14.0, 81u) * (1.0 - label) * facing;
        colour = lerp(colour, glass, Fill(bottle, qx));
        colour = lerp(colour, float3(0.75, 0.72, 0.70), Fill(cap, qx));
        colour += float3(1.0, 0.95, 0.9) * 0.6 * Sparkles(c * 0.9, px, clock, 5.0, 91u) * step(0.0, bottle);
    }
    else if (brand == 1)
    {
        // ZAPP: a slim black can with a green lightning bolt front and back, and green sparks
        // round it.
        float can = RoundBox(q - float2(0.0, -0.05), float2(0.20, 0.72), 0.06);
        float u = Around(q.x, 0.20, turn);
        float facing = sqrt(saturate(1.0 - ((q.x / 0.20) * (q.x / 0.20))));
        float3 metal = lerp(float3(0.04, 0.04, 0.05), float3(0.34, 0.36, 0.38), pow(saturate(1.0 - (abs(q.x + 0.07) / 0.20)), 3.0));
        float2 front = float2(u * 0.20, q.y);
        float2 back = float2(Around(q.x, 0.20, turn + PI) * 0.20, q.y);
        float bolt = 1.0;
        [unroll]
        for (int k = 0; k < 2; k++)
        {
            float2 m = (k == 0) ? front : back;
            bolt = min(bolt, min(min(Segment(m, float2(0.07, 0.42), float2(-0.08, 0.02)), Segment(m, float2(-0.08, 0.02), float2(0.07, 0.02))), Segment(m, float2(0.07, 0.02), float2(-0.07, -0.42))) - 0.045);
        }
        metal = lerp(metal, float3(0.55, 1.00, 0.15) * (0.6 + (0.4 * facing)), Fill(bolt * max(facing, 0.2), qx));
        metal = lerp(metal, float3(0.55, 0.57, 0.60), step(0.64, abs(q.y + 0.05)));
        colour = lerp(colour, metal, Fill(can, qx));
        colour += float3(0.55, 1.00, 0.15) * 0.8 * Sparkles(c, px, clock, 6.0, 101u) * step(0.0, can);
    }
    else if (brand == 2)
    {
        // HOSHI: a phone, flat, so turning it narrows it and spinning shows its back. On the
        // front its screen glows with a star and a sheen sweeping across; on the back a camera
        // and a small star.
        float face = cos(turn);
        float side = abs(face);
        float width = max(0.34 * side, 0.022);
        float phone = RoundBox(q - float2(0.0, -0.05), float2(width, 0.68), min(0.09, width));
        float2 f = float2(q.x / max(side, 0.065), q.y);
        float3 body = float3(0.03, 0.03, 0.04);
        [branch]
        if (face > 0.0)
        {
            float glass = RoundBox(f - float2(0.0, -0.05), float2(0.30, 0.63), 0.06);
            float3 screen = lerp(float3(0.30, 0.10, 0.62), float3(0.10, 0.72, 0.95), saturate(0.5 + (f.y * 0.8)));
            float2 st = f - float2(0.0, 0.02);
            float star = length(st) - (0.17 * (0.55 + (0.45 * pow(abs(cos(atan2(st.x, st.y) * 2.5)), 2.0))));
            screen = lerp(screen, float3(1.0, 0.97, 0.85), Fill(star * side, qx));
            screen += 0.25 * exp(-pow(((f.x + (f.y * 0.5)) - (0.8 * sin(sway * 0.8))) / 0.10, 2.0));
            screen *= 0.55 + (0.45 * side);
            body = lerp(body, screen, Fill(glass * side, qx));
            body = lerp(body, float3(0.02, 0.02, 0.03), Fill((length(f - float2(0.0, 0.53)) - 0.02) * side, qx));
        }
        else
        {
            body = float3(0.10, 0.11, 0.13) * (0.6 + (0.4 * side));
            body = lerp(body, float3(0.02, 0.02, 0.025), Fill((RoundBox(f - float2(0.17, 0.45), float2(0.09, 0.12), 0.05)) * side, qx));
            body = lerp(body, float3(0.75, 0.80, 0.90), Fill((length(f - float2(0.0, -0.05)) - (0.07 * (0.55 + (0.45 * pow(abs(cos(atan2(f.x, f.y + 0.05) * 2.5)), 2.0))))) * side, qx));
        }
        colour = lerp(colour, body, Fill(phone, qx));
    }
    else if (brand == 3)
    {
        // KURO Coffee: a short can of black coffee, a gold band round it with a coffee bean
        // printed front and back.
        float can = RoundBox(q - float2(0.0, -0.10), float2(0.26, 0.52), 0.05);
        float facing = sqrt(saturate(1.0 - ((q.x / 0.26) * (q.x / 0.26))));
        float3 metal = lerp(float3(0.10, 0.06, 0.04), float3(0.40, 0.25, 0.15), pow(saturate(1.0 - (abs(q.x + 0.08) / 0.26)), 2.0));
        float band = step(abs(q.y + 0.08), 0.18);
        metal = lerp(metal, float3(0.80, 0.60, 0.25) * (0.55 + (0.45 * facing)), band);
        float bean = 1.0;
        float seam = 1.0;
        [unroll]
        for (int k = 0; k < 2; k++)
        {
            float2 m = float2(Around(q.x, 0.26, turn + (k * PI)) * 0.26, q.y + 0.08);
            float shape = (length(m / float2(0.07, 0.10)) - 1.0) * 0.07;
            bean = min(bean, shape);
            seam = min(seam, max(abs(m.x - (0.02 * sin(m.y * 30.0))) - 0.007, shape));
        }
        metal = lerp(metal, float3(0.22, 0.11, 0.05), Fill(bean * max(facing, 0.2), qx) * band);
        metal = lerp(metal, float3(0.80, 0.60, 0.25), Fill(seam * max(facing, 0.2), qx) * band);
        metal = lerp(metal, float3(0.62, 0.60, 0.58), step(0.47, abs(q.y + 0.10)));
        colour = lerp(colour, metal, Fill(can, qx));
    }
    else if (brand == 4)
    {
        // Sora Beer: a tall glass of golden beer under a thick head of foam, bubbles rising in
        // it, a small star printed on the glass going round as it turns.
        float flare = lerp(0.20, 0.30, saturate((q.y + 0.75) / 1.30));
        float glass = max(abs(q.x) - flare, max(q.y - 0.55, -0.75 - q.y));
        float facing = sqrt(saturate(1.0 - ((q.x / flare) * (q.x / flare))));
        float3 beer = lerp(float3(0.80, 0.42, 0.04), float3(1.00, 0.76, 0.20), saturate(0.5 + (q.y * 0.5))) * (0.70 + (0.30 * facing));
        beer += float3(1.0, 0.95, 0.80) * 0.5 * Sparkles(float2(Around(q.x, flare, turn) * flare, q.y), qx, clock, 9.0, 141u);
        beer += float3(1.0, 1.0, 0.95) * 0.45 * exp(-pow((q.x + 0.10) / 0.03, 2.0));
        float star = min(SparkleShape(float2(Around(q.x, flare, turn) * flare, q.y + 0.05), 0.09), SparkleShape(float2(Around(q.x, flare, turn + PI) * flare, q.y + 0.05), 0.09));
        beer = lerp(beer, float3(1.0, 1.0, 1.0), Fill(star * max(facing, 0.2), qx));
        colour = lerp(colour, beer, Fill(glass, qx));
        float foam = max(abs(q.x) - (flare + 0.02), max(q.y - (0.66 + (0.035 * sin(q.x * 26.0))), 0.42 - q.y));
        colour = lerp(colour, float3(0.98, 0.96, 0.90) * (0.80 + (0.20 * facing)), Fill(foam, qx));
    }
    else if (brand == 5)
    {
        // BIG BUN: a burger stacked high, the sesame seeds on its bun going round as it turns.
        float bottom = RoundBox(q - float2(0.0, -0.56), float2(0.48, 0.10), 0.08);
        float patty = RoundBox(q - float2(0.0, -0.37), float2(0.51, 0.08), 0.07);
        float cheese = min(RoundBox(q - float2(0.0, -0.27), float2(0.53, 0.025), 0.01), max(abs(q.y + 0.31) - 0.05, abs(frac((q.x * 3.0) + 0.5) - 0.5) - 0.08) );
        cheese = max(cheese, abs(q.x) - 0.53);
        float lettuce = max(abs(q.y + 0.20 + (0.025 * sin(q.x * 24.0))) - 0.035, abs(q.x) - 0.55);
        float tomato = RoundBox(q - float2(0.0, -0.12), float2(0.46, 0.035), 0.03);
        float dome = max((length((q - float2(0.0, -0.08)) / float2(0.52, 0.48)) - 1.0) * 0.48, -(q.y + 0.08));
        colour = lerp(colour, float3(0.82, 0.50, 0.20), Fill(bottom, qx));
        colour = lerp(colour, float3(0.30, 0.14, 0.07), Fill(patty, qx));
        colour = lerp(colour, float3(1.00, 0.78, 0.14), Fill(cheese, qx));
        colour = lerp(colour, float3(0.36, 0.74, 0.20), Fill(lettuce, qx));
        colour = lerp(colour, float3(0.86, 0.16, 0.10), Fill(tomato, qx));
        float r = 0.52 * sqrt(saturate(1.0 - pow((q.y + 0.08) / 0.48, 2.0)));
        float3 bun = lerp(float3(0.78, 0.45, 0.16), float3(0.98, 0.70, 0.35), saturate(0.4 + (q.y * 1.2) - (q.x * 0.6)));
        float2 seat = float2(Around(q.x, max(r, 0.01), turn) * 0.5, q.y) * 12.0;
        float2 cell = floor(seat);
        float seed = (length((frac(seat) - 0.5 - ((float2(Pick3(cell, 5.0, 151u), Pick3(cell, 5.0, 152u)) - 0.5) * 0.4)) / float2(0.14, 0.22)) - 1.0) * 0.14 / 12.0;
        bun = lerp(bun, float3(1.0, 0.95, 0.82), Fill(seed, qx) * step(Pick3(cell, 5.0, 153u), 0.45) * step(0.0, q.y));
        colour = lerp(colour, bun, Fill(dome, qx));
    }
    else if (brand == 6)
    {
        // ONPU: a pair of headphones turning on their band, with notes floating round them.
        float side = cos(turn);
        float squash = max(abs(side), 0.15);
        float2 h = float2(q.x / squash, q.y);
        float band = max(abs(length(h - float2(0.0, -0.05)) - 0.44) - 0.045, -(h.y + 0.05));
        float cup = RoundBox(float2(abs(h.x), h.y) - float2(0.44, -0.26), float2(0.11, 0.19), 0.09);
        float pad = RoundBox(float2(abs(h.x), h.y) - float2(0.40, -0.26), float2(0.05, 0.15), 0.05);
        colour = lerp(colour, float3(0.10, 0.10, 0.12), Fill(band * squash, qx));
        colour = lerp(colour, lerp(float3(0.95, 0.40, 0.72), float3(1.0, 0.75, 0.90), saturate(0.5 - (q.x * 2.0))), Fill(cup * squash, qx));
        colour = lerp(colour, float3(0.12, 0.10, 0.14), Fill(pad * squash, qx) * step(0.0, side * h.x));
        float2 cell = floor(c * 3.0);
        float2 f = frac(c * 3.0) - 0.5;
        f.y -= 0.08 * sin((sway * 1.5) + (Pick3(cell, 9.0, 132u) * TAU));
        float note = min((length((f - float2(-0.06, -0.12)) / float2(0.10, 0.075)) - 1.0) * 0.075, RoundBox(f - float2(0.03, 0.04), float2(0.012, 0.16), 0.005));
        colour = lerp(colour, float3(1.0, 0.85, 0.95), Fill(note / 3.0, px) * step(0.55, Pick3(cell, 9.0, 131u)) * step(0.0, min(band, cup)));
    }
    else
    {
        // A cup of ramen, steaming, its lid peeled back, a round emblem going round on its band.
        float flare = lerp(0.30, 0.42, saturate((q.y + 0.70) / 0.95));
        float cup = max(abs(q.x) - flare, max(q.y - 0.25, -0.70 - q.y));
        float u = Around(q.x, flare, turn);
        float facing = sqrt(saturate(1.0 - ((q.x / flare) * (q.x / flare))));
        float3 paper = float3(0.97, 0.96, 0.93);
        float band = step(abs(q.y + 0.20), 0.15);
        paper = lerp(paper, float3(0.85, 0.08, 0.06), band);
        paper = lerp(paper, float3(1.00, 0.80, 0.10), step(abs(q.y + 0.20), 0.03) * band);
        float emblem = min(length(float2(u * flare, q.y + 0.20)), length(float2(Around(q.x, flare, turn + PI) * flare, q.y + 0.20))) - 0.10;
        paper = lerp(paper, float3(1.00, 0.80, 0.10), Fill(emblem * max(facing, 0.2), qx));
        paper = lerp(paper, float3(0.85, 0.08, 0.06), Fill((abs(emblem + 0.04) - 0.012) * max(facing, 0.2), qx));
        paper *= 0.75 + (0.25 * facing);
        colour = lerp(colour, paper, Fill(cup, qx));
        float lid = (length((q - float2(0.10, 0.36)) / float2(0.40, 0.10)) - 1.0) * 0.10;
        colour = lerp(colour, float3(0.92, 0.88, 0.80), Fill(lid, qx));
        float steam = 1.0;
        [unroll]
        for (int k = -1; k <= 1; k++)
        {
            float x = (k * 0.16) + (0.05 * sin((q.y * 8.0) + (sway * 1.5) + k));
            steam = min(steam, abs(q.x - x) - 0.022);
        }
        colour = lerp(colour, float3(1.0, 1.0, 1.0), Fill(steam, qx) * 0.55 * saturate((q.y - 0.42) / 0.1) * saturate((0.95 - q.y) / 0.3));
    }
    // The burst of light as it lands.
    float flash = pow(sin(PI * saturate((grow - 0.4) / 0.6)), 2.0);
    colour += float3(1.0, 0.95, 0.85) * 0.35 * flash * exp(-dot(c, c) * 1.2);
    return colour;
}

// =============================================================================================
// FOOD PART 2: just before SignFace().

// The share of the word signs drawn as a restaurant's board.
static const float FOOD_SHARE = 0.34;

// Whether word sign `s` is drawn as a restaurant's board: about one in three of the neon and
// dotted word signs (looks 0, 1 and 3; a lit box's pale colours do not make a neon board), but
// not one whose box is near square, which leaves no room beside or under the pictogram for the
// word, nor a big squat upright one, which would make a lantern several floors tall, nor the
// little signs over the shops, whose words would be too small beside a pictogram. Decided where
// the sign is drawn, so the rings' loop, where the signs are laid out, is left as it is.
bool FOOD_IsBoard(Sign s)
{
    float2 size = s.box.yw - s.box.xz;
    float aspect = size.x / max(size.y, 0.0001);
    bool shaped = (aspect < 0.45) || ((aspect < 0.8) && (size.y < 0.12)) || (aspect > 1.25);
    return (s.look <= 3) && (s.look != 2) && (Pick(s.id, 950u) < FOOD_SHARE) && (min(size.x, size.y) > 0.03) && shaped && (s.vertical < 1.5);
}

// ---------------------------------------------------------------------------------------------
// Drawing tubes.

// The light of a neon tube whose centre line is `d` away, `r` its radius and `px` a screen pixel,
// all in the same units: a pale core, the coloured glass round it and a faint halo hugging it,
// no channel past about 0.85. With `on` at 0 only the dark glass of an unlit tube shows. A tube
// thinner than a pixel is drawn a pixel wide and as much dimmer, so a far sign fades to its
// average light rather than breaking up.
float3 FOOD_Tube(float d, float r, float px, float3 colour, float on)
{
    float w = max(r, 0.6 * px);
    float thin = r / w;
    float glass = Fill(d - w, px) * thin;
    float core = Fill(d - (0.35 * w), px) * thin;
    float halo = 0.14 * exp(-max(d - w, 0.0) / ((1.6 * w) + px));
    float3 lit = (colour * ((0.55 * glass) + halo + (0.18 * core))) + ((1.0 - colour) * 0.28 * core);
    return lerp(colour * 0.06 * glass, lit, on);
}

// The distance to an arc of a circle `r` round the origin, `spread` radians either side of
// straight up (up to PI, a whole circle).
float FOOD_Arc(float2 p, float r, float spread)
{
    float2 sc = float2(sin(spread), cos(spread));
    p.x = abs(p.x);
    return ((sc.y * p.x) > (sc.x * p.y)) ? length(p - (sc * r)) : abs(length(p) - r);
}

// The distance to a wavy upright line, x = x0 + a sin(f y + phase), from y0 up to y1: steam,
// or a hanging noodle.
float FOOD_Wave(float2 c, float x0, float y0, float y1, float a, float f, float phase)
{
    float y = clamp(c.y, y0, y1);
    float s = (f * y) + phase;
    float slope = a * f * cos(s);
    float dx = (c.x - x0 - (a * sin(s))) / sqrt(1.0 + (slope * slope));
    return length(float2(dx, c.y - y));
}

// Which of a sign's four groups of tubes is failing just now, or -1. Most of the time none is;
// now and then, for a beat, one of them stutters, dropping out for a moment at a time as a
// failing neon tube does.
float FOOD_Faulty(float seed, float clock)
{
    float id = floor(seed * 65536.0);
    float beat = (Ease(clock) * 5.0) + seed;
    float here = floor(beat);
    float buzzing = step(Pick(id + (here * 977.0), 901u), 0.22);
    float stutter = step(Pick(id + (floor(beat * 6.0) * 131.0), 902u), 0.5);
    return ((buzzing * stutter) > 0.5) ? floor(Pick(id + (here * 977.0), 903u) * 4.0) : -1.0;
}

// How far through its animation a sign is, 0 to 1, round and round twice for a full swing of
// the clock, each sign at its own point.
float FOOD_Cycle(float seed, float clock)
{
    return frac((Ease(clock) * 2.0) + seed);
}

// Whether step `k` of a run of tubes is lit at point `f` of the cycle: the run lights one tube
// after another, holds, then goes out together and starts again.
float FOOD_Run(float k, float f)
{
    return step(0.13 * (k + 1.0), f);
}

// ---------------------------------------------------------------------------------------------
// The pictograms. `c` is the point, -1 to 1 across and up the pictogram's square, `px` a screen
// pixel in those units, `seed` 0 to 1 for this sign, so neighbours do not move together.

// The light of pictogram `icon` at `c`, to add over a dark panel.
//
// A pictogram is up to three groups of tubes, each in one colour and thickness, and a run: tubes
// that light one after another, the dark ones showing their unlit glass. Each pictogram only
// works out how far the point is from each group; the tubes are drawn once, after, so the shader
// holds four copies of the tube's drawing rather than one for every stroke (each copy is costly
// to build into the shader).
float3 FOOD_Icon(uint icon, float2 c, float px, float clock, float seed)
{
    float sway = (Ease(clock) * TAU) + (seed * TAU);
    float f = FOOD_Cycle(seed, clock);
    // The groups: how far the point is from each, their colours, their thickness as a share of
    // FOOD_TUBE, and how brightly each burns (a twinkle dims some).
    float3 d = float3(FOOD_NONE, FOOD_NONE, FOOD_NONE);
    float3 c0 = FOOD_WHITE;
    float3 c1 = FOOD_WHITE;
    float3 c2 = FOOD_WHITE;
    float3 thick = float3(1.0, 1.0, 1.0);
    float3 level = float3(1.0, 1.0, 1.0);
    // The run: how far the point is from its lit tubes and from those still dark, its colour and
    // thickness.
    float lit = FOOD_NONE;
    float dark = FOOD_NONE;
    float3 cr = FOOD_WHITE;
    float tr = 0.8;
    [branch]
    if (icon == FOOD_RAMEN)
    {
        // A bowl on its foot; chopsticks lift two noodles out of it, rising and dipping, the
        // noodles stretching under them; three wisps of steam sway beside them and light one
        // after another.
        float lift = 0.12 * (0.5 + (0.5 * sin(sway * 1.5)));
        float2 b = c - float2(0.0, -0.15);
        d.x = min(FOOD_Arc(float2(b.x, -b.y), 0.62, 0.5 * PI), Segment(b, float2(-0.74, 0.0), float2(0.74, 0.0)));
        d.x = min(d.x, Segment(b, float2(-0.22, -0.74), float2(0.22, -0.74)));
        float2 s = c - float2(0.0, lift);
        d.y = min(Segment(s, float2(-0.04, 0.36), float2(0.70, 0.92)), Segment(s, float2(0.12, 0.30), float2(0.86, 0.80)));
        d.z = min(FOOD_Wave(c, -0.02, -0.08, 0.34 + lift, 0.035, 24.0, sway * 2.0), FOOD_Wave(c, 0.12, -0.08, 0.28 + lift, 0.035, 24.0, (sway * 2.0) + 2.5));
        c0 = FOOD_PINK;
        c1 = FOOD_AMBER;
        c2 = FOOD_YELLOW;
        thick.yz = float2(0.8, 0.7);
        [loop]
        for (int k = 0; k < 3; k++)
        {
            float steam = FOOD_Wave(c, -0.68 + (0.22 * k), 0.0, 0.84 - (0.10 * k), 0.045, 9.0, (sway * 1.5) + (k * 2.1));
            bool now = FOOD_Run(k, f) > 0.5;
            lit = now ? min(lit, steam) : lit;
            dark = now ? dark : min(dark, steam);
        }
    }
    else if (icon == FOOD_SUSHI)
    {
        // Nigiri from the side: a slice of fish draped over a block of rice, its ends hanging
        // down, the stripes of fat across it lighting one after another, and a glint twinkling
        // over it.
        d.x = abs(RoundBox(c - float2(0.0, -0.42), float2(0.60, 0.20), 0.20));
        float bend = 0.32 * c.x * c.x;
        float thick_ = (0.15 * sqrt(saturate(1.0 - ((c.x / 0.88) * (c.x / 0.88))))) + 0.01;
        d.y = abs(max((abs(c.y - (0.02 - bend)) - thick_) / sqrt(1.0 + (0.41 * c.x * c.x)), abs(c.x) - 0.88));
        d.z = max(SparkleShape(c - float2(0.60, 0.56), 0.20), 0.0);
        c1 = FOOD_SALMON;
        thick.z = 0.5;
        level.z = 0.5 + (0.5 * cos(sway * 3.0));
        [loop]
        for (int k = 0; k < 3; k++)
        {
            float x0 = -0.50 + (0.36 * k);
            float x1 = x0 + 0.12;
            float stripe = Segment(c, float2(x0, -0.06 - (0.32 * x0 * x0)), float2(x1, 0.10 - (0.32 * x1 * x1)));
            bool now = FOOD_Run(k, f) > 0.5;
            lit = now ? min(lit, stripe) : lit;
            dark = now ? dark : min(dark, stripe);
        }
        cr = float3(0.85, 0.74, 0.70);
        tr = 0.7;
    }
    else if (icon == FOOD_YAKITORI)
    {
        // A skewer of chicken and leek on the slant, a fold down each piece, and two wisps of
        // smoke rising off it, lighting in turn.
        float2 a = float2(c.x + c.y, c.y - c.x) * 0.70710678;
        float pieces = FOOD_NONE;
        [loop]
        for (int k = 0; k < 4; k++)
        {
            float2 m = a - float2(-0.66 + (0.42 * k), 0.0);
            float box = RoundBox(m, float2(0.17, 0.27), 0.08);
            float piece = min(abs(box), Segment(m, float2(0.0, -0.12), float2(0.0, 0.12)));
            pieces = min(pieces, box);
            d.y = ((k & 1) == 0) ? min(d.y, piece) : d.y;
            d.z = ((k & 1) == 1) ? min(d.z, piece) : d.z;
        }
        // The stick shows between the pieces and out of both ends.
        d.x = max(Segment(a, float2(-1.18, 0.0), float2(1.10, 0.0)), -pieces);
        c0 = FOOD_YELLOW;
        c1 = FOOD_AMBER;
        c2 = FOOD_GREEN;
        thick.x = 0.7;
        [loop]
        for (int j = 0; j < 2; j++)
        {
            float smoke = FOOD_Wave(c, -0.38 + (0.32 * j), 0.06 + (0.28 * j), 0.62 + (0.24 * j), 0.05, 10.0, (sway * 1.5) + (j * 2.4));
            bool now = FOOD_Run(j * 1.5, f) > 0.5;
            lit = now ? min(lit, smoke) : lit;
            dark = now ? dark : min(dark, smoke);
        }
        tr = 0.7;
    }
    else if (icon == FOOD_BEER)
    {
        // A mug of beer under a head of foam, bubbles lighting one above another so they seem to
        // rise.
        d.x = min(abs(RoundBox(c - float2(-0.14, -0.22), float2(0.40, 0.52), 0.08)), FOOD_Arc((c - float2(0.26, -0.20)).yx, 0.28, 0.5 * PI));
        d.y = min(FOOD_Arc(c - float2(-0.40, 0.30), 0.17, 0.56 * PI), FOOD_Arc(c - float2(-0.14, 0.38), 0.18, 0.56 * PI));
        d.y = min(d.y, FOOD_Arc(c - float2(0.12, 0.30), 0.17, 0.56 * PI));
        c0 = FOOD_AMBER;
        [loop]
        for (int k = 0; k < 3; k++)
        {
            float2 at = float2(((k & 1) == 0) ? -0.34 : -0.04, -0.54 + (0.24 * k));
            float bubble = abs(length(c - at) - (0.05 + (0.01 * k)));
            bool now = FOOD_Run(k, f) > 0.5;
            lit = now ? min(lit, bubble) : lit;
            dark = now ? dark : min(dark, bubble);
        }
        cr = FOOD_YELLOW;
        tr = 0.6;
    }
    else
    {
        // A cup of coffee on its saucer, the coffee's surface in amber, three wisps of steam
        // over it lighting in turn.
        d.x = min(abs(RoundBox(c - float2(-0.10, -0.26), float2(0.42, 0.34), 0.20)), FOOD_Arc((c - float2(0.32, -0.22)).yx, 0.16, 0.5 * PI));
        d.y = Segment(c, float2(-0.76, -0.74), float2(0.56, -0.74));
        d.z = Segment(c, float2(-0.38, -0.02), float2(0.18, -0.02));
        c0 = FOOD_CYAN;
        c1 = FOOD_VIOLET;
        c2 = FOOD_AMBER;
        thick.z = 0.7;
        [loop]
        for (int k = 0; k < 3; k++)
        {
            float steam = FOOD_Wave(c, -0.36 + (0.26 * k), 0.22, 0.86 - (0.08 * abs(k - 1)), 0.05, 9.0, (sway * 1.5) + (k * 2.0));
            bool now = FOOD_Run(k, f) > 0.5;
            lit = now ? min(lit, steam) : lit;
            dark = now ? dark : min(dark, steam);
        }
    }
    // Each group burns steadily but the one that is failing (the three groups, or the run).
    float4 on = (1.0 - (0.85 * step(abs(FOOD_Faulty(seed, clock) - float4(0.0, 1.0, 2.0, 3.0)), 0.5))) * float4(level, 1.0);
    float r = FOOD_TUBE;
    float3 light = FOOD_Tube(d.x, r * thick.x, px, c0, on.x);
    light = max(light, FOOD_Tube(d.y, r * thick.y, px, c1, on.y));
    light = max(light, FOOD_Tube(d.z, r * thick.z, px, c2, on.z));
    // The run's nearest tube, lit or dark.
    return max(light, FOOD_Tube(min(lit, dark), r * tr, px, cr, (lit <= dark) ? on.w : 0.0));
}

// ---------------------------------------------------------------------------------------------
// The boards. Here `q` is the point on the board from its bottom-left corner and `s` the board's
// size, both in units of its shorter side; `px` is a screen pixel in those units.

// The border of a rectangular board, in one of two styles: 0 a neon tube with a thin second tube
// inside it, 1 a row of bulbs chasing round. `colour` and `second` are its two colours.
float3 FOOD_Frame(float2 q, float2 s, float px, float clock, float seed, uint style, float3 colour, float3 second)
{
    float chase = floor((Ease(clock) * 6.0) + (seed * 3.0));
    // The bulbs sit evenly along each side, a bulb in each corner, every third one bright and the
    // bright ones stepping round.
    float2 lo = float2(0.06, 0.06);
    float2 hi = s - 0.06;
    float2 k = clamp(q, lo, hi);
    float2 span = hi - lo;
    float2 gap = span / max(round(span / 0.085), 1.0);
    float2 snap = lo + (round((k - lo) / gap) * gap);
    float4 sides = float4(k.y - lo.y, hi.x - k.x, hi.y - k.y, k.x - lo.x);
    float least = min(min(sides.x, sides.y), min(sides.z, sides.w));
    float2 bulb = float2(lo.x, snap.y);
    float along = (2.0 * span.x / gap.x) + (span.y / gap.y) + ((hi.y - snap.y) / gap.y);
    if (least == sides.x)
    {
        bulb = float2(snap.x, lo.y);
        along = (snap.x - lo.x) / gap.x;
    }
    else if (least == sides.y)
    {
        bulb = float2(hi.x, snap.y);
        along = (span.x / gap.x) + ((snap.y - lo.y) / gap.y);
    }
    else if (least == sides.z)
    {
        bulb = float2(snap.x, hi.y);
        along = (span.x / gap.x) + (span.y / gap.y) + ((hi.x - snap.x) / gap.x);
    }
    // The tube or the bulbs, drawn once. (Blended by sums rather than chosen, which the compiler
    // cannot build here.)
    float bulbs = (style == 1) ? 1.0 : 0.0;
    float d = lerp(abs(RoundBox(q - (s * 0.5), (s * 0.5) - 0.06, 0.07)), length(q - bulb), bulbs);
    float inner = abs(RoundBox(q - (s * 0.5), (s * 0.5) - 0.115, 0.04)) + (bulbs * FOOD_NONE);
    float3 tint = lerp(colour, lerp(colour, float3(0.85, 0.80, 0.62), 0.45), bulbs);
    float on = lerp(1.0, lerp(0.30, 1.0, step(frac((round(along) + chase) / 3.0), 0.2)), bulbs);
    return max(FOOD_Tube(d, lerp(0.020, 0.022, bulbs), px, tint, on), FOOD_Tube(inner, 0.009, px, second, 1.0));
}

// How far a lantern has swung from hanging straight, as a slope: a gentle swing to and fro.
float FOOD_Swing(float clock, float seed)
{
    return 0.05 * sin((((Ease(clock) * TAU) + (seed * TAU)) * 1.3) + 1.0);
}

// A paper lantern on a board `s` across and up (narrower than tall), hung from the middle of the
// board's top and swung by `swing`: how much of it covers `q` (in .x, its paper and black caps
// together) and how much of that is paper (.y).
float2 FOOD_LanternShape(float2 q, float2 s, float px, float swing)
{
    q.x -= swing * (s.y - q.y);
    float cy = s.y * 0.5;
    float ry = cy - 0.10;
    float y = (q.y - cy) / ry;
    float wide = 0.47 * sqrt(saturate(1.0 - (0.62 * y * y)));
    float paper = Fill(abs(q.x - 0.5) - wide, px) * Fill(abs(q.y - cy) - ry, px);
    float caps = Fill(RoundBox(float2(q.x - 0.5, abs(q.y - cy) - ry - 0.03), float2(0.30, 0.055), 0.02), px);
    float cord = Fill(abs(q.x - 0.5) - 0.012, px) * step(cy + ry, q.y);
    return float2(max(max(paper, caps), cord), paper * (1.0 - caps));
}

// How much of a sign board covers point `p`: all of its box, but for a lantern only the lantern.
// Cheap, for the city's rings to tell what the board hides behind it.
float FOOD_SignCover(float2 p, float4 box, float px, float clock, float seed)
{
    float2 size = float2(box.y - box.x, box.w - box.z);
    float unit = min(size.x, size.y);
    float inside = BoxCover(p, box, float2(px, px));
    return (FOOD_LayoutFor(size) == FOOD_LANTERN) ? (inside * FOOD_LanternShape((p - box.xz) / unit, size / unit, px / unit, FOOD_Swing(clock, seed)).x) : inside;
}

// A restaurant's sign board: pictogram `icon` on board `layout`, with the box for its words.
//   p, box          the point and the board (left, right, bottom, top), in the same units
//   px              a screen pixel in those units
//   seed            0 to 1 for this sign: its frame, where it is in its animations
//   colour, second  the word sign's two neon colours, for the frame (so it matches the light
//                   the sign throws)
// Returns the board's colour in .rgb and how much of the point it covers in .a (all of the box,
// but for a lantern only the lantern). The words go over it, in `area` (left, right, bottom, top,
// in the units of `p`). `word.x` says which words: 0 the food's name, 1 the short line under it
// on a long board (open now). `word.y` is 1 where the word runs down.
float4 FOOD_Sign(uint layout, uint icon, float2 p, float4 box, float px, float clock, float seed, float3 colour, float3 second, out float4 area, out float2 word)
{
    float2 size = float2(box.y - box.x, box.w - box.z);
    float unit = min(size.x, size.y);
    float2 q = (p - box.xz) / unit;
    float2 s = size / unit;
    float qx = px / unit;
    colour *= 0.85;
    second *= 0.85;
    uint style = (Pick(floor(seed * 1048576.0), 912u) < 0.5) ? 0u : 1u;
    float3 face = float3(0.020, 0.016, 0.028) + (colour * 0.035);
    float cover = BoxCover(q, float4(0.0, s.x, 0.0, s.y), float2(qx, qx));
    area = NO_BOX;
    word = float2(0.0, 0.0);
    // Where the pictogram goes: its middle and half its size.
    float2 middle = float2(0.5, 0.5);
    float half_ = 0.38;
    float3 tubes = float3(0.0, 0.0, 0.0);
    [branch]
    if (layout == FOOD_UPRIGHT)
    {
        // The pictogram in the square at the top, a tube under it, the word running down below.
        middle = float2(0.5, s.y - 0.5);
        area = float4(0.18, 0.82, 0.16, s.y - 1.06);
        word = float2(0.0, 1.0);
        tubes = FOOD_Tube(Segment(q, float2(0.20, s.y - 0.97), float2(0.80, s.y - 0.97)), 0.012, qx, second, 1.0);
    }
    else if (layout == FOOD_WIDE)
    {
        // The pictogram in the square at the left, a tube beside it, and the word beside that.
        // A big board (tall enough for the line to be read from the farther rings too) has the
        // word across the top and a short line under it on a darker strip.
        tubes = FOOD_Tube(Segment(q, float2(0.97, 0.16), float2(0.97, 0.84)), 0.012, qx, second, 1.0);
        float two = step(0.05, unit);
        bool lower = (two > 0.5) && (q.y < 0.38);
        area = lower ? float4(1.08, s.x - 0.12, 0.13, 0.35) : float4(1.08, s.x - 0.12, lerp(0.16, 0.40, two), lerp(0.84, 0.86, two));
        word = float2(lower ? 1.0 : 0.0, 0.0);
        face *= lerp(1.0, 0.55, BoxCover(q, float4(1.04, s.x - 0.08, 0.11, 0.37), float2(qx, qx)) * two);
    }
    else
    {
        // A red paper lantern swinging gently from its cord: a barrel of paper on bamboo ribs,
        // lit from inside, brightest in the middle, with black caps top and bottom. The word
        // runs down its middle and the pictogram is printed small under it, in ink.
        float swing = FOOD_Swing(clock, seed);
        float2 shape = FOOD_LanternShape(q, s, qx, swing);
        cover *= shape.x;
        float2 l = float2(q.x - (swing * (s.y - q.y)), q.y);
        float cy = s.y * 0.5;
        float ry = cy - 0.10;
        float y = (l.y - cy) / ry;
        float across = saturate(abs(l.x - 0.5) / ((0.47 * sqrt(saturate(1.0 - (0.62 * y * y)))) + 0.001));
        float glow = (0.40 + (0.22 * exp(-y * y * 2.0))) * (1.0 - (0.55 * across * across));
        glow *= 0.94 + (0.06 * sin((((Ease(clock) * TAU) + (seed * TAU)) * 3.0) + y));
        float rib = abs(frac(((l.y - cy) + (0.03 * across * across)) / 0.075) - 0.5) * 0.075;
        float ribs = lerp(0.85, 1.0 - (0.30 * Fill(rib - 0.006, qx)), saturate(((0.075 / qx) - 3.0) / 3.0));
        float rim = step(abs(abs(l.y - cy) - ry - 0.03), 0.012);
        face = lerp(float3(0.035, 0.028, 0.030) + (float3(0.30, 0.20, 0.08) * rim), float3(0.85, 0.16, 0.08) * glow * ribs, shape.y / max(shape.x, 0.001));
        float lean = swing * (s.y - cy);
        middle = float2(0.5 + (swing * (s.y - (cy - (0.62 * ry)))), cy - (0.62 * ry));
        half_ = 0.15;
        area = float4(0.30 + lean, 0.70 + lean, cy - (0.40 * ry), cy + (0.82 * ry));
        word = float2(0.0, 1.0);
    }
    // The pictogram, worked out once whatever the board.
    float2 c = (q - middle) / half_;
    float3 light = float3(0.0, 0.0, 0.0);
    [branch]
    if (max(abs(c.x), abs(c.y)) < 1.2)
    {
        light = FOOD_Icon(icon, c, qx / half_, clock, seed);
    }
    if (layout == FOOD_LANTERN)
    {
        // Printed in ink on the paper.
        face = lerp(face, float3(0.04, 0.01, 0.01), saturate(dot(light, float3(1.0, 1.0, 1.0)) * 1.2) * 0.85);
    }
    else
    {
        face += light + tubes + FOOD_Frame(q, s, qx, clock, seed, style, colour, second);
    }
    area = (area.z < area.w) ? (box.xxzz + (area * unit)) : NO_BOX;
    return float4(face, cover);
}

// How tall a character can be for a word of `n` characters in word box `area` (running down if
// `vertical` is 1) with a margin of `pad` characters round it: as large as the box allows across
// and along.
float FOOD_WordSize(float4 area, float vertical, float n, float pad)
{
    float across = (vertical > 0.5) ? (area.y - area.x) : (area.w - area.z);
    float along = (vertical > 0.5) ? (area.w - area.z) : (area.y - area.x);
    return min(across / (1.0 + (2.0 * pad)), along / (n + (2.0 * pad)));
}

// The colour a sign's words are lit in: on the neon boards a pale tint of the board's second
// colour; on the lantern black ink.
float3 FOOD_Ink(uint layout, float3 second)
{
    return (layout == FOOD_LANTERN) ? float3(0.03, 0.01, 0.01) : lerp(second * 0.85, float3(0.85, 0.85, 0.85), 0.35);
}

// ---------------------------------------------------------------------------------------------
// The ramen shop's name board.

// Menya Yugemaru's name board, low on the face of its building, with the giant bowl of ramen
// sitting on it (the bowl and the mascot over it are the fifth hologram): the name across a warm
// white plate lit from inside, in a red tube frame, the shop's crest at its left in red tube (a ring with
// three wisps of steam in it, "the steam-round", as on the bowl and the mascot's headband), and
// bulbs chasing along its top and bottom. Best about four times as wide as it is tall.
//   p, box, px, clock, seed   as for FOOD_Sign
// Returns the board's colour; the words go in `area`, `word.x` 0 for the shop's name across the
// plate (Yugemaru, in kana), 1 for the small word running down at its right (Menya, noodle
// shop), `word.y` 1 where the word runs down. The words are dark red ink on the lit plate.
float3 FOOD_Ramen(float2 p, float4 box, float px, float clock, float seed, out float4 area, out float2 word)
{
    float width = box.y - box.x;
    float2 q = (p - box.xz) / width;
    float h = (box.w - box.z) / width;
    float qx = px / width;
    float3 face = float3(0.022, 0.016, 0.030);
    float plate = RoundBox(q - float2(0.5, h * 0.5), float2(0.47, (h * 0.5) - 0.06), 0.025);
    float3 lit = float3(0.54, 0.49, 0.40) * (0.82 + (0.18 * exp(-((q.x - 0.5) * (q.x - 0.5)) / 0.12)));
    face = lerp(face, lit, Fill(plate, qx));
    face += FOOD_Tube(abs(plate - 0.014), 0.008, qx, FOOD_RED, 1.0);
    float2 c = q - float2(0.105, h * 0.5);
    float ring = abs(length(c) - 0.058);
    float wx = c.x - (round(c.x / 0.028) * 0.028);
    float wisp = abs(wx - (0.006 * sin(c.y * 80.0))) + step(0.042, abs(c.x)) + max(abs(c.y) - 0.032, 0.0);
    face += FOOD_Tube(min(ring, wisp), 0.0065, qx, FOOD_RED, 1.0);
    float k = round((q.x - 0.03) / 0.04);
    float2 bulb = float2(0.03 + (k * 0.04), (q.y > (h * 0.5)) ? (h - 0.020) : 0.020);
    float bright = step(frac((k + floor((Ease(clock) * 8.0) + (seed * 4.0))) / 4.0), 0.4);
    face += FOOD_Tube(length(q - bulb), 0.009, qx, float3(0.85, 0.70, 0.36), lerp(0.30, 1.0, bright)) * step(-0.5, k) * step(k, 23.5);
    // The words: the name across the plate, "Menya" running down at its right end.
    bool right = q.x > 0.80;
    area = right ? float4(0.815, 0.925, 0.075, h - 0.075) : float4(0.19, 0.79, 0.075, h - 0.075);
    word = float2(right ? 1.0 : 0.0, right ? 1.0 : 0.0);
    area = box.xxzz + (area * width);
    return face;
}

// ---------------------------------------------------------------------------------------------
// The high score board: an arcade machine's high score screen hung on the face of a billboard
// tower, with HIGH SCORE across the top in chunky gold pixel letters and one entry under it,
// PIRXCY and 9999, in dots of light. Its letters are a 5 by 7 pixel font of its own, not the
// glyph table, so it adds no table reads. The gold shines as a gleam sweeps across it and back,
// a wave of light runs along the name and the score pulses gently, all on the eased clock.

// Letter g of the board's font (H I G S C O R E P X Y 9), as 7 rows of 5 pixels: rows 0-3 in
// .x and 4-6 in .y, 5 bits a row, the leftmost pixel the highest bit.
uint2 SCORE_Glyph(uint g)
{
    return (g == 0u) ? uint2(575039u, 17969u)
        : (g == 1u) ? uint2(462980u, 4238u)
        : (g == 2u) ? uint2(476695u, 17967u)
        : (g == 3u) ? uint2(508430u, 1086u)
        : (g == 4u) ? uint2(476688u, 16942u)
        : (g == 5u) ? uint2(476721u, 17966u)
        : (g == 6u) ? uint2(1001022u, 21073u)
        : (g == 7u) ? uint2(1032734u, 16927u)
        : (g == 8u) ? uint2(1001022u, 16912u)
        : (g == 9u) ? uint2(574788u, 10801u)
        : (g == 10u) ? uint2(574788u, 4228u)
        : uint2(476719u, 1100u);
}

// Letter i of the board's line `which`: 0 HIGH, 1 SCORE, 2 PIRXCY, 3 9999.
uint SCORE_Char(uint which, uint i)
{
    return (which == 0u) ? ((i == 1u) ? 1u : ((i == 2u) ? 2u : 0u))
        : (which == 1u) ? (3u + i)
        : (which == 2u) ? ((i == 0u) ? 8u : ((i == 1u) ? 1u : ((i == 2u) ? 6u : ((i == 3u) ? 9u : ((i == 4u) ? 4u : 10u)))))
        : 11u;
}

// How much of point `c` is lit on line `which` of `chars` letters, `c` in the font's pixels from
// the line's top-left corner and `px` a screen pixel in those units: square pixels for the
// heading, round dots of light for the entry. Too small to make out, the pixels fade to their
// average light. In .y, how much of a pixel's place `c` is in (for the unlit dots behind).
float2 SCORE_Line(uint which, uint chars, float2 c, float px, bool square)
{
    float2 cell = floor(c);
    float inside = step(0.0, c.x) * step(0.0, c.y) * step(cell.y, 6.0) * step(cell.x, (chars * 6.0) - 2.0);
    uint column = (uint)max(cell.x, 0.0);
    uint x = column % 6u;
    uint row = (uint)clamp(cell.y, 0.0, 6.0);
    uint2 bits = SCORE_Glyph(SCORE_Char(which, min(column / 6u, chars - 1u)));
    uint word = (row < 4u) ? bits.x : bits.y;
    uint shift = (((row < 4u) ? (3u - row) : (6u - row)) * 5u) + (4u - min(x, 4u));
    float bit = (float)((word >> shift) & 1u) * step((float)x, 4.0);
    float2 f = frac(c) - 0.5;
    float shape = square ? Fill(max(abs(f.x), abs(f.y)) - 0.45, px) : Fill(length(f) - 0.42, px);
    shape = lerp(square ? 0.81 : 0.55, shape, saturate(((1.0 / px) - 2.5) / 1.5));
    return float2(bit * shape, shape * step((float)x, 4.0)) * inside;
}

// The board's colour at `p` in `box` (left, right, bottom, top), `px` a screen pixel.
float3 SCORE_Board(float2 p, float4 box, float px, float clock)
{
    float width = box.y - box.x;
    float2 q = (p - box.xz) / width;
    float h = (box.w - box.z) / width;
    float qx = px / width;
    float swing = Ease(clock);
    // A deep navy screen with faint scanlines, in a magenta tube with a thin cyan line inside.
    float3 face = lerp(float3(0.010, 0.012, 0.030), float3(0.022, 0.020, 0.055), q.y / h);
    face *= 1.0 - (0.22 * lerp(0.5, step(0.5, frac(q.y / 0.012)), saturate(((0.012 / qx) - 3.0) / 3.0)));
    float edge = min(min(q.x, 1.0 - q.x), min(q.y, h - q.y));
    face = lerp(face, float3(0.80, 0.18, 0.62), Fill(abs(edge - 0.022) - 0.008, qx));
    face = lerp(face, float3(0.18, 0.62, 0.80), 0.8 * Fill(abs(edge - 0.046) - 0.003, qx));
    // Where each line is: the heading's two lines, a dotted rule, the name and the score.
    float dh = 0.84 / 29.0;
    float dn = 0.84 / 35.0;
    float ds = 0.70 / 23.0;
    float top0 = h - 0.085;
    float top1 = top0 - (7.0 * dh) - 0.035;
    float rule = top1 - (7.0 * dh) - 0.045;
    float topn = rule - 0.045;
    float tops = topn - (7.0 * dn) - 0.055;
    bool heading = q.y > (rule + 0.01);
    bool first = q.y > (top1 + (0.5 * 0.035));
    bool name = q.y > (tops + (0.5 * 0.055));
    uint which = heading ? (first ? 0u : 1u) : (name ? 2u : 3u);
    uint chars = (which == 0u) ? 4u : ((which == 1u) ? 5u : ((which == 2u) ? 6u : 4u));
    float dot_ = heading ? dh : (name ? dn : ds);
    float top = heading ? (first ? top0 : top1) : (name ? topn : tops);
    float2 c = float2((q.x - 0.5) / dot_ + (((chars * 6.0) - 1.0) * 0.5), (top - q.y) / dot_);
    float2 lit = SCORE_Line(which, chars, c, qx / dot_, heading);
    [branch]
    if (heading)
    {
        // Gold, yellow at the top of each letter through orange to a pinkish red at its foot,
        // over a magenta shadow, a gleam sweeping across it and back with the clock.
        float shadow = SCORE_Line(which, chars, c - 0.4, qx / dot_, true).x;
        float row = saturate(c.y / 7.0);
        float3 gold = lerp(float3(0.85, 0.80, 0.32), float3(0.85, 0.46, 0.12), saturate(row * 1.6));
        gold = lerp(gold, float3(0.80, 0.20, 0.32), saturate((row - 0.6) * 2.5));
        float gleam = q.x - (0.35 * q.y) - lerp(-0.4, 1.4, swing);
        gold += float3(0.10, 0.10, 0.08) * exp(-(gleam * gleam) / 0.006);
        face = lerp(face, float3(0.30, 0.04, 0.26), shadow * (1.0 - lit.x));
        face = lerp(face, gold, lit.x);
    }
    else
    {
        // The entry in dots of light over faint unlit dots: the name in cyan with a wave of
        // light running along it, the score warm white, pulsing a little.
        float3 ink = name ? (float3(0.26, 0.80, 0.90) * (0.82 + (0.18 * sin((c.x * 0.35) - (swing * TAU * 2.0)))))
                          : (float3(0.85, 0.80, 0.58) * (0.86 + (0.14 * sin(swing * TAU * 3.0))));
        face += float3(0.012, 0.018, 0.036) * lit.y;
        face = lerp(face, ink, lit.x);
        // The dotted rule between heading and entry.
        float dash = lerp(0.5, step(0.5, frac(q.x / 0.025)), saturate(((0.025 / qx) - 3.0) / 2.0));
        face = lerp(face, float3(0.25, 0.55, 0.80), 0.7 * dash * Fill(abs(q.y - rule) - 0.004, qx) * step(0.1, q.x) * step(q.x, 0.9));
    }
    return face;
}

// ---------------------------------------------------------------------------------------------

// The colour of a sign's face. `q` is the point in characters from the top-left corner of the
// words and `d` how far it is from their outline (negative inside); `edge` is how far in from
// the sign's edge it is and `px` a screen pixel, both in characters; `hum` how brightly it
// burns; `picture` what a screen shows behind its word.
float3 SignFace(Sign s, float2 q, float d, float edge, float px, float hum, float3 picture)
{
    // How well the characters can be drawn at this size: filled from about 6 pixels high, as
    // tube round their strokes from about 16. Smaller than that they fade to an even glow, so
    // they do not shimmer.
    float shown = saturate(((1.0 / px) - 6.0) / 4.0);
    float tubed = saturate(((1.0 / px) - 16.0) / 8.0);
    float3 panel = float3(0.024, 0.018, 0.034);
    float3 face;
    [branch]
    if (s.look == 7)
    {
        // An advert poster: its picture, and its lettering in the brand's ink with a fine dark
        // edge, so it reads on any part of the picture.
        float letters = Inside(-d, px) * shown;
        float edging = Inside(0.025 - d, px) * (1.0 - letters) * shown;
        face = lerp(picture, float3(0.03, 0.02, 0.03), edging * 0.6);
        face = lerp(face, s.trim, letters);
    }
    else if (s.look == 5)
    {
        // A video screen: its picture, the word over it in white, a thin dark bezel and a
        // faint grid of the screen's own pixels.
        float letters = Inside(-d, px) * shown;
        face = lerp(picture * 0.82, float3(0.85, 0.85, 0.90), letters);
        face *= lerp(0.30, 1.0, Inside(edge - 0.04, px));
    }
    else if (s.look == 8)
    {
        // An audio screen: its picture, and its word along the top in dots of light like the
        // rest of the screen, in its palette's top colour, on a faint field of unlit dots just
        // round the word (how far the point is from the characters says where that is). Too
        // small to read, the word fades to its average glow over the same patch.
        float lit = Inside(-d, px);
        float bulb = Inside(0.36 - length(frac(q * 8.0) - 0.5), px * 8.0);
        bulb = lerp(0.8, bulb, saturate(((1.0 / (px * 8.0)) - 2.5) / 1.0));
        float band = Inside((GLYPH_RANGE + PAD) - d, px);
        face = picture + (s.trim * 0.85 * lerp(0.14 * band, (bulb * lit) + (0.04 * bulb * band), shown));
        face *= lerp(0.30, 1.0, Inside(edge - 0.04, px));
    }
    else if (s.look == 6)
    {
        // An LED ticker: dots of light on black where the characters are.
        float lit = Inside(-d, px);
        float bulb = Inside(0.36 - length(frac(q * 8.0) - 0.5), px * 8.0);
        bulb = lerp(0.8, bulb, saturate(((1.0 / (px * 8.0)) - 2.5) / 1.0));
        face = float3(0.012, 0.010, 0.014) + (s.colour * lerp(0.25, (bulb * lit) + (0.05 * bulb), shown));
    }
    else if (s.look == 2)
    {
        // Ink on a box lit from inside, with a thin dark frame.
        float ink = lerp(0.30, Inside(-d, px), shown);
        face = lerp(s.colour * 0.58, s.trim, ink);
        face *= lerp(0.35, 1.0, Inside(edge - 0.05, px));
    }
    else if (s.look == 3)
    {
        // Dots of light where the characters are, with a dashed tube round the edge. Each point
        // takes its light from the character itself, so the words keep their shape; eight dots to
        // a character (fourteen on a big sign) are laid over them, smoothing into even light once
        // they are under about 3.5 pixels apart.
        float lit = Inside(-d, px);
        float dots = (s.size > 0.09) ? 14.0 : 8.0;
        float bulb = Inside(0.36 - length(frac(q * dots) - 0.5), px * dots);
        bulb = lerp(0.8, bulb, saturate(((1.0 / (px * dots)) - 2.5) / 1.0));
        float letters = lerp(0.30, (bulb * lit) + (0.07 * bulb * (1.0 - lit)), shown);
        float dash = step(0.45, frac((q.x + q.y) * 6.0));
        float border = Inside(0.028 - abs(edge - 0.08), px) * lerp(0.6, dash, shown);
        face = panel + (s.colour * letters) + (s.trim * border * 0.85);
    }
    else
    {
        // Neon: either a tube round each stroke or the strokes filled with light, brightest
        // down their middles, with a soft glow round them and a tube round the sign's edge.
        float filled = Inside(-d, px) * (0.72 + (0.28 * saturate(-d / 0.05)));
        float tube = Inside(0.022 - abs(d + 0.014), px) + (0.30 * exp(-abs(d + 0.014) / 0.016));
        float strokes = (s.look == 0) ? lerp(filled, tube, tubed) : filled;
        float halo = 0.30 * exp(-max(d, 0.0) / 0.02) * (1.0 - Inside(-d, px));
        float letters = lerp(0.34, saturate(strokes + halo), shown);
        float border = Inside(0.030 - abs(edge - 0.085), px) * shown;
        face = panel + (s.colour * letters) + (s.trim * border * 0.85);
    }
    return face * hum * NEON;
}

// The colour of sign `s` at point `p`, where a screen pixel is `aa` long across and up. This
// is where words are picked for the signs that leave it until they are drawn, and where the
// one lookup of the characters' table is made.
float3 SignColour(Sign s, float2 p, float2 aa, float clock)
{
    Sign t = s;
    // Where the words go, and how many characters fit across (or down) it.
    float4 area = s.box;
    float edge = BoxDepth(p, s.box);
    float framed = 0.0;
    float3 picture = float3(0.0, 0.0, 0.0);
    float most = 0.0;
    [branch]
    if (s.look == 4)
    {
        // A stack of small signs, one to a tenant, each a word of one or two characters,
        // hung one above the other on a dark frame.
        float span = ((2.0 + (2.0 * PAD)) + 0.35) * s.size;
        float k = floor((s.box.w - p.y) / span);
        float tenant = (s.id * 16.0) + k;
        Dress(t, tenant);
        t.vertical = 1.0;
        area = float4(s.box.x, s.box.y, s.box.w - (k * span) - ((2.0 + (2.0 * PAD)) * s.size), s.box.w - (k * span));
        framed = step(p.y, area.z);
        edge = min(edge, BoxDepth(p, area));
        most = 2.0;
    }
    else if (s.look == 5)
    {
        // A screen: the picture in a square at the left (or in the middle of a narrow screen),
        // and the word beside it (or along the bottom).
        float width = s.box.y - s.box.x;
        float height = s.box.w - s.box.z;
        bool wide = width > (1.3 * height);
        float2 centre = wide ? float2(s.box.x + (0.5 * height), s.box.z + (0.5 * height)) : float2((s.box.x + s.box.y) * 0.5, s.box.z + (0.62 * height));
        float half_ = wide ? (0.47 * height) : (0.34 * height);
        float2 c = (p - centre) / half_;
        picture = Picture(s, c, max(aa.x, aa.y) / half_, clock);
        t.size = wide ? (0.30 * height) : (0.20 * height);
        t.vertical = 0.0;
        area = wide ? float4(s.box.x + (0.95 * height), s.box.y - (0.04 * height), s.box.z, s.box.w) : float4(s.box.x, s.box.y, s.box.z + (0.02 * height), s.box.z + (0.30 * height));
        most = floor(((area.y - area.x) / t.size) - (2.0 * PAD));
    }
    else if (s.look == 8)
    {
        // An audio screen: a strip along the top for its word, and below it a spectrum, an
        // oscilloscope or (on a billboard tower) a ring of bars. The word is a music one, or the
        // music brand's name, in the screen's top colour.
        float width = s.box.y - s.box.x;
        float height = s.box.w - s.box.z;
        float strip = 0.22 * height;
        float4 screen = float4(s.box.x, s.box.y, s.box.z, s.box.w - strip);
        float2 size = float2(width, screen.w - screen.z);
        float2 uv = (p - screen.xz) / size;
        float seed = Pick(s.id, 520u);
        float which = Pick(s.id, 521u);
        float aspect = size.x / size.y;
        // The billboard towers' screens (all taller than 0.163) are big enough for a ring and
        // a few more bars; the band screens (all under 0.162) get fewer, bigger bars and no
        // ring. Either way the bars are few enough to stay bars, rather than the spectrum's
        // smooth outline, from the farther rings.
        bool big = s.size > 0.162;
        // What it shows (0 a spectrum, 1 a wave, 2 a ring) and where, worked out first so each
        // is drawn from one place in the code: a squarer screen may show a ring in the middle;
        // a wide one a spectrum, a wave, or a ring in a square at its left with a spectrum
        // beside it.
        float mode = (which < 0.60) ? 0.0 : ((which < 0.80) ? 1.0 : (big ? 2.0 : 0.0));
        float left = s.box.x;
        float2 square = float2((p.x - ((s.box.x + s.box.y) * 0.5)) / size.y, uv.y - 0.5) + 0.5;
        if ((mode > 1.5) && (aspect >= 1.6))
        {
            square = float2((p.x - s.box.x) / size.y, uv.y);
            left = s.box.x + size.y;
            mode = (square.x < 1.0) ? 2.0 : 0.0;
        }
        float2 across = float2(s.box.y - left, size.y);
        float2 fuv = (mode > 1.5) ? square : float2((p.x - left) / across.x, uv.y);
        float2 fpx = (mode > 1.5) ? (aa / size.y) : (aa / across);
        [branch]
        if ((mode > 0.5) && (mode < 1.5))
        {
            picture = AUDIO_Wave(fuv, fpx, clock, seed, float2(48.0 * aspect, 48.0));
        }
        else
        {
            // The spectrum's bars or the ring's, from the one copy of the bars' code.
            float2 rings = float2(24.0, 6.0);
            float2 bars = big ? float2(round(clamp(11.0 * across.x / across.y, 10.0, 32.0)), 10.0)
                              : float2(round(clamp(9.0 * across.x / across.y, 8.0, 24.0)), 8.0);
            AUDIO_Grid g = AUDIO_FlatBars(fuv, fpx, bars);
            if (mode > 1.5)
            {
                g = AUDIO_RingBars(fuv, fpx, rings);
            }
            picture = AUDIO_Bars(g, clock, seed);
            picture = (mode > 1.5) ? ((picture + AUDIO_Hub(fuv, fpx, clock, seed)) * AUDIO_RingLeds(fuv, fpx, rings))
                                   : (picture * (0.35 + (0.65 * AUDIO_Led(g.at * AUDIO_LEDS, g.cell / AUDIO_LEDS))));
        }
        picture *= step(uv.y, 1.0);
        t.trim = AUDIO_Palette(0.95, seed);
        area = float4(s.box.x, s.box.y, screen.w, s.box.w);
        t.word = (Pick(s.id, 522u) < 0.5) ? WORD_KARAOKE : WORD_COUNT;
        float n = (t.word < WORD_COUNT) ? (float)WORDS[WORD_KARAOKE].y : (float)BRAND_WORDS[BRAND_ONPU].y;
        t.size = min(strip / (1.0 + (2.0 * PAD)), width / (n + (4.0 * PAD)));
        t.vertical = 0.0;
    }
    else if (s.look != 6)
    {
        most = floor(((area.y - area.x) / t.size) - (2.0 * PAD));
    }
    // A restaurant's board (a share of the word signs) or the ramen shop's sign (look 9): its
    // face, the box its words go in and which words, sized to fill the box, drawn as a poster is
    // (look 7 for SignFace). A statement of its own, with [branch], so it is only ever run for
    // these signs.
    bool board = FOOD_IsBoard(s);
    [branch]
    if (board || (s.look == 9))
    {
        float2 word = float2(0.0, 0.0);
        float seed = FOOD_SeedOf(s.id);
        [branch]
        if (board)
        {
            uint layout = FOOD_LayoutFor(s.box.yw - s.box.xz);
            uint icon = FOOD_IconOf(s.id);
            picture = FOOD_Sign(layout, icon, p, s.box, max(aa.x, aa.y), clock, seed, s.colour, s.trim, area, word).rgb;
            t.trim = FOOD_Ink(layout, s.trim);
            t.word = (word.x > 0.5) ? WORD_OPEN : FOOD_WORD[icon];
        }
        else
        {
            picture = FOOD_Ramen(p, s.box, max(aa.x, aa.y), clock, seed, area, word);
            t.trim = float3(0.55, 0.05, 0.06);
            t.word = (word.x > 0.5) ? WORD_MENYA : WORD_SHOP;
        }
        t.look = 7;
        t.vertical = word.y;
        float n = WORDS[t.word].y;
        t.size = FOOD_WordSize(area, word.y, n, PAD);
        // A word across a board sits next to its pictogram, not out in the middle of the board.
        area.y = (board && (word.y < 0.5)) ? min(area.y, area.x + ((n + (2.0 * PAD)) * t.size)) : area.y;
    }
    // The high score board (look 10): pixel letters of its own, no words from the glyph table;
    // drawn as a poster is.
    [branch]
    if (s.look == 10)
    {
        picture = SCORE_Board(p, s.box, max(aa.x, aa.y), clock);
        t.look = 7;
        most = 0.0;
    }
    if ((t.word >= WORD_COUNT) && (s.look != 6) && (s.look != 7) && (most >= 1.0))
    {
        t.word = PickWord(t.id, 800u, most);
    }
    // The run of text to draw: the sign's word, or on a poster the brand's name across the top
    // and its slogan along the bottom.
    uint2 run = (t.word < WORD_COUNT) ? WORDS[t.word] : ((s.look == 8) ? BRAND_WORDS[BRAND_ONPU] : uint2(0, 0));
    [branch]
    if (s.look == 7)
    {
        float width = s.box.y - s.box.x;
        float height = s.box.w - s.box.z;
        uint brand = Brand(s);
        // A tall poster has its product in the middle, the brand's name across the top and the
        // slogan along the bottom; a wide one has its product at the left and the name over the
        // slogan beside it.
        bool wide = width > (1.25 * height);
        float2 centre = wide ? float2(s.box.x + (0.55 * height), s.box.z + (0.50 * height)) : float2((s.box.x + s.box.y) * 0.5, s.box.z + (0.45 * height));
        float half_ = wide ? (0.42 * height) : min(0.52 * width, 0.33 * height);
        picture = Advert(brand, (p - centre) / half_, max(aa.x, aa.y) / half_, clock, s.colour, Pick(s.id, 701u));
        bool upper = wide ? (p.y > (s.box.z + (0.42 * height))) : (p.y > (s.box.z + (0.70 * height)));
        float left = s.box.x + (1.10 * height);
        area = wide ? (upper ? float4(left, s.box.y - (0.04 * width), s.box.z + (0.42 * height), s.box.w - (0.08 * height))
                             : float4(left, s.box.y - (0.04 * width), s.box.z + (0.08 * height), s.box.z + (0.38 * height)))
                    : (upper ? float4(s.box.x + (0.05 * width), s.box.y - (0.05 * width), s.box.w - (0.25 * height), s.box.w - (0.03 * height))
                             : float4(s.box.x + (0.10 * width), s.box.y - (0.10 * width), s.box.z + (0.035 * height), s.box.z + (0.135 * height)));
        // (Both sides of ?: are read, so the brands' table is never read past its end.)
        uint slogan = (Pick(s.id, 702u) < 0.6) ? WORD_NEW : WORD_LIMITED;
        run = upper ? ((brand < BRAND_COUNT) ? BRAND_WORDS[min(brand, BRAND_COUNT - 1)] : WORDS[WORD_RAMEN]) : WORDS[slogan];
        // A brand's name fills its strip edge to edge; a word keeps its margin.
        float framing = (upper && (brand < BRAND_COUNT)) ? 0.0 : (2.0 * PAD);
        t.size = min((area.w - area.z) / (1.0 + framing), (area.y - area.x) / (run.y + framing));
        t.vertical = 0.0;
        t.trim = upper ? s.trim : float3(1.0, 1.0, 1.0);
    }
    // The point against the words: in characters from the top-left corner of the first.
    float2 extent = float2(area.y - area.x, area.w - area.z) / t.size;
    float2 from_top = float2(p.x - area.x, area.w - p.y) / t.size;
    float2 q = from_top;
    float2 uv = float2(0.0, 0.0);
    uint g = TICKER_BLANK;
    if ((s.look == 6) || ((s.look == 8) && (s.vertical > 1.5)))
    {
        q.y -= (extent.y - 1.0) * 0.5;
        g = TickerChar(q, (Ease(clock) * 9.0) + (Pick(t.id, 97u) * TICKER_LENGTH), uv);
    }
    else if (run.y > 0)
    {
        float n = run.y;
        float2 words = (t.vertical > 0.5) ? float2(1.0, n) : float2(n, 1.0);
        q = from_top - ((extent - words) * 0.5);
        g = TextChar(q, run, t.vertical, uv);
    }
    float d = 1.0;
#if !ENV
    [branch]
    if (g != TICKER_BLANK)
    {
        d = Glyph(g, uv);
    }
#endif
    // Small signs buzz and drop out now and then; the big ones and the screens only flicker,
    // so the street does not darken when one of them buzzes.
    float hum = Hum(t.id, clock);
    hum = ((s.look == 5) || (s.look >= 7) || (t.look == 7) || (s.size > 0.09)) ? lerp(1.0, hum, 0.25) : hum;
    float3 face = SignFace(t, q, d, edge / t.size, max(aa.x, aa.y) / t.size, hum, picture);
    if (s.look == 7)
    {
        // The poster is lit by floodlights along its foot, brighter low down, and sits in a thin
        // dark frame.
        float rise = (p.y - s.box.z) / (s.box.w - s.box.z);
        face *= 0.62 + (0.40 * exp(-rise / 0.22));
        face = lerp(face, float3(0.05, 0.05, 0.06), saturate(0.5 + ((0.006 - edge) / max(aa.x, aa.y))));
    }
    return lerp(face, float3(0.025, 0.025, 0.03), framed);
}

// The sign a ring shows at a point, kept so its face can be drawn once after all the rings: the
// characters' table is costly to build into the shader, and far more so inside the rings' loop.
struct SignHit
{
    Sign sign;
    float2 p;
    float2 aa;
    float weight;   // how much of the picture it makes up
};

// The light a sign spills into the wet air round it, with the long thin sideways flare an
// anamorphic lens draws from bright lights.
float3 SignGlow(Sign s, float2 p, float clock)
{
    // A pale lit box or a screen is a large bright area, so the light it throws is held down
    // more than a neon tube's.
    float3 light = (s.look == 2) ? (s.colour * 0.55) : (lerp(s.colour, s.trim, 0.3) * ((s.look == 5) ? 0.6 : ((s.look == 8) ? 0.45 : 1.0)));
    if (s.look == 4)
    {
        light = float3(0.85, 0.45, 0.80);
    }
    if ((s.look == 7) || (s.look == 9) || (s.look == 10))
    {
        light = s.colour * 0.7;
    }
    float2 outside = max(max(s.box.xz - p, p - s.box.yw), 0.0);
    float3 glow = light * 0.15 * exp(-length(outside) / 0.03);
    glow += lerp(light, float3(0.35, 0.65, 1.00), 0.6) * 0.06 * exp(-outside.y / 0.004) * exp(-outside.x / 0.045);
    float hum = Hum(s.id, clock);
    hum = ((s.look == 5) || (s.look >= 7) || (s.size > 0.09)) ? lerp(1.0, hum, 0.25) : hum;
    return glow * hum * step(s.box.z, s.box.w);
}

// A building's big signs.
struct Signs
{
    Sign tower;
    Sign side;
    Sign side2;
    Sign roof;
};

Signs Layout(Block b, float width)
{
    Signs s;
    s.tower = TowerSign(b);
    s.side = SideSign(b, width, s.tower, 0);
    s.side2 = SideSign(b, width, s.tower, 1);
    s.roof = RoofSign(b, width, s.tower);
    return s;
}

// The colour a building's walls are: dark metal for offices and billboard towers, concrete for
// flats and old blocks, pale tile for the bar buildings, each a little different.
float3 WallColour(Block b)
{
    float3 wall = (b.kind == 0) ? float3(0.055, 0.060, 0.078)
        : (b.kind == 1) ? float3(0.080, 0.078, 0.082)
        : (b.kind == 2) ? float3(0.100, 0.088, 0.085)
        : (b.kind == 3) ? float3(0.075, 0.070, 0.066)
        : float3(0.040, 0.040, 0.050);
    return wall * (0.80 + (0.40 * Pick(b.id, 10u)));
}

// One window bay of a near building. `f` is the point within the bay, 0 to 1 across and up
// the floor; `size` is the bay's size; `cell` which bay and floor it is; `aa` a screen pixel.
float3 Bay(Block b, float3 wall, float2 f, float2 size, float2 cell, float2 aa, float clock)
{
    // How finely the bay can be drawn: fine lines like blinds and slats fade out as it shrinks.
    float fine = saturate((min(size.x / aa.x, size.y / aa.y) - 12.0) / 12.0);
    float id = b.id;
    float window_id = floor(Pick3(cell, id, 11u) * 1048576.0);
    float3 colour = wall;
    // How far from the bay's sides, in screen pixels.
    float side = min(f.x, 1.0 - f.x) * size.x / aa.x;
    [branch]
    if ((b.kind == 0) || (b.kind == 4))
    {
        // Offices, and the billboard towers under their panels: a curtain wall of glass in bands, with a dark spandrel at each floor and thin
        // mullions. Whole floors are lit in cool white, and some runs of bays.
        float floor_lit = step(Pick3(float2(0.0, cell.y), id, 12u), 0.55);
        float run = step(Pick3(float2(floor(cell.x / 3.0), cell.y), id, 13u), 0.22);
        float lit = Switching(window_id, clock, abs(floor_lit - run));
        float glass = saturate(0.5 + ((f.y - 0.24) * size.y / aa.y));
        float3 light = lerp(float3(0.62, 0.80, 1.00), float3(0.95, 0.97, 1.00), Pick3(float2(0.0, cell.y), id, 14u));
        light *= 0.34 + (0.24 * Pick3(cell, id, 15u));
        // The ceiling's light strip and the desks low down.
        light *= 0.80 + (0.55 * exp(-pow((f.y - 0.95) / 0.035, 2.0)));
        light *= 1.0 - (0.40 * saturate(0.5 + ((0.36 - f.y) * size.y / aa.y)) * step(0.5, frac((f.x * 2.0) + Pick3(cell, id, 16u))));
        // Unlit glass gives back the night sky, with a faint sheen slanting across it.
        float3 night = lerp(float3(0.030, 0.028, 0.065), float3(0.11, 0.07, 0.18), saturate((f.y - 0.24) / 0.76));
        night += 0.05 * fine * smoothstep(0.25, 0.0, abs(frac(f.x + (0.4 * f.y) + Pick3(cell, id, 17u)) - 0.5));
        float3 pane = lerp(night, light, lit);
        colour = lerp((wall * 0.55) + float3(0.012, 0.012, 0.018), pane, glass);
        colour = lerp(colour, wall * 0.35, saturate(1.5 - side));
    }
    else if (b.kind == 1)
    {
        float lit = Switching(window_id, clock, step(Pick3(cell, id, 18u), 0.45));
        float3 light = lerp(float3(1.00, 0.66, 0.36), float3(1.00, 0.84, 0.60), Pick3(cell, id, 19u)) * (0.45 + (0.35 * Pick3(cell, id, 21u)));
        if (Pick(id, 8u) < 0.5)
        {
            // Flats seen from the balcony side: a slab edge, a frosted railing panel, and the
            // windows set back behind it, curtained when lit. Some balconies keep an air
            // conditioner by the railing.
            float slab = saturate(0.5 + ((0.10 - f.y) * size.y / aa.y));
            float railing = saturate(0.5 + ((0.42 - f.y) * size.y / aa.y)) * (1.0 - slab);
            float folds = 0.80 + (0.20 * fine * sin(f.x * size.x * 420.0));
            float3 window = lerp(float3(0.020, 0.020, 0.035), light * folds, lit);
            float3 panel = lerp(float3(0.11, 0.115, 0.13), light * 0.32, lit * 0.6) * (0.92 + (0.08 * fine * sin(f.x * size.x * 900.0)));
            colour = window;
            colour = lerp(colour, panel, railing);
            colour = lerp(colour, wall * 1.7, slab);
            float unit = step(Pick3(cell, id, 22u), 0.45);
            float box = BoxCover(f * size, float4(0.66 * size.x, 0.92 * size.x, 0.10 * size.y, 0.31 * size.y), aa) * unit;
            colour = lerp(colour, float3(0.26, 0.26, 0.28) * (0.6 + (0.4 * f.y)), box);
            // The wall between neighbours' balconies.
            colour = lerp(colour, wall * 1.2, saturate(2.0 - side));
        }
        else
        {
            // Flats seen from the corridor side: an open walkway on every floor behind a solid
            // parapet, its ceiling lamps lighting the doors.
            float parapet = saturate(0.5 + ((0.40 - f.y) * size.y / aa.y));
            float slab = saturate(0.5 + ((0.07 - f.y) * size.y / aa.y));
            float lamp_on = Switching(window_id + 3.0, clock, step(Pick3(cell, id, 23u), 0.90));
            float2 at = (f - float2(0.5, 0.94)) * size;
            float lamp = BoxCover(at, float4(-0.007, 0.007, -0.002, 0.002), aa) * lamp_on;
            float pool = exp(-pow(at.x / 0.03, 2.0)) * saturate((f.y - 0.35) / 0.6) * lamp_on;
            float door = BoxCover(f * size, float4(0.30 * size.x, 0.56 * size.x, 0.40 * size.y, 0.88 * size.y), aa);
            float3 corridor = lerp(float3(0.025, 0.026, 0.030), float3(0.10, 0.095, 0.085), door);
            corridor += pool * float3(0.30, 0.34, 0.36) * lerp(0.6, 1.2, door);
            corridor = lerp(corridor, float3(0.90, 0.97, 1.00), lamp);
            colour = lerp(corridor, wall * (1.15 + (0.25 * pool)), parapet);
            colour = lerp(colour, wall * 1.5, slab);
        }
    }
    else if (b.kind == 2)
    {
        // A bar building: pale tile, and on each floor two windows glowing softly the colour of
        // whatever bar is up there, a small lit panel between them, and a dark band of wall
        // between floors. A few floors are shut.
        float tiles = 0.92 + (0.08 * fine * step(0.08, frac(f.x * size.x / 0.012)) * step(0.08, frac(f.y * size.y / 0.012)));
        colour = wall * tiles;
        float open = Switching(window_id, clock, step(Pick3(float2(0.0, cell.y), id, 24u), 0.72));
        float3 bar = lerp(Neon(Pick3(float2(0.0, cell.y), id, 25u)), float3(1.0, 0.72, 0.48), 0.55) * 0.34;
        float blinds = 0.80 + (0.20 * fine * step(0.5, frac(f.y * size.y / 0.006)));
        float half_ = step(0.5, f.x);
        float x = frac(f.x * 2.0);
        float window = BoxCover(float2(x * size.x * 0.5, f.y * size.y), float4(0.12 * size.x * 0.5, 0.80 * size.x * 0.5, 0.26 * size.y, 0.80 * size.y), aa);
        float3 room = lerp(float3(0.02, 0.02, 0.03), bar * blinds * (0.8 + (0.4 * Pick3(cell + float2(half_, 0.0), id, 26u))), open);
        colour = lerp(colour, room, window);
        float panel = BoxCover(f * size, float4(0.44 * size.x, 0.56 * size.x, 0.36 * size.y, 0.70 * size.y), aa) * step(Pick3(float2(0.0, cell.y), id, 27u), 0.6);
        colour = lerp(colour, lerp(float3(0.03, 0.03, 0.04), Neon(Pick3(float2(1.0, cell.y), id, 28u)) * 0.55, open), panel);
        colour = lerp(colour, wall * 0.45, saturate(0.5 + ((0.10 - f.y) * size.y / aa.y)));
    }
    else
    {
        // An old concrete block: small windows with pale frames, blinds in the lit ones, an air
        // conditioner under some and a drainpipe down every third bay.
        float lit = Switching(window_id, clock, step(Pick3(cell, id, 26u), 0.38));
        float3 light = lerp(float3(1.00, 0.72, 0.42), float3(0.80, 0.92, 1.00), step(0.6, Pick3(cell, id, 27u))) * (0.45 + (0.35 * Pick3(cell, id, 28u)));
        float blinds = 0.78 + (0.22 * fine * step(0.45, frac(f.y * size.y / 0.005)));
        float4 frame_box = float4(0.20 * size.x, 0.80 * size.x, 0.30 * size.y, 0.88 * size.y);
        float frame = BoxCover(f * size, frame_box, aa);
        float pane = BoxCover(f * size, frame_box + float4(0.005, -0.005, 0.005, -0.005), aa);
        colour = lerp(colour, wall * 1.6, frame);
        colour = lerp(colour, lerp(float3(0.02, 0.02, 0.03), light * blinds, lit), pane);
        float unit = step(Pick3(cell, id, 29u), 0.40);
        float box = BoxCover(f * size, float4(0.26 * size.x, 0.56 * size.x, 0.06 * size.y, 0.25 * size.y), aa) * unit;
        float fan = saturate(1.0 - length(((f * size) - float2(0.41 * size.x, 0.155 * size.y)) / (0.07 * size.y)));
        colour = lerp(colour, float3(0.28, 0.28, 0.29) * (1.0 - (0.5 * step(0.15, fan) * fine)), box);
        float pipe = BoxCover(f * size, float4(-0.003, 0.003, -1.0, 2.0), aa) * step(fmod(cell.x, 3.0), 0.5);
        colour = lerp(colour, wall * 0.5, pipe);
    }
    return colour;
}

// The ground floor: shops side by side behind pillars, lit inside, some with their shutters
// part way down and some with a row of red paper lanterns under the sign; a pair of glowing
// drink machines at the corner of some buildings.
float3 Shopfront(Block b, float3 wall, float2 f, float w, float2 aa, float clock)
{
    float shops = Shops(b);
    float span = w / shops;
    float k = floor(f.x / span);
    float x = f.x - (k * span);
    float shop = (b.id * 4.0) + k;
    float fine = saturate(((0.01 / aa.y) - 1.0) / 2.0);
    float3 colour = wall * 0.6;
    float3 inside = lerp(float3(1.00, 0.78, 0.52), float3(0.88, 0.95, 1.00), step(0.5, Pick(shop, 22u))) * (0.22 + (0.22 * Pick(shop, 23u)));
    inside *= 0.80 + (0.20 * fine * step(0.5, frac(f.y / 0.012)));
    float glass = BoxCover(float2(x, f.y), float4(0.008, span - 0.008, -1.0, GROUND - 0.030), aa);
    float shutter = step(Pick(shop, 24u), 0.22);
    float down = (GROUND - 0.030) - ((0.3 + (0.7 * Pick(shop, 27u))) * (GROUND - 0.030));
    float3 front = inside * (0.85 + (0.15 * fine * step(0.06, frac(x / 0.035))));
    float3 metal = float3(0.07, 0.07, 0.08) * (0.85 + (0.15 * fine * step(0.5, frac(f.y / 0.004))));
    front = lerp(front, metal, shutter * step(down, f.y));
    colour = lerp(colour, front, glass);
    // Red paper lanterns hung in a row under the shop's sign.
    [branch]
    if (Pick(shop, 25u) < 0.35)
    {
        float2 r = float2((frac(x / 0.028) - 0.5) * 0.028 / 0.009, (f.y - (GROUND - 0.042)) / 0.012);
        float round_ = length(r);
        float lantern = saturate(0.5 + ((1.0 - round_) * 0.010 / aa.y)) * step(0.01, x) * step(x, span - 0.01);
        float bands = 0.80 + (0.20 * fine * cos(r.y * 9.0));
        colour = lerp(colour, float3(1.00, 0.30, 0.16) * bands * (1.0 - (0.35 * round_ * round_)), lantern);
    }
    // Drink machines at the corner.
    [branch]
    if (Pick(b.id, 26u) < 0.4)
    {
        float machine = BoxCover(f, float4(w - 0.034, w - 0.008, 0.0, 0.050), aa);
        float3 face = float3(0.80, 0.88, 1.00) * 0.55;
        face = lerp(face, Neon(Pick3(floor(f / 0.006), b.id, 31u)) * 0.8, fine * step(0.030, f.y) * step(f.y, 0.044) * step(0.5, frac(f.x / 0.006)));
        face = lerp(face, float3(0.10, 0.10, 0.12), step(f.y, 0.018));
        colour = lerp(colour, face, machine);
    }
    return colour;
}

// What stands on a roof: a railing round the edge, a water tank on legs, boxes of machinery,
// and on the taller buildings a mast with a red light. All dark against the glow of the sky.
float4 Rooftop(Block b, float l, float r, float2 p, float2 aa, float clock)
{
    float top = b.top;
    float w = r - l;
    float cover = BoxCover(p, float4(l, r, top + 0.0110, top + 0.0135), aa);
    float post = frac((p.x - l) / 0.025) * 0.025;
    cover = max(cover, BoxCover(float2(post, p.y), float4(0.0, 0.0016, top, top + 0.0135), aa) * step(l, p.x) * step(p.x, r));
    [branch]
    if (Pick(b.id, 30u) < 0.55)
    {
        float tx = l + (w * (0.08 + (0.55 * Pick(b.id, 31u))));
        float tw = 0.045 + (0.025 * Pick(b.id, 32u));
        cover = max(cover, BoxCover(p, float4(tx, tx + tw, top + 0.020, top + 0.056), aa));
        float cap = length((p - float2(tx + (tw * 0.5), top + 0.056)) / float2(tw * 0.5, 0.009));
        cover = max(cover, saturate(0.5 + ((1.0 - cap) * 0.009 / aa.y)));
        cover = max(cover, BoxCover(p, float4(tx + 0.004, tx + 0.007, top, top + 0.021), aa));
        cover = max(cover, BoxCover(p, float4(tx + tw - 0.007, tx + tw - 0.004, top, top + 0.021), aa));
    }
    [unroll]
    for (uint k = 0; k < 2; k++)
    {
        float ux = l + (w * (0.05 + (0.75 * Pick(b.id, 33u + k))));
        float uw = 0.030 + (0.030 * Pick(b.id, 35u + k));
        float uh = 0.012 + (0.016 * Pick(b.id, 37u + k));
        cover = max(cover, BoxCover(p, float4(ux, ux + uw, top, top + uh), aa));
    }
    float3 colour = float3(0.020, 0.020, 0.032);
    [branch]
    if (top > 0.75)
    {
        float mx = l + (w * (0.30 + (0.40 * Pick(b.id, 39u))));
        float mh = 0.10 + (0.08 * Pick(b.id, 40u));
        cover = max(cover, BoxCover(p, float4(mx - 0.0013, mx + 0.0013, top, top + mh), aa));
        float2 tip = (p - float2(mx, top + mh)) / max(aa, 0.003);
        float lamp = saturate(exp(-dot(tip, tip) / 2.5) * 1.5) * Beacon(b.id, clock);
        colour = lerp(colour, float3(1.0, 0.16, 0.12), lamp);
        cover = max(cover, lamp);
    }
    return float4(colour, cover);
}

// Fire escapes and air conditioners on the narrow old buildings: an iron stair zigzagging up one
// side floor by floor, and outdoor units with their pipes clinging to the other. A bar
// building's stack of signs hangs on one side, so its stair goes on the other. `light` is the
// signs' light falling on them.
float3 Clutter(Block b, float3 colour, float3 wall, float2 f, float w, float storey, float2 aa, float3 light)
{
    float stack_left = (Pick(b.id, 51u) < 0.5) ? 1.0 : 0.0;
    float stair_left = (b.kind == 2) ? (1.0 - stack_left) : step(Pick(b.id, 120u), 0.5);
    float level = floor(storey);
    float up = frac(storey) * b.storey;
    [branch]
    if (Pick(b.id, 121u) < 0.75)
    {
        float x = (stair_left > 0.5) ? f.x : (w - f.x);
        float2 q = float2(x, up);
        float landing = BoxCover(q, float4(0.0, 0.070, 0.0, 0.0035), aa);
        float rail = BoxCover(q, float4(0.0, 0.070, 0.0235, 0.026), aa);
        float post = BoxCover(float2(frac(x / 0.0233) * 0.0233, up), float4(0.0, 0.0016, 0.0, 0.026), aa) * step(x, 0.071);
        float t = up / b.storey;
        float run = (fmod(level, 2.0) < 0.5) ? lerp(0.010, 0.062, t) : lerp(0.062, 0.010, t);
        float stair = saturate(0.5 + ((0.0022 - abs(x - run)) / aa.x)) * step(x, 0.07);
        float metal = max(max(landing, rail), max(post, stair));
        colour = lerp(colour, float3(0.022, 0.022, 0.028) + (light * 0.4), metal);
    }
    [branch]
    if (Pick(b.id, 122u) < 0.8)
    {
        float x = (stair_left > 0.5) ? (w - f.x) : f.x;
        float2 q = float2(x, up);
        float unit = step(Pick3(float2(level, 1.0), b.id, 123u), 0.75);
        float shift = 0.010 * Pick3(float2(level, 2.0), b.id, 124u);
        float box = BoxCover(q, float4(0.006 + shift, 0.040 + shift, 0.006, 0.030), aa) * unit;
        float fan = length(q - float2(0.020 + shift, 0.018)) - 0.008;
        float3 ac = (float3(0.26, 0.26, 0.27) * (0.7 + (0.3 * saturate(up / 0.03)))) + (light * 0.5);
        ac = lerp(ac, ac * 0.35, Fill(fan, aa.y));
        colour = lerp(colour, ac, box);
        float pipes = max(BoxCover(q, float4(0.046, 0.049, -1.0, 2.0), aa), BoxCover(q, float4(0.054, 0.056, -1.0, 2.0), aa));
        colour = lerp(colour, wall * 0.55, pipes);
    }
    return colour;
}

// The sign a round tower carries at a point (see TOWER_Draw), as the city's signs are drawn: the
// LED band as an audio screen in its palette's light, which runs a ticker along its top; the neon
// sign as a word sign running down, lit as Dress lights the others.
Sign TOWER_Sign(TowerScreen screen)
{
    Sign s = Blank();
    Dress(s, screen.id);
    s.box = screen.box;
    s.size = screen.size;
    s.word = screen.word;
    s.vertical = 2.0;
    if (screen.look == 8)
    {
        s.look = 8;
        s.colour = AUDIO_Light(Pick(s.id, 520u));
        s.trim = s.colour;
    }
    return s;
}

// One ring of near buildings: what it shows at a direction. The ring is `D` away, with `cells`
// places round it each holding a building or an open street, and buildings `low` to `high`
// tall. Returns the colour and how much it covers; the light its signs spill into the air is
// added to `glow`. Where a sign covers the point, the colour is left out in proportion and the
// sign is handed back in `hit`, to be drawn after all the rings. Below the street the ring is
// seen again, upside down in the wet asphalt.
float4 Facade(float phi, float e, float pixel, float clock, float D, float cells, float low, float high, float ring, inout float3 glow, inout SignHit hit)
{
    float ce = max(cos(e), 0.05);
    float height = (D * tan(clamp(e, -1.3, 1.45))) + EYE;
    // The reflection in the street: blurred and rippled, and dimmer the more steeply the
    // street is looked down at.
    float mirrored = step(height, 0.0);
    float h = abs(height);
    float shine = lerp(1.0, 0.10 + (0.42 * exp(e / 0.10)), mirrored);
    float angle = TAU / cells;
    float at = (phi + PI) / angle;
    float place = floor(at);
    float width = angle * D;
    float2 p = float2(frac(at) * width, h);
    // A screen pixel on the facade, across and up: looking up, the floors crowd together, so a
    // pixel covers more of the wall up than across.
    float2 aa = float2(pixel * D / ce, pixel * D / (ce * ce));
    if (mirrored > 0.5)
    {
        p.x += 0.002 * sin((h * 150.0) + (Ease(clock) * TAU * 2.0) + (Noise2(float2(p.x * 40.0, h * 8.0)) * 6.0));
        aa *= float2(3.0, 6.0);
    }
    float id = fmod(place, cells) + 1000.0 + (ring * 97.0);
    // Above the tallest building the ring could have, and the signs on its roofs, there is
    // nothing of it, so none of it is worked out.
    [branch]
    if (h > high + 0.35)
    {
        return float4(0.0, 0.0, 0.0, 0.0);
    }

    // This building and its signs, and the light its signs spill into the air; the neighbours'
    // too where the point is near them. One loop, so the layout is built into the shader once.
    Block b = (Block)0;
    Signs signs = (Signs)0;
    float3 local = float3(0.0, 0.0, 0.0);
    [loop]
    for (int k = -1; k <= 1; k++)
    {
        if (((k < 0) && (p.x > 0.12)) || ((k > 0) && (p.x < width - 0.12)))
        {
            continue;
        }
        Block nb = NearBlock(fmod(place + cells + k, cells) + 1000.0 + (ring * 97.0), width, low, high);
        Signs ns = Layout(nb, width);
        float2 q = p - float2(k * width, 0.0);
        local += SignGlow(ns.tower, q, clock) + SignGlow(ns.side, q, clock) + SignGlow(ns.side2, q, clock) + SignGlow(ns.roof, q, clock);
        if (k == 0)
        {
            b = nb;
            signs = ns;
        }
    }
    // A round tower stands in this place instead of a flat building: drawn whole, with its own
    // reflection in the street, lit by the signs round it; their light and its own go into
    // `glow`. It has no panels, so it is drawn before they are worked out.
    [branch]
    if (b.kind == 5)
    {
        local *= NEON;
        glow += local * shine;
        Tower tower = TOWER_Make(b.id, ((place + 0.5) * angle) - PI, D, width, low, high);
        TowerScreen screen;
        float4 drawn = TOWER_Draw(tower, phi, e, pixel, clock, local, glow, screen);
#if !ENV
        // Its LED band or neon sign is drawn after the rings, as the other buildings' signs are.
        [branch]
        if (screen.cover > 0.0)
        {
            hit.sign = TOWER_Sign(screen);
            hit.p = screen.p;
            hit.aa = screen.aa;
            hit.weight = screen.cover * shine;
        }
#endif
        return drawn;
    }
    // The panels on this band of floors, and on the bands above and below, light the air too.
    float band = BandHeight(b);
    float ceiling = Shown(signs.tower) ? (signs.tower.box.z - 0.01) : 100.0;
    Sign band_sign = Blank();
    [loop]
    for (int j = -1; j <= 1; j++)
    {
        Sign s = BandSign(b, h + (j * band), ceiling, signs.side, signs.side2);
        local += SignGlow(s, p, clock);
        if (j == 0)
        {
            band_sign = s;
        }
    }
    local *= NEON;
    glow += local * shine;

    float4 result = float4(0.0, 0.0, 0.0, 0.0);
    [branch]
    if ((b.present > 0.5) && (h < b.top + 0.30) && (p.x > b.l - 0.10) && (p.x < b.r + 0.10))
    {
        float l = b.l;
        float r = b.r;
        if (Setback(b) && (h > b.top * 0.82))
        {
            float cut = (r - l) * 0.18;
            l += cut;
            r -= cut;
        }
        float body = BoxCover(p, float4(l, r, -1.0, b.top), aa);
        [branch]
        if (body > 0.0)
        {
            float2 f = float2(p.x - l, h);
            float w = r - l;
            // The wall: a little uneven, streaked by the rain, lit from the street below and by
            // the signs round it, and darker into its corners.
            float3 wall = WallColour(b);
            wall *= 0.85 + (0.30 * Noise2((f * float2(9.0, 5.0)) + (id * 0.37)));
            wall *= 1.0 - (0.30 * smoothstep(0.5, 0.85, Noise2(float2(f.x * 60.0, f.y * 3.0) + id)));
            wall *= 1.0 + (1.4 * exp(-h / 0.12));
            wall *= 0.55 + (0.45 * smoothstep(0.0, 0.05, min(f.x, w - f.x)));
            wall += local * (((b.kind == 0) || (b.kind == 4)) ? 0.45 : 0.30);
            float3 colour = wall;
            float floors = floor((b.top - GROUND - 0.02) / b.storey);
            float storey = (h - GROUND) / b.storey;
#if ENV
            // Reflections are small and soft: the floors show as their average light, which
            // keeps those shaders quick to build.
            colour = (h < GROUND) ? ((wall * 1.4) + float3(0.10, 0.08, 0.06)) : ((storey < floors) ? lerp(wall, float3(0.42, 0.38, 0.34), 0.22) : wall);
#else
            [branch]
            if (h < GROUND)
            {
                colour = Shopfront(b, wall, f, w, aa, clock);
            }
            else if (storey < floors)
            {
                float bay = w / b.bays;
                float2 g = float2(f.x / bay, storey);
                colour = Bay(b, wall, frac(g), float2(bay, b.storey), floor(g), aa, clock);
                [branch]
                if ((b.kind == 2) || (b.kind == 3))
                {
                    colour = Clutter(b, colour, wall, f, w, storey, aa, local);
                }
            }
#endif
            // A band of neon round the crown of some towers, and a strip of light down one
            // corner of others.
            float glassy = ((b.kind == 0) || (b.kind == 4)) ? 1.0 : 0.0;
            colour = lerp(colour, Neon(Pick(id, 36u)) * 0.85 * NEON, BoxCover(f, float4(0.0, w, b.top - 0.013, b.top - 0.006), aa) * glassy * step(Pick(id, 35u), 0.45));
            colour = lerp(colour, Neon(Pick(id, 38u)) * 0.8 * NEON, BoxCover(f, float4(0.0, 0.004, GROUND, b.top - 0.02), aa) * glassy * step(Pick(id, 37u), 0.30));
            // Mist low in the street, catching the neon.
            colour = lerp(colour, (HAZE * 0.55) + (local * 2.0), 0.22 * exp(-h / 0.20));
            result = float4(colour, body);
        }
#if !ENV
        float4 roof = Rooftop(b, l, r, p, aa, clock);
        result.rgb = lerp(result.rgb, roof.rgb, roof.a);
        result.a = max(result.a, roof.a);
#endif
        // The roof board's legs.
        Sign roof_sign = signs.roof;
        float legs = BoxCover(p, float4(roof_sign.box.x + 0.02, roof_sign.box.x + 0.024, b.top, roof_sign.box.z), aa);
        legs = max(legs, BoxCover(p, float4(roof_sign.box.y - 0.024, roof_sign.box.y - 0.02, b.top, roof_sign.box.z), aa));
        legs *= step(roof_sign.box.z, roof_sign.box.w);
        result.rgb = lerp(result.rgb, float3(0.03, 0.03, 0.04), legs);
        result.a = max(result.a, legs);
        // The signs never overlap, so only the one the point is deepest inside counts.
        Sign sign = signs.tower;
        if (BoxDepth(p, signs.side.box) > BoxDepth(p, sign.box))
        {
            sign = signs.side;
        }
        if (BoxDepth(p, signs.side2.box) > BoxDepth(p, sign.box))
        {
            sign = signs.side2;
        }
        if (BoxDepth(p, band_sign.box) > BoxDepth(p, sign.box))
        {
            sign = band_sign;
        }
        if (BoxDepth(p, roof_sign.box) > BoxDepth(p, sign.box))
        {
            sign = roof_sign;
        }
        Sign shop_sign = ShopSign(b, p.x);
        if (BoxDepth(p, shop_sign.box) > BoxDepth(p, sign.box))
        {
            sign = shop_sign;
        }
        float cover = BoxCover(p, sign.box, aa);
        if (FOOD_IsBoard(sign))
        {
            cover = FOOD_SignCover(p, sign.box, max(aa.x, aa.y), clock, FOOD_SeedOf(sign.id));
        }
#if ENV
        result.rgb = lerp(result.rgb, lerp(sign.colour, sign.trim, 0.3) * 0.45 * NEON * ((sign.look == 8) ? 0.40 : 1.0), cover);
        result.a = max(result.a, cover);
        cover = 0.0;
#else
        result.rgb *= 1.0 - cover;
#endif
        result.a = max(result.a, cover);
        hit.sign = sign;
        hit.p = p;
        hit.aa = aa;
        hit.weight = cover * shine;
    }
    // In the street the reflection is laid over the dark wet asphalt.
    result.rgb = lerp(float3(0.020, 0.017, 0.030), result.rgb, shine);
    return result;
}
