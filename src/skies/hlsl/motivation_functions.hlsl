// Motivation: a clear sunrise over soft hills, with motivational lines written large across the
// sky in six places round the horizon. Each place shows a different line, and the set changes
// with where the player stands: every MOT_CELL studs there is a new set, the old line folding
// shut and the new one opening as the player crosses, so a match runs through many of the lines.
// The clock cannot pick them (it only swings to and fro); it makes the lines float a little and a
// soft shine pass over them, and the clouds drift.

static const float TAU = 6.2831853;
static const float PI = 3.14159265;

static const float MOT_SLOTS = 6.0;     // places round the horizon
static const uint MOT_STRIDE = 33;      // lines between one place's and the next's, so they differ
static const float MOT_CELL = 64.0;     // studs the player moves for a new set of lines
static const float MOT_FOLD = 2.0;      // studs either side of a cell's edge over which a line folds
static const float MOT_EM = 0.068;      // radians to an em at SIZE 1 (about 4 degrees)
static const float MOT_ELEV = 0.30;     // the middle of a line's rows, radians up
static const float MOT_LINE = 1.12;     // em from one row of text to the next
static const float MOT_RIM = 0.05;      // em of dark edge round the letters, so they read on cloud

float Hash1(float x) { return frac(sin(x * 127.1) * 43758.5453); }
float Hash2(float2 p) { return frac(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }

float Noise2(float2 p)
{
    float2 cell = floor(p);
    float2 f = frac(p);
    f = f * f * (3.0 - (2.0 * f));
    return lerp(lerp(Hash2(cell), Hash2(cell + float2(1.0, 0.0)), f.x),
                lerp(Hash2(cell + float2(0.0, 1.0)), Hash2(cell + float2(1.0, 1.0)), f.x), f.y);
}

float Fbm(float2 p)
{
    float sum = 0.0;
    float amp = 0.5;
    [unroll] for (int k = 0; k < 4; k++)
    {
        sum += amp * Noise2(p);
        p = (p * 2.03) + float2(17.1, 9.3);
        amp *= 0.5;
    }
    return sum;
}

// The sky clock eased to a stop at both ends, so nothing driven by it jerks where it turns.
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

// The sun, low on the game sun's bearing so shadows in the game lean its way; a fixed bearing
// when the game gives none.
float3 MOT_Sun()
{
    float3 lamp = -G[16].xyz;
    float bearing = (dot(lamp.xz, lamp.xz) > 1e-6) ? atan2(lamp.z, lamp.x) : 0.6;
    float rise = 0.07;
    return float3(cos(bearing) * cos(rise), sin(rise), sin(bearing) * cos(rise));
}

// The open sky: warm at the horizon, clear blue overhead, brighter toward the sun.
float3 MOT_Sky(float3 n, float3 sun, float pixel)
{
    float up = saturate(n.y);
    float3 high = float3(0.22, 0.43, 0.76);
    float3 middle = float3(0.66, 0.64, 0.80);
    float3 sky = lerp(HORIZON_COLOUR, middle, smoothstep(0.0, 0.22, up));
    sky = lerp(sky, high, smoothstep(0.15, 0.80, up));
    float facing = 0.5 + (0.5 * dot(n, sun));
    sky *= lerp(0.84, 1.05, facing);
    sky += HORIZON_COLOUR * 0.22 * pow(facing, 8.0) * exp(-up / 0.18);
    float apart = acos(clamp(dot(n, sun), -1.0, 1.0));
    sky += float3(1.0, 0.82, 0.58) * 0.12 * exp(-apart / 0.06);
    return lerp(sky, float3(1.0, 0.95, 0.84), Fill(apart - 0.014, pixel));
}

// Soft fair-weather clouds on a flat deck overhead, lit warm on the sun's side, drifting a little
// to and fro with the clock. Returns their colour and how much they cover.
float4 MOT_Clouds(float3 n, float3 sun, float clock)
{
    if (n.y < 0.01)
    {
        return float4(0.0, 0.0, 0.0, 0.0);
    }
    float2 p = (n.xz / (n.y + 0.06)) * 0.9;
    p += float2(0.06, 0.02) * (Ease(clock) - 0.5);
    float shape = Fbm(p * 1.6);
    float cover = saturate((shape - lerp(0.76, 0.36, saturate(CLOUDS * 0.5))) * 5.0);
    // Toward the sun the cloud is thinner there, so brighter.
    float lit = saturate(0.5 + ((shape - Fbm((p + (sun.xz * 0.08)) * 1.6)) * 6.0));
    float3 shade = lerp(float3(0.52, 0.50, 0.62), HORIZON_COLOUR * 0.9, 0.35);
    float3 bright = lerp(float3(1.0, 0.96, 0.92), HORIZON_COLOUR, 0.35 * exp(-n.y / 0.25));
    float3 colour = lerp(shade, bright, lit);
    // Thinner and hazier near the horizon, where the deck is seen at a slant.
    cover *= smoothstep(0.01, 0.12, n.y);
    return float4(colour, cover * 0.9);
}

// Two ranges of low hills round the horizon, hazy with distance; noise taken round a circle so
// there is no seam behind the player.
float3 MOT_Hills(float3 sky, float phi, float e, float pixel)
{
    float2 round_ = float2(cos(phi), sin(phi));
    float far_ = 0.030 + (0.055 * Fbm((round_ * 2.2) + 4.0));
    float near_ = 0.008 + (0.042 * Fbm((round_ * 3.6) + 11.0));
    float3 far_colour = lerp(sky, float3(0.36, 0.38, 0.56), 0.55);
    float3 near_colour = float3(0.16, 0.17, 0.27);
    sky = lerp(sky, far_colour, Fill(e - far_, pixel));
    sky = lerp(sky, near_colour, Fill(e - near_, pixel));
    // Below the horizon the near hills run on into dark fields under a warm haze.
    float below = saturate(-e * 8.0);
    return lerp(sky, float3(0.10, 0.10, 0.16) + (HORIZON_COLOUR * 0.04), below);
}

// One character's code (0 a space) from the text table.
uint MOT_Char(uint i)
{
    uint4 entry = TEXT_CHARS[i / 20];
    uint k = i % 20;
    return (entry[k / 5] >> ((k % 5) * 6)) & 63;
}

float MOT_Advance(uint code)
{
    return TEXT_ADVANCE[code >> 2][code & 3];
}

float MOT_RowWidth(uint row)
{
    return (row >> 19) / 32.0;
}

// The distance kept in one four-bit sample of a letter's row.
float MOT_Sample(uint4 row, uint column)
{
    uint level = (row[column >> 3] >> ((column & 7) * 4)) & 15;
    return ((level / 15.0) - 0.5) * 2.0 * TEXT_RANGE;
}

// Signed distance in em (negative inside) from `p`, in em from the letter's origin on the
// baseline, to letter `g`'s outline.
float MOT_Glyph(uint g, float2 p)
{
    float2 at = float2((p.x - TEXT_LEFT) / TEXT_STEP, (TEXT_TOP - p.y) / TEXT_STEP) - 0.5;
    if ((at.x < -0.5) || (at.y < -0.5) || (at.x > TEXT_COLS - 0.5) || (at.y > TEXT_ROWS - 0.5))
    {
        return TEXT_RANGE;
    }
    float2 c = clamp(at, 0.0, float2(TEXT_COLS - 1.001, TEXT_ROWS - 1.001));
    uint2 i = (uint2)c;
    float2 f = c - i;
    uint4 upper = TEXT_GLYPHS[(g * TEXT_ROWS) + i.y];
    uint4 lower = TEXT_GLYPHS[(g * TEXT_ROWS) + i.y + 1];
    float top = lerp(MOT_Sample(upper, i.x), MOT_Sample(upper, i.x + 1), f.x);
    float bottom = lerp(MOT_Sample(lower, i.x), MOT_Sample(lower, i.x + 1), f.x);
    return lerp(top, bottom, f.y);
}

// The lines at direction (phi, e): .x how much letter covers the point, .y how much of the dark
// edge round the letters, .z how far along its row the point is (0 to 1), for the shine.
float3 MOT_Words(float phi, float e, float pixel, float clock)
{
    float slot_width = TAU / MOT_SLOTS;
    float at = ((phi + PI) / slot_width) + 0.25;
    float slot = fmod(floor(at), MOT_SLOTS);
    float across = (frac(at) - 0.5) * slot_width;

    // The set of lines for the cell the player is in, and how open they are near its edges.
    float2 place = G[11].xz / MOT_CELL;
    float2 cell = floor(place);
    float2 f = place - cell;
    float edge = min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y)) * MOT_CELL;
    float open = smoothstep(0.0, MOT_FOLD, edge);
    if (open < 0.02)
    {
        return float3(0.0, 0.0, 0.0);
    }
    uint first = (uint)(Hash2((cell * 0.7311) + 3.17) * QUOTE_COUNT) % QUOTE_COUNT;
    uint4 quote = QUOTES[(first + ((uint)slot * MOT_STRIDE)) % QUOTE_COUNT];
    float widest = max(MOT_RowWidth(quote.x), max(MOT_RowWidth(quote.y), MOT_RowWidth(quote.z)));
    float em = min(MOT_EM * SIZE, (slot_width * 0.84) / widest);

    // Em from the middle of the block of rows; up is up. Each place sits a little higher or
    // lower than the next, and floats gently with the clock.
    float middle = MOT_ELEV + ((Hash1(slot + 0.5) - 0.5) * 0.08) + (0.004 * sin((Ease(clock) * TAU) + (slot * 1.7)));
    float x = (across * cos(e)) / em;
    float y = (e - middle) / (em * open);
    float rows = (float)quote.w;
    float half_ = rows * MOT_LINE * 0.5;
    float r = floor((half_ - y) / MOT_LINE);
    if ((r < 0.0) || (r >= rows))
    {
        return float3(0.0, 0.0, 0.0);
    }
    uint row = (r < 0.5) ? quote.x : ((r < 1.5) ? quote.y : quote.z);
    float row_width = MOT_RowWidth(row);
    float u = x + (row_width * 0.5);
    float v = y - (half_ - (r * MOT_LINE) - 0.91);
    if ((u < -0.1) || (u > row_width + 0.1))
    {
        return float3(0.0, 0.0, 0.0);
    }

    // Walk along the row to the character the point is over.
    uint start = row & 0x3FFF;
    uint count = (row >> 14) & 31;
    // Past the last character `code` stays 0, so the row's end draws nothing.
    uint code = 0;
    float left = 0.0;
    [loop] for (uint k = 0; k < count; k++)
    {
        uint c = MOT_Char(start + k);
        float step_ = MOT_Advance(c);
        if (u < left + step_)
        {
            code = c;
            break;
        }
        left += step_;
    }
    if (code == 0)
    {
        return float3(0.0, 0.0, 0.0);
    }
    float d = MOT_Glyph(code - 1, float2(u - left, v));
    // Edges are smoothed across the row, not up it: a folding line is squashed upright for a
    // moment, and widening its edges to match would smear each row into a box. It fades as it
    // gets thin instead.
    float px = pixel / em;
    float fade = smoothstep(0.0, 0.4, open);
    float letter = Fill(d, px);
    float rim = Fill(d - MOT_RIM, px) - letter;
    return float3(letter * fade, rim * fade, saturate(u / row_width));
}

// The whole sky at direction n.
float3 MOT_Scene(float3 n, float pixel, float clock, bool words)
{
    float phi = atan2(n.z, n.x);
    float e = asin(clamp(n.y, -1.0, 1.0));
    float3 sun = MOT_Sun();
    float3 sky = MOT_Sky(n, sun, pixel);
    float4 cloud = MOT_Clouds(n, sun, clock);
    sky = lerp(sky, cloud.rgb, cloud.a);
    if (words && (WORDS > 0.0))
    {
        float3 w = MOT_Words(phi, e, pixel, clock);
        // A soft shine passes along each row as the clock runs up, and back as it runs down.
        float from = (w.z - lerp(-0.2, 1.2, Ease(clock))) / 0.08;
        float shine = exp(-from * from);
        float3 ink = TEXT_COLOUR * (0.86 + (0.14 * shine));
        float strength = saturate(WORDS);
        sky = lerp(sky, float3(0.06, 0.05, 0.12), w.y * 0.45 * strength);
        sky = lerp(sky, ink * max(WORDS, 1.0), w.x * strength);
    }
    return MOT_Hills(sky, phi, e, pixel);
}
