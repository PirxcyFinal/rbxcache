// ---------------------------------------------------------------------------------------------
// Holograms: a few shapes of light floating over the roofs, each thrown up by a small projector
// on the roof below it and turning slowly to and fro: a wireframe globe held in a cradle, a
// folded paper crane beating its wings, a paper lantern with a crest on it and a double helix
// of points; and, with no projector, the ramen shop's mascot, a cat chef's head slurping a noodle
// over a giant bowl of ramen (HOLO_Ramen, just before HOLO_Layer). They are light, not things:
// their lines show through them, the far side dimmer; fine level lines run across them, and for
// a moment in each swing of the clock, each at its own point in it, one dims and a slice of it
// slips sideways, as a projector losing its signal would.
//
// Each stands at a fixed place in the world, so it is worked out exactly from the eye: the
// globe and the lantern by meeting the view ray with a sphere, the crane and the helix as points
// and lines placed in the plane across the view through their centre.

// Where each floats: bearing round the horizon (radians), horizontal distance from the eye and
// height of its centre above the street, and in .w the height of the roof its projector stands
// on. Each is just behind a building of the near city, over its roof, where the nearer roofs
// leave it clear: the globe low over the low ring-0 building at place 0, so it is close and
// large and seen even looking straight ahead; the crane over ring 1 place 12; the lantern over
// ring 1 place 7, drawn large; the helix over ring 1 place 4. The last three have open sky
// behind them. The ramen shop's (no projector: the bowl is its stand) is
// placed by its bowl and head (HOLO_BOWL, HOLO_CAT); its centre here is between them, where it is
// culled from, and in .w is the top of the shop's name board on the face of its building (ring 1
// place 8, across the open street of ring 0), which the bowl sits on. The order is the one
// HOLO_Layer numbers them in. Moving one means checking the roofs in front of it again
// (tools/scan.py, tools/place.py).
static const float4 HOLO_PLACES[5] = {
    float4(-2.705, 1.00, 0.60, 0.25),    // globe
    float4(2.094, 1.85, 2.40, 0.47),     // crane
    float4(-0.100, 2.60, 2.79, 0.73),    // lantern
    float4(-1.309, 1.90, 2.20, 1.42),    // helix
    float4(0.485, 2.06, 0.94, 0.30) };   // ramen
// Each one's projector: how far above the roof its lens is, where its cone of light ends (from
// the hologram's centre) and how wide it is there; and in .w how far round its centre the
// hologram and its faint glow reach, so nothing of it is worked out farther away. The ramen
// shop's has no beam (a cone narrower than nothing).
static const float4 HOLO_BEAMS[5] = {
    float4(0.12, -0.14, 0.09, 0.45),
    float4(0.21, -0.12, 0.14, 0.62),
    float4(0.18, -0.52, 0.10, 0.84),
    float4(0.16, -0.40, 0.10, 0.56),
    float4(0.0, 0.0, -1.0, 0.74) };
// Each one's size, for its glow, which is gone by 2.2 times this from its centre; in .y how far
// away the ring is that the building it stands on belongs to; and in .z where in the eased
// clock its glitch comes, a different point for each, well away from the clock's ends.
static const float3 HOLO_SIZES[5] = { float3(0.18, 0.7, 0.62), float3(0.26, 1.7, 0.30), float3(0.38, 1.7, 0.42), float3(0.24, 1.7, 0.72), float3(0.33, 1.7, 0.52) };
// How much bigger than its first design the lantern is drawn, so it reads from the street.
static const float HOLO_LANTERN = 1.3;

// Their light: teal, cyan, magenta. Held down; Roblox's bloom brightens them again.
static const float3 HOLO_TEAL = float3(0.25, 0.80, 0.72);
static const float3 HOLO_CYAN = float3(0.35, 0.72, 0.95);
static const float3 HOLO_MAGENTA = float3(0.92, 0.32, 0.78);
// The lantern's pink, warmer than the haze so it stands out from it, and its crest's pale cyan.
static const float3 HOLO_PINK = float3(0.95, 0.30, 0.60);
static const float3 HOLO_PALE = float3(0.55, 0.85, 1.00);

// How much of a pixel `px` wide a line `w` wide lights, `d` from its middle: the line and the
// pixel as two strips overlapping, so a line thinner than a pixel fades to its share of it
// rather than breaking up.
float HOLO_Thin(float d, float w, float px)
{
    return saturate((min(d + (0.5 * px), 0.5 * w) - max(d - (0.5 * px), -0.5 * w)) / px);
}

// Point `p` turned by `a` round the upright axis.
float3 HOLO_Turn(float3 p, float a)
{
    float c = cos(a);
    float s = sin(a);
    return float3((c * p.x) - (s * p.z), p.y, (s * p.x) + (c * p.z));
}

// A hologram as the eye sees it: the way to its centre, and the plane across the view through
// the centre, level across and tilted up, in which the pixel's ray is found.
struct HoloView
{
    float3 v;      // from the eye to the centre
    float d;       // how far that is
    float3 fwd;    // along the view
    float3 side;   // level, across the view to the right
    float3 lift;   // up the view
    float2 q;      // where the pixel's ray crosses the plane, in world units from the centre
    float px;      // a screen pixel in that plane
};

HoloView HOLO_View(float3 n, float3 centre, float eye, float pixel)
{
    HoloView w;
    w.v = centre - float3(0.0, eye, 0.0);
    w.d = length(w.v);
    w.fwd = w.v / w.d;
    w.side = normalize(float3(-w.fwd.z, 0.0, w.fwd.x));
    w.lift = cross(w.side, w.fwd);
    w.q = float2(dot(n, w.side), dot(n, w.lift)) * (w.d / max(dot(n, w.fwd), 0.01));
    w.px = pixel * w.d;
    return w;
}

// Where point `p` of a hologram (from its centre, in world axes) shows in the plane across the
// view, and in .z how far behind the centre it is.
float3 HOLO_Place(HoloView w, float3 p)
{
    float depth = dot(p, w.fwd);
    return float3(float2(dot(p, w.side), dot(p, w.lift)) * (w.d / (w.d + depth)), depth);
}

// How far the pixel is from the line `a` to `b` (each placed by HOLO_Place), and in .y how far
// behind the centre the nearest point of the line is.
float2 HOLO_Off(HoloView w, float3 a, float3 b)
{
    float2 pa = w.q - a.xy;
    float2 ba = b.xy - a.xy;
    float t = saturate(dot(pa, ba) / max(dot(ba, ba), 1e-8));
    return float2(length(pa - (ba * t)), lerp(a.z, b.z, t));
}

// A line of light from `a` to `b`, `width` across, with a tight glow round it; dimmer where it
// runs behind the centre, `deep` being how far back the hologram reaches.
float HOLO_Edge(HoloView w, float3 a, float3 b, float width, float deep)
{
    float2 off = HOLO_Off(w, a, b);
    float glow = 0.10 * exp(-off.x / ((2.0 * w.px) + width));
    return (HOLO_Thin(off.x, width, w.px) + glow) * lerp(1.0, 0.40, smoothstep(-deep, deep, off.y));
}

// How much of triangle `a b c` (placed by HOLO_Place) covers the pixel, its edges a pixel soft.
float HOLO_Face(HoloView w, float3 a, float3 b, float3 c)
{
    float2 e0 = b.xy - a.xy;
    float2 e1 = c.xy - b.xy;
    float2 e2 = a.xy - c.xy;
    float turn = sign((e0.x * e1.y) - (e0.y * e1.x));
    float2 p0 = w.q - a.xy;
    float2 p1 = w.q - b.xy;
    float2 p2 = w.q - c.xy;
    float d0 = turn * ((e0.x * p0.y) - (e0.y * p0.x)) / max(length(e0), 1e-6);
    float d1 = turn * ((e1.x * p1.y) - (e1.y * p1.x)) / max(length(e1), 1e-6);
    float d2 = turn * ((e2.x * p2.y) - (e2.y * p2.x)) / max(length(e2), 1e-6);
    return saturate(0.5 + (min(d0, min(d1, d2)) / w.px));
}

// Fine level lines across a hologram, `spacing` apart in its plane, drifting slowly up and down
// with the clock. Where they would be under four pixels apart they fade to their average, so
// they never shimmer; the average is the same either way.
float HOLO_Scan(float y, float spacing, float px, float clock)
{
    float fine = saturate(((spacing / px) * 0.5) - 1.0);
    float wave = 0.5 + (0.5 * cos(TAU * ((y / spacing) + (Ease(clock) * 2.0))));
    return 0.78 + (0.55 * fine * (wave - 0.5));
}

// The glitch: while the eased clock passes through a short stretch of its own, starting at
// `at`, a hologram dims a little and a few slices of it slip sideways, in two jolts. The clock
// crosses that stretch at most twice a swing, on the way up and on the way down, for a few
// frames; the stretches are kept away from the clock's ends, where it lingers. `y` is the height
// in its plane as a share of its size. Returns the slip, as a share of its size, and in .y how
// bright it is meanwhile, with a slight steady shimmer.
float2 HOLO_Glitch(float y, float clock, float at, float seed)
{
    float g = (Ease(clock) - at) / 0.04;
    float on = step(0.0, g) * step(g, 1.0);
    float jolt = step(0.5, g);
    float slice = floor((y * 6.0) + 20.0);
    float slip = on * step(Hash1(slice + (jolt * 13.0) + seed), 0.35) * (Hash1(slice + (jolt * 5.0) + seed + 0.37) - 0.5) * 0.18;
    float stutter = 1.0 - (on * lerp(0.20, 0.10, jolt));
    float shimmer = 0.96 + (0.04 * sin((Ease(clock) * TAU * 3.0) + (seed * 5.0)));
    return float2(slip, stutter * shimmer);
}

// The projector on a roof under a hologram: a short dark mast with a lit lens on its head, and
// a faint cone of light from the lens up to the hologram, with brighter rays in it turning as
// the hologram turns. `foot` is the roof, `lens` the lens and `top` the cone's wide end, each
// as a height from the hologram's centre; `wide` is the cone's radius there and `stout` how
// thick the mast is. Returns the mast's colour and cover; the light is put in `beam`.
float4 HOLO_Projector(HoloView w, float foot, float lens, float top, float wide, float stout, float turn, float3 tint, out float3 beam)
{
    float2 a = HOLO_Place(w, float3(0.0, lens, 0.0)).xy;
    float2 b = HOLO_Place(w, float3(0.0, top, 0.0)).xy;
    float2 f = HOLO_Place(w, float3(0.0, foot, 0.0)).xy;
    // The upright axis through the centre shows straight up the plane, so the cone's axis is
    // where the plane's x is 0.
    float t = (w.q.y - a.y) / (b.y - a.y);
    float r = lerp(0.014, wide, saturate(t));
    float x = w.q.x / r;
    float chord = sqrt(saturate(1.0 - (x * x)));
    float rays = 0.60 + (0.40 * cos((asin(clamp(x, -1.0, 1.0)) * 7.0) + turn));
    rays = lerp(0.60, rays, saturate(((r / w.px) / 12.0) - 0.5));
    float along = smoothstep(0.0, 0.06, t) * (1.0 - smoothstep(0.75, 1.0, t));
    beam = tint * (0.08 * chord * rays * along * lerp(1.5, 0.6, saturate(t)));
    float2 dl = (w.q - a) / float2(0.018 * stout, 0.007 * stout);
    beam += (tint * 0.60 * saturate(1.2 - length(dl))) + (tint * 0.10 * exp(-length(w.q - a) / 0.025));
    float2 aa = float2(w.px, w.px);
    float mast = BoxCover(w.q, float4(-0.007 * stout, 0.007 * stout, f.y, a.y), aa);
    mast = max(mast, BoxCover(w.q, float4(-0.022 * stout, 0.022 * stout, a.y - (0.016 * stout), a.y - (0.004 * stout)), aa));
    return float4(float3(0.018, 0.020, 0.030) + (tint * 0.06), mast);
}

// The globe: a sphere with its axis leaning, turning on it, wired with parallels and meridians
// every 30 degrees and its land drawn in dots of light, and a ring round it. It sits in a
// cradle of three dark claws that rise from round its projector's lens. `w` is the view of it,
// slipped sideways while it glitches, and `ray` the view ray to match; `still` is the view as
// it stands, for the cradle, which is a thing and does not glitch. `drop` is how far the globe
// has bobbed down and `base` the height of the lens, both from the globe's centre. Returns its
// colour, premultiplied, and how much it hides.
float4 HOLO_Globe(HoloView w, HoloView still, float3 ray, float clock, float drop, float base, float scan)
{
    const float r = 0.18;
    const float lean = 0.38;
    // Its axis leans toward the eye, so the ring is seen as a narrow tilted ellipse.
    float facing_b = -HOLO_PLACES[0].x;
    float turn = (Ease(clock) * 0.6) + 0.7;
    float3 tint = HOLO_CYAN;
    float along = dot(ray, w.v);
    float miss = sqrt(max((w.d * w.d) - (along * along), 0.0));
    float disc = (along * along) - ((w.d * w.d) - (r * r));
    float body = saturate(0.5 + ((r - miss) / w.px));
    float3 colour = float3(0.0, 0.0, 0.0);
    [branch]
    if (disc > 0.0)
    {
        float root = sqrt(disc);
        [loop]
        for (int k = 0; k < 2; k++)
        {
            float t = along + ((k == 0) ? -root : root);
            float3 p = (ray * t) - w.v;
            float facing = abs(dot(ray, p / r));
            // A screen pixel on the surface here, wider toward the rim where it is seen edge-on.
            float fp = (w.px * t / w.d) / max(facing, 0.25);
            // In the globe's own frame: stood upright, then turned.
            float3 s = HOLO_Turn(p, facing_b);
            s = float3((s.x * cos(lean)) + (s.y * sin(lean)), (s.y * cos(lean)) - (s.x * sin(lean)), s.z);
            s = HOLO_Turn(s, turn);
            float lat = asin(clamp(s.y / r, -1.0, 1.0));
            float lon = atan2(s.z, s.x);
            float grid = PI / 6.0;
            float ring_lat = round(lat / grid);
            float dlat = abs(lat - (ring_lat * grid)) * r;
            float dlon = abs(lon - (round(lon / grid) * grid)) * r * cos(lat);
            float lines = HOLO_Thin(dlat, (ring_lat == 0.0) ? 0.0055 : 0.0036, fp) * step(abs(ring_lat), 2.5) * ((ring_lat == 0.0) ? 1.25 : 1.0);
            lines = max(lines, HOLO_Thin(dlon, 0.0033, fp) * (1.0 - smoothstep(1.15, 1.40, abs(lat))));
            float shade = lines;
            [branch]
            if (k == 0)
            {
                // The land, as dots of light on a finer grid, where two slow noises agree.
                float3 u = s / r;
                float land = (Noise2((float2(u.x + (0.6 * u.z), u.y - (0.4 * u.z)) * 2.2) + 5.3) * 0.6) + (Noise2((float2(u.z - (0.5 * u.x), u.y + (0.3 * u.x)) * 3.7) + 1.7) * 0.4);
                land = smoothstep(0.50, 0.56, land) * (1.0 - smoothstep(1.10, 1.30, abs(lat)));
                float dots = PI / 40.0;
                float2 cell = float2((lon - (round(lon / dots) * dots)) * cos(lat), lat - (round(lat / dots) * dots)) * r;
                float spot = saturate(0.5 + (((0.30 * dots * r) - length(cell)) / fp));
                spot = lerp(spot, 0.28, saturate(((fp / (dots * r)) * 2.0) - 0.5));
                shade = max(lines, spot * land * 0.62);
                // Brighter toward the rim, as a shell of light seen edge-on.
                shade += (0.22 * pow(saturate(1.0 - facing), 2.5)) + 0.04;
            }
            colour += tint * shade * ((k == 0) ? 0.62 : 0.24);
        }
    }
    // The ring, in the plane square to the axis: two fine lines inside, a band of dashes going
    // round as the globe turns, and a fine line outside.
    float3 axis = HOLO_Turn(float3(-sin(lean), cos(lean), 0.0), -facing_b);
    float facing_ring = dot(ray, axis);
    float tr = dot(w.v, axis) / facing_ring;
    float3 pr = (ray * tr) - w.v;
    float across = length(pr) / r;
    float fr = (w.px * tr / w.d) / max(abs(facing_ring), 0.06) / r;
    float band = max(HOLO_Thin(abs(across - 1.42), 0.022, fr), HOLO_Thin(abs(across - 1.50), 0.014, fr));
    band = max(band, HOLO_Thin(abs(across - 1.80), 0.016, fr));
    float3 pf = HOLO_Turn(pr, facing_b);
    float2 flat = float2(dot(pf, float3(cos(lean), sin(lean), 0.0)), pf.z);
    float spin = ((atan2(flat.y, flat.x) + (turn * 0.6)) / TAU) * 36.0;
    float dash = smoothstep(0.30, 0.38, abs(frac(spin) - 0.5));
    band = max(band, HOLO_Thin(abs(across - 1.64), 0.09, fr) * lerp(0.28, 1.0, dash) * 0.7);
    // Behind the globe the ring is seen through it, dimmer.
    float behind = lerp(1.0, 0.40, smoothstep(-0.3 * r, 0.3 * r, dot(pr, w.fwd)));
    colour += HOLO_MAGENTA * band * 0.42 * behind * step(0.0, tr);
    colour *= scan;

    // The cradle: three dark claws from a collar just under the lens, curving out and up round
    // the globe's underside, each with a small lamp at its tip. The lens's cone of light rises
    // between them. It stands still: only the globe bobs and turns in it.
    float arms = 0.0;
    float lamps = 0.0;
    [loop]
    for (int a = 0; a < 3; a++)
    {
        // Set round so that none is seen edge-on straight across the globe's middle.
        float angle = (a * TAU / 3.0) + HOLO_PLACES[0].x + (0.5 * PI);
        float2 out_ = float2(cos(angle), sin(angle));
        float3 root = HOLO_Place(still, float3(out_.x * 0.30 * r, base - (0.02 * r), out_.y * 0.30 * r));
        float3 knee = HOLO_Place(still, float3(out_.x * 1.10 * r, drop - (0.95 * r), out_.y * 1.10 * r));
        float3 tip = HOLO_Place(still, float3(out_.x * 0.94 * r, drop - (0.34 * r), out_.y * 0.94 * r));
        float2 d1 = HOLO_Off(still, root, knee);
        float2 d2 = HOLO_Off(still, knee, tip);
        float thick = ((d2.x < d1.x) ? 0.028 : 0.040) * r;
        // A claw in front of the globe hides it; one behind is seen through it.
        float front = step(knee.z, 0.0);
        arms = max(arms, saturate(0.5 + ((thick - min(d1.x, d2.x)) / still.px)) * lerp(0.55, 1.0, front));
        lamps += exp(-length(still.q - tip.xy) / max(0.02 * r, still.px));
    }
    // The collar the claws grow from, round the projector's head.
    float3 collar = HOLO_Place(still, float3(0.0, base, 0.0));
    arms = max(arms, BoxCover(still.q, float4(-0.34 * r, 0.34 * r, collar.y - (0.07 * r), collar.y - (0.015 * r)), float2(still.px, still.px)));
    colour = (colour * (1.0 - (arms * 0.8))) + ((float3(0.020, 0.022, 0.034) + (tint * 0.11)) * arms);
    colour += tint * 0.45 * saturate(lamps);
    // The sphere darkens what is behind it a little, like tinted glass, so its lines read
    // against the lit buildings.
    float glass = body * lerp(0.42, 0.22, saturate(miss / r));
    return float4(colour, max(glass, arms));
}

// The paper crane's corners in its own frame (x across the wings, y up, z toward its head), in
// units of its size, and in .w how far each rises as the wings beat.
static const float4 HOLO_CRANE_POINTS[12] = {
    float4(0.0, -0.10, 0.12, 0.0),       // 0 the body's front, low
    float4(0.0, 0.05, 0.14, 0.0),        // 1 the body's front, on the ridge the wings fold from
    float4(0.0, -0.10, -0.12, 0.0),      // 2 the body's back, low
    float4(0.0, 0.05, -0.14, 0.0),       // 3 the body's back, on the ridge
    float4(0.0, -0.24, 0.0, 0.0),        // 4 the keel under the body
    float4(0.0, 0.42, 0.50, 0.0),        // 5 the top of the neck
    float4(0.0, 0.34, 0.62, 0.0),        // 6 the beak, the head bent down
    float4(0.0, 0.40, -0.58, 0.0),       // 7 the tip of the tail
    float4(-0.66, 0.10, -0.08, 0.26),    // 8 the left wing's tip
    float4(0.66, 0.10, -0.08, 0.26),     // 9 the right wing's tip
    float4(-0.30, 0.07, 0.0, 0.10),      // 10 the middle of the left wing's fold
    float4(0.30, 0.07, 0.0, 0.10) };     // 11 the middle of the right wing's fold
// Its folds, as lines between two corners, and in .z how bright each is: the neck, head and
// tail, the body, the wings' edges and, fainter, the fold down each wing.
static const float3 HOLO_CRANE_FOLDS[14] = {
    float3(0, 5, 1.0), float3(1, 5, 1.0), float3(5, 6, 1.0), float3(2, 7, 1.0), float3(3, 7, 1.0),
    float3(0, 4, 1.0), float3(4, 2, 1.0), float3(1, 3, 1.0),
    float3(1, 8, 1.0), float3(3, 8, 1.0), float3(1, 9, 1.0), float3(3, 9, 1.0),
    float3(10, 8, 0.5), float3(11, 9, 0.5) };
// Its faces, faintly filled, as three corners and how bright: the wings, the body, the neck
// and the tail.
static const float4 HOLO_CRANE_FACES[5] = {
    float4(1, 3, 8, 1.0), float4(1, 3, 9, 1.0), float4(0, 4, 2, 0.8), float4(0, 1, 5, 0.8), float4(2, 3, 7, 0.8) };

// A folded paper crane, wings beating slowly, turning a little to and fro about side-on: its
// folds as lines of light, its wings faintly filled.
float4 HOLO_Crane(HoloView w, float clock, float scan)
{
    const float s = 0.62;
    float turn = HOLO_PLACES[1].x + ((Ease(clock) - 0.5) * 0.5);
    float beat = sin((Ease(clock) * TAU) + 0.6);
    float3 corner[12];
    [loop]
    for (int i = 0; i < 12; i++)
    {
        float4 c = HOLO_CRANE_POINTS[i];
        corner[i] = HOLO_Place(w, HOLO_Turn(float3(c.x, c.y + (c.w * beat), c.z) * s, turn));
    }
    float lines = 0.0;
    [loop]
    for (int j = 0; j < 14; j++)
    {
        float3 f = HOLO_CRANE_FOLDS[j];
        lines += HOLO_Edge(w, corner[(int)f.x], corner[(int)f.y], 0.0075, 0.4 * s) * f.z;
    }
    float faces = 0.0;
    [loop]
    for (int k = 0; k < 5; k++)
    {
        float4 f = HOLO_CRANE_FACES[k];
        faces = max(faces, HOLO_Face(w, corner[(int)f.x], corner[(int)f.y], corner[(int)f.z]) * f.w);
    }
    float3 colour = HOLO_TEAL * ((saturate(lines) * 0.66) + (faces * 0.12)) * scan;
    return float4(colour, faces * 0.30);
}

// A paper lantern, round-bellied and ribbed all the way down, with a band at top and bottom,
// a tassel, and a crest of a five-petalled flower in a ring on its front and back. It
// turns slowly so the crests go round. `ray` is the view ray.
float4 HOLO_Lantern(HoloView w, float3 ray, float clock, float scan)
{
    // Its size: it is the farthest, so it is drawn bigger than a real lantern would be.
    const float S = HOLO_LANTERN;
    const float3 radii = float3(0.25, 0.325, 0.25) * S;
    // Turned so that a crest faces the eye halfway through the turn, whatever its bearing.
    float turn = ((Ease(clock) - 0.5) * 0.8) - HOLO_PLACES[2].x;
    float3 tint = HOLO_PINK;
    // Met as a sphere once the world is squeezed by the lantern's radii.
    float3 nn = ray / radii;
    float3 vv = w.v / radii;
    float a2 = dot(nn, nn);
    float b2 = dot(nn, vv);
    float disc = (b2 * b2) - (a2 * (dot(vv, vv) - 1.0));
    float3 colour = float3(0.0, 0.0, 0.0);
    float body = 0.0;
    [branch]
    if (disc > 0.0)
    {
        float root = sqrt(disc);
        [loop]
        for (int k = 0; k < 2; k++)
        {
            float t = (b2 + ((k == 0) ? -root : root)) / a2;
            float3 p = (ray * t) - w.v;
            float3 u = p / radii;
            float facing = abs(dot(ray, normalize(u / radii)));
            float fp = (w.px * t / w.d) / max(facing, 0.25);
            float3 s = HOLO_Turn(p, turn);
            float lon = atan2(s.z, s.x);
            float girth = length(s.xz);
            // Its ribs: level hoops close together, and faint seams down it. Near the top and
            // bottom the paper ends, at the bands.
            float rib = 0.055 * S;
            float y = p.y / rib;
            float hoop = HOLO_Thin(abs(y - round(y)) * rib, 0.0085 * S, fp);
            float cut = step(abs(u.y), 0.82);
            float seam = HOLO_Thin(abs(lon - (round(lon / (PI / 4.0)) * (PI / 4.0))) * girth, 0.004 * S, fp) * 0.5;
            // The crest, on the front and on the back: a ring with a flower in it, drawn on the
            // paper so it bends round with it.
            float crest_r = 0.13 * S;
            float2 c = float2(asin(sin(lon)) * girth, p.y) / crest_r;
            float ring = HOLO_Thin(abs(length(c) - 1.0) * crest_r, 0.010 * S, fp);
            float petal = length(c) - (0.36 + (0.42 * pow(abs(cos(atan2(c.y, c.x) * 2.5)), 0.8)));
            float flower = saturate(0.5 - (petal * crest_r / fp)) * 0.65;
            float crest = max(ring, flower) * step(abs(c.y), 1.2);
            // The paper glows from inside, brightest where it faces the eye.
            float paper = (max(hoop * 0.80, seam) + 0.06 + (0.15 * facing) + (0.10 * pow(saturate(1.0 - facing), 2.5))) * cut;
            colour += ((tint * paper) + (HOLO_PALE * crest * cut * 0.75)) * ((k == 0) ? 0.60 : 0.22);
            body = max(body, cut);
        }
    }
    colour *= scan;
    // The bands, top and bottom, as short drums seen across: denser light with lit rims.
    float3 top = HOLO_Place(w, float3(0.0, radii.y * 0.82, 0.0));
    float3 low = HOLO_Place(w, float3(0.0, -radii.y * 0.82, 0.0));
    float2 aa = float2(w.px, w.px);
    float hoop_w = 0.60 * radii.x;
    float deep = 0.047 * S;
    float band = BoxCover(w.q, float4(-hoop_w, hoop_w, top.y - (0.005 * S), top.y + deep), aa);
    band = max(band, BoxCover(w.q, float4(-hoop_w, hoop_w, low.y - deep, low.y + (0.005 * S)), aa));
    float rim = HOLO_Thin(abs(w.q.y - (top.y + deep)), 0.005 * S, w.px) + HOLO_Thin(abs(w.q.y - (low.y - deep)), 0.005 * S, w.px);
    rim *= step(abs(w.q.x), hoop_w);
    colour = lerp(colour, tint * 0.20 * scan, band) + (tint * rim * 0.50);
    // A tassel hanging below.
    colour += tint * 0.40 * HOLO_Thin(abs(w.q.x), 0.0065 * S, w.px) * step(w.q.y, low.y - deep) * step(low.y - (0.17 * S), w.q.y);
    return float4(colour, max(body * 0.26, band * 0.45));
}

// A double helix: two strands of light winding round an upright axis, one cyan and one
// magenta, beaded with points and joined by faint rungs, the whole turning slowly to and fro.
// It is worked out in one loop, a step of both strands at a time.
float4 HOLO_Helix(HoloView w, float clock, float scan)
{
    const float tall = 0.80;
    const float r = 0.11;
    float turn = (Ease(clock) * 0.8) + 0.3;
    // Each strand's light, the brightest of its beads and lines at the pixel rather than their
    // sum, so where the strands cross in view they do not pile up into a glare.
    float cyan = 0.0;
    float magenta = 0.0;
    float rungs = 0.0;
    float3 last_p = float3(0.0, 0.0, 0.0);
    float3 last_m = float3(0.0, 0.0, 0.0);
    [loop]
    for (int k = 0; k < 21; k++)
    {
        float y = ((k / 20.0) - 0.5) * tall;
        float a = (k * 0.60) + turn;
        float3 p = HOLO_Place(w, float3(cos(a) * r, y, sin(a) * r));
        float3 m = HOLO_Place(w, float3(-cos(a) * r, y, -sin(a) * r));
        float dp = length(w.q - p.xy);
        float dm = length(w.q - m.xy);
        float size = 0.010;
        float near_p = lerp(1.0, 0.35, smoothstep(-r, r, p.z));
        float near_m = lerp(1.0, 0.35, smoothstep(-r, r, m.z));
        cyan = max(cyan, near_p * ((saturate(0.5 + ((size - dp) / w.px)) * 0.55) + (0.10 * exp(-dp / (size * 2.0)))));
        magenta = max(magenta, near_m * ((saturate(0.5 + ((size - dm) / w.px)) * 0.55) + (0.10 * exp(-dm / (size * 2.0)))));
        // The strands run between the points; every other step a rung crosses between them.
        if (k > 0)
        {
            cyan = max(cyan, HOLO_Edge(w, last_p, p, 0.0055, r) * 0.40);
            magenta = max(magenta, HOLO_Edge(w, last_m, m, 0.0055, r) * 0.40);
        }
        rungs = max(rungs, HOLO_Edge(w, p, m, 0.0035, r) * 0.20 * (k & 1));
        last_p = p;
        last_m = m;
    }
    float3 colour = (HOLO_CYAN * cyan) + (HOLO_MAGENTA * magenta) + (HOLO_TEAL * rungs);
    return float4(colour * scan, 0.0);
}

// ---------------------------------------------------------------------------------------------
// The ramen shop's landmark, the fifth hologram: on the name board of Menya Yugemaru (low on the
// face of block 1105), a giant bowl of ramen, a solid thing lit by the street, and over it the
// shop's mascot as a hologram, a round-faced cat chef in a knotted headband, slurping up a noodle
// that hangs down into the bowl, before the floors above. The head turns slowly to and
// fro, bobs and blinks, the noodle swings and the steam sways; all of it reads the same with the
// clock running either way.
//
// The bowl is worked out exactly from the eye: an ellipsoid cut at its rim, the rim's plane and
// the broth's, and the seaweed and toppings standing in the broth, each pair in a plane leaning
// back toward the street. It is tipped toward the street, as a sign is, so that from the street
// below the broth shows; the board it sits on hides its foot. The head is an ellipsoid of light like the lantern, its face
// drawn on it so it turns with it; the ears, whiskers and the headband's tails are lines and
// faces placed in the plane across the view, as the crane's are.

// The bowl's rim's centre, horizontal distance and height (at the hologram's bearing), and how
// far it is tipped toward the street, in radians: the broth is seen at about 17 degrees, as a
// diner sees a bowl across the counter.
static const float3 HOLO_BOWL = float3(2.0, 0.61, 0.62);
// Its radius at the rim, and its depth.
static const float2 HOLO_BOWL_SIZE = float2(0.33, 0.27);
// The cat's head: its centre's horizontal distance and height, and its radii across and up.
static const float4 HOLO_CAT = float4(2.10, 1.16, 0.32, 0.27);
// The broth's surface, below the rim, in the bowl's frame.
static const float HOLO_BROTH = -0.045;
// The cat's fills, a deeper blue than its cyan lines.
static const float3 HOLO_BLUE = float3(0.20, 0.42, 0.95);

// How much of a pixel a shape on a plane covers, from how far outside it the point is (`d`) and
// the way out of it (`g`, a unit vector, across and along the view): a screen pixel reaches `px`
// across the plane and `px / slope` along it, `slope` being how steeply the ray meets it.
float HOLO_Flat(float d, float2 g, float px, float slope)
{
    return saturate(0.5 - (d / (px * (abs(g.x) + (abs(g.y) / slope)) + 1e-6)));
}

// Where the ray from `o` along `d` (in the bowl's frame) meets a plane through `c` that leans
// back from lying on the broth by `lean` (radians, about the axis across the view), so that it
// faces the street: the point in the plane from `c`, across and up its slope; in .z how far
// along the ray, and in .w how steeply the ray meets the plane.
float4 HOLO_Lean(float3 o, float3 d, float3 c, float lean)
{
    float3 normal = float3(0.0, cos(lean), -sin(lean));
    float t = dot(c - o, normal) / dot(d, normal);
    float3 at = o + (d * t) - c;
    return float4(at.x, dot(at, float3(0.0, sin(lean), cos(lean))), t, max(abs(dot(d, normal)), 0.05));
}

// How much of a pixel an oval `r` across at `m` in such a plane covers (`q` from HOLO_Lean, `px`
// a screen pixel there), and in .yz the point within it, the oval being the unit circle.
float3 HOLO_Oval(float4 q, float2 m, float2 r, float px)
{
    float2 a = q.xy - m;
    return float3(HOLO_Flat((length(a / r) - 1.0) * min(r.x, r.y), normalize((a / (r * r)) + 1e-6), px, q.w), a / r);
}

// How much of a point found by HOLO_Lean in a plane through `c` shows: not under the broth, and
// either over the rim or in front of the bowl's inside (`t_in` along the ray), seen through its
// mouth. `px` is a screen pixel there.
float HOLO_Above(float4 q, float3 c, float lean, float mouth, float t_in, float px)
{
    float y = c.y + (q.y * sin(lean));
    return saturate(0.5 + ((y - HOLO_BROTH) / px)) * (((y > 0.0) || ((mouth > 0.5) && (q.z < t_in))) ? 1.0 : 0.0);
}

// The broth at `p` (across, and back away from the eye), `px` a screen pixel across the broth
// there and `slope` how steeply the ray meets it: golden, with a heap of noodles in the middle
// and spring onion strewn over it; `glint` is the hologram's reflection in it.
float3 HOLO_Broth(float2 p, float px, float slope, float glint)
{
    float r = length(p);
    float3 colour = float3(0.46, 0.27, 0.10) * (0.70 + (0.30 * saturate(1.0 - (r / 0.31))));
    colour += float3(0.30, 0.55, 0.70) * glint;
    // The noodles, wavy strands running across at a slant; under four pixels apart they blend
    // to their average.
    float heap = r - 0.215 - (0.016 * sin(atan2(p.y, p.x) * 5.0));
    float2 s = float2(p.x + p.y, p.y - p.x) * 0.7071;
    float strands = abs(frac((s.y / 0.038) + (0.28 * sin(s.x * 34.0))) - 0.5);
    float sharp = saturate((((0.038 * slope) / px) - 3.0) / 2.0);
    float strand = lerp(0.60, smoothstep(0.42, 0.14, strands), sharp);
    colour = lerp(colour, lerp(float3(0.38, 0.25, 0.09), float3(0.74, 0.60, 0.28), strand), Fill(heap, 2.0 * px));
    // Spring onion: small green rings, flecks once too small to show as rings.
    float2 cell = floor(p / 0.036);
    float pick = Hash2(cell);
    float2 spot = (cell + 0.25 + (0.5 * float2(pick, frac(pick * 7.31)))) * 0.036;
    float ring = abs(length(p - spot) - 0.0085);
    float fine = saturate((((0.017 * slope) / px) - 2.0) / 2.0);
    float onion = lerp(0.6 * Fill(length(p - spot) - 0.010, px), Fill(ring - 0.0030, px), fine) * step(frac(pick * 13.7), 0.55) * step(length(spot), 0.22);
    return lerp(colour, float3(0.32, 0.60, 0.16), onion);
}

// The bowl of ramen, seen along `d` from `o`, both in the bowl's own frame: x across to the right,
// y up out of the bowl, z back away from the eye, the rim's centre at the origin. Returns its
// colour and how much of the pixel it covers.
float4 HOLO_Bowl(float3 o, float3 d, float pixel)
{
    const float R = HOLO_BOWL_SIZE.x;
    const float H = HOLO_BOWL_SIZE.y;
    const float lip = 0.014;
    // Its light, as directions in its frame: the hologram above and behind it, cool; warm
    // floodlights along the board's top in front of it, a little to the right; and the street's
    // violet haze from below.
    float2 rise = float2(HOLO_CAT.y - HOLO_BOWL.y, HOLO_CAT.x - HOLO_BOWL.x);
    float3 holo = normalize(float3(0.0, (rise.x * cos(HOLO_BOWL.z)) - (rise.y * sin(HOLO_BOWL.z)), (rise.x * sin(HOLO_BOWL.z)) + (rise.y * cos(HOLO_BOWL.z))));
    const float3 flood = float3(0.24, 0.0, -0.97);
    const float3 warm = float3(0.95, 0.80, 0.64);
    float3 sky = float3(0.0, cos(HOLO_BOWL.z), sin(HOLO_BOWL.z));

    // The outside: an ellipsoid, met as a sphere once its depth is stretched to its radius. Only
    // its lower half is the bowl.
    float3 squash = float3(1.0, R / H, 1.0);
    float3 so = o * squash;
    float3 sd = d * squash;
    float a2 = dot(sd, sd);
    float b2 = dot(so, sd);
    float c2 = dot(so, so) - (R * R);
    float root = sqrt(max((b2 * b2) - (a2 * c2), 0.0));
    float t0 = (-b2 - root) / a2;
    float t1 = (-b2 + root) / a2;
    float px = pixel * length(o);
    float miss = sqrt(max(c2 + (R * R) - ((b2 * b2) / a2), 0.0));
    float3 at = o + (d * t0);
    float outside = saturate(0.5 + ((R - miss) / (1.3 * px))) * saturate(0.5 - (at.y / px));
    // The rim's plane: within the rim the ray goes into the bowl.
    float slope = max(-d.y, 0.05);
    float tp = -o.y / d.y;
    float2 top = o.xz + (d.xz * tp);
    float rt = length(top);
    float2 g = top / max(rt, 1e-5);
    float mouth = HOLO_Flat(rt - R, g, pixel * tp, slope);
    float lipped = 1.0 - HOLO_Flat(rt - (R - lip), g, pixel * tp, slope);

    float cover = max(mouth, outside);
    float3 colour = float3(0.0, 0.0, 0.0);
    [branch]
    if (outside > 0.0)
    {
        // The outside's glaze: vermilion, darker toward the foot, under a cream band round the rim
        // with a red wave running round it and a gold line below, and the shop's crest (a ring with
        // three wisps of steam in it, "the steam-round") on five sides.
        float3 nw = normalize(at * float3(1.0 / (R * R), 1.0 / (H * H), 1.0 / (R * R)));
        float v = saturate(-at.y / H);
        float around = atan2(at.x, -at.z);
        float fw = (pixel * t0) / max(dot(nw, -d), 0.3);
        float3 cream = float3(0.80, 0.74, 0.62);
        float3 red = float3(0.62, 0.09, 0.07);
        float below = (v - 0.19) * H;
        float3 glaze = lerp(cream, lerp(red, float3(0.34, 0.04, 0.04), v), saturate(0.5 + (below / fw)));
        glaze = lerp(glaze, float3(0.78, 0.56, 0.20), HOLO_Thin(below - 0.006, 0.004, fw));
        float wave = ((v - 0.095) * H) - (0.009 * sin(around * R * TAU / 0.06));
        glaze = lerp(glaze, red, HOLO_Thin(wave, 0.0055, fw) * step(v, 0.19));
        float sector = TAU / 5.0;
        float2 cc = float2((around - (round(around / sector) * sector)) * R * 0.88, (0.40 - v) * H * 1.4);
        float crest = HOLO_Thin(length(cc) - 0.050, 0.008, fw);
        float wx = cc.x - (round(cc.x / 0.021) * 0.021);
        float wisps = HOLO_Thin(wx - (0.004 * sin(cc.y * 130.0)), 0.006, fw) * step(abs(cc.x), 0.031) * step(abs(cc.y), 0.029 - (0.25 * abs(cc.x)));
        glaze = lerp(glaze, cream, max(crest, wisps) * step(0.22, v));
        // Lit by the floodlights, the hologram above and the haze below; the glaze mirrors the
        // hologram as a soft cyan sheen, the floodlights as a bright spot and the city round its edge.
        float3 light = (warm * (0.10 + (0.62 * saturate(dot(nw, flood))))) + (HOLO_CYAN * 0.18 * saturate(dot(nw, holo))) + (HAZE * 0.35 * saturate(-dot(nw, sky)));
        float3 wall = glaze * light;
        float3 rr = reflect(d, nw);
        float fresnel = 0.04 + (0.50 * pow(1.0 - saturate(dot(nw, -d)), 4.0));
        wall += HOLO_CYAN * 0.30 * pow(saturate(dot(rr, holo)), 16.0);
        wall += warm * 0.40 * pow(saturate(dot(rr, flood)), 80.0);
        wall += lerp(HAZE * 0.55, float3(0.10, 0.16, 0.30), saturate(0.5 + (2.0 * dot(rr, sky)))) * fresnel;
        colour = wall;
    }
    // Where the ray goes in at the mouth, or passes over the rim, what is inside.
    [branch]
    if ((mouth > 0.0) || (outside < 0.999))
    {
        // Inside: the broth, or above it the far side of the bowl's glazed inside.
        float tb = (HOLO_BROTH - o.y) / d.y;
        float2 p = o.xz + (d.xz * tb);
        float rb = R * sqrt(1.0 - ((HOLO_BROTH / H) * (HOLO_BROTH / H)));
        float brothy = HOLO_Flat(length(p) - rb, normalize(p + 1e-6), pixel * tb, slope);
        float3 wi = o + (d * t1);
        float down = saturate(wi.y / HOLO_BROTH);
        float3 inner = (float3(0.62, 0.57, 0.50) * (0.40 + (0.16 * down))) + (float3(0.30, 0.15, 0.04) * down * down);
        float glint = 0.40 * pow(saturate(dot(float3(d.x, -d.y, d.z), holo)), 24.0);
        float3 within = lerp(inner, HOLO_Broth(p, pixel * tb, slope, glint), brothy);
        within = lerp(within, (float3(0.64, 0.59, 0.52) * 0.82) + (HOLO_CYAN * 0.06), lipped);
        colour = lerp(colour, within, saturate(mouth / max(cover, 0.001)));

        // What stands in the broth, back to front, each in a plane leaning back so it faces the
        // street: two sheets of seaweed against the back of the bowl, their tops over the rim; two
        // slices of roast pork; two of fishcake; two halves of a soft-boiled egg.
        float t_in = (brothy > 0.5) ? tb : t1;
        float3 c = float3(-0.08, HOLO_BROTH, 0.20);
        float4 q = HOLO_Lean(o, d, c, 1.22);
        float pq = pixel * q.z;
        float shows = HOLO_Above(q, c, 1.22, mouth, t_in, pq);
        float2 a = q.xy - float2(-0.06, 0.0);
        a = float2((a.x * 0.989) - (a.y * 0.149), (a.x * 0.149) + (a.y * 0.989));
        float sheet1 = BoxCover(a, float4(-0.065, 0.065, -0.05, 0.21), float2(pq, pq / q.w));
        float2 b = q.xy - float2(0.05, 0.0);
        b = float2((b.x * 0.993) + (b.y * 0.120), (b.y * 0.993) - (b.x * 0.120));
        float sheet2 = BoxCover(b, float4(-0.058, 0.058, -0.05, 0.185), float2(pq, pq / q.w));
        float3 nori = lerp(float3(0.030, 0.062, 0.048), float3(0.075, 0.13, 0.095), smoothstep(0.08, 0.17, a.y)) + (HOLO_CYAN * 0.12 * smoothstep(0.17, 0.21, a.y));
        colour = lerp(colour, nori, sheet1 * shows);
        nori = lerp(float3(0.040, 0.080, 0.058), float3(0.09, 0.15, 0.11), smoothstep(0.07, 0.16, b.y)) + (HOLO_CYAN * 0.12 * smoothstep(0.15, 0.185, b.y));
        colour = lerp(colour, nori, sheet2 * shows);
        cover = max(cover, max(sheet1, sheet2) * shows);
        // Then two slices of roast pork, pink, with a pale ring of fat and a seared rim; two
        // slices of fishcake, white with a pink swirl; two halves of an egg, a jammy orange yolk in
        // the white. Each pair leans in a plane of its own.
        [loop]
        for (int k = 0; k < 6; k++)
        {
            int kind = (k < 2) ? 0 : ((k < 4) ? 1 : 2);
            bool first = (k == 0) || (k == 2) || (k == 4);
            float lean = (kind == 0) ? 0.95 : ((kind == 1) ? 0.62 : 0.50);
            c = float3(0.0, HOLO_BROTH + ((kind == 1) ? 0.004 : 0.0), (kind == 0) ? 0.13 : ((kind == 1) ? 0.005 : -0.12));
            float2 m = (kind == 0) ? (first ? float2(0.085, 0.065) : float2(0.205, 0.035))
                     : ((kind == 1) ? (first ? float2(-0.205, 0.035) : float2(-0.130, -0.010)) : (first ? float2(0.030, 0.012) : float2(0.160, 0.022)));
            float2 r = (kind == 0) ? (first ? float2(0.092, 0.092) : float2(0.080, 0.080))
                     : ((kind == 1) ? (first ? float2(0.056, 0.056) : float2(0.052, 0.052)) : (first ? float2(0.074, 0.054) : float2(0.068, 0.050)));
            q = HOLO_Lean(o, d, c, lean);
            pq = pixel * q.z;
            float3 s = HOLO_Oval(q, m, r, pq);
            float on = s.x * HOLO_Above(q, c, lean, mouth, t_in, pq);
            float rr = length(s.yz);
            float sharp = saturate(((0.025 / pq) - 2.0) / 2.0);
            // Each is its ground colour with a second colour where its pattern is (the pork's ring
            // of fat, the fishcake's swirl, the egg's yolk), and a third: the pork's seared rim,
            // the yolk's jammy middle.
            float swirl = abs(frac((rr * 2.6) - (atan2(s.z, s.y) / TAU)) - 0.5);
            float yolk = length(s.yz - float2(0.04, 0.03));
            float pattern = (kind == 0) ? smoothstep(0.58, 0.64, rr) : ((kind == 1) ? (lerp(0.3, smoothstep(0.22, 0.10, swirl), sharp) * step(rr, 0.82)) : saturate(0.5 + ((0.52 - yolk) * 0.05 / pq)));
            float3 ground = (kind == 0) ? lerp(float3(0.64, 0.40, 0.32), float3(0.52, 0.29, 0.22), rr) : ((kind == 1) ? float3(0.80, 0.78, 0.78) : float3(0.82, 0.80, 0.74));
            float3 food = lerp(ground, (kind == 0) ? float3(0.76, 0.62, 0.52) : ((kind == 1) ? float3(0.84, 0.30, 0.52) : float3(0.88, 0.50, 0.10)), pattern);
            float third = (kind == 0) ? smoothstep(0.74, 0.84, rr) : ((kind == 2) ? saturate(0.5 + ((0.28 - yolk) * 0.05 / pq)) : 0.0);
            food = lerp(food, (kind == 0) ? float3(0.32, 0.14, 0.07) : float3(0.76, 0.32, 0.05), third);
            colour = lerp(colour, food, on);
            cover = (kind == 0) ? max(cover, on) : cover;
        }
    }
    return float4(colour, cover);
}

// A point of the cat's head, from its own frame (x to the right as seen, y up, z out of its
// face) into the world's, the head nodding down by `pose.y` and then turned by `pose.x`; and back.
float3 HOLO_Pose(float3 p, float2 pose)
{
    float c = cos(pose.y);
    float s = sin(pose.y);
    return HOLO_Turn(float3(p.x, (c * p.y) - (s * p.z), (s * p.y) + (c * p.z)), pose.x);
}

float3 HOLO_Unpose(float3 p, float2 pose)
{
    float3 q = HOLO_Turn(p, -pose.x);
    float c = cos(pose.y);
    float s = sin(pose.y);
    return float3(q.x, (c * q.y) + (s * q.z), (c * q.z) - (s * q.y));
}

// The cat chef's head, seen in `w` (slipped while it glitches; `ray` the view ray to match),
// turned by `pose.x` and nodding down by `pose.y` (see HOLO_Pose). Its face is drawn for a head
// 0.26 across and scaled to its size. Returns its light, premultiplied, and how much it hides.
float4 HOLO_Cat(HoloView w, float3 ray, float clock, float2 pose)
{
    const float r = HOLO_CAT.z;
    const float tall = HOLO_CAT.w;
    const float S = HOLO_CAT.z / 0.26;
    float3 radii = float3(r, tall, r);
    float3 nn = ray / radii;
    float3 vv = w.v / radii;
    float a2 = dot(nn, nn);
    float b2 = dot(nn, vv);
    float c2 = dot(vv, vv) - 1.0;
    float disc = (b2 * b2) - (a2 * c2);
    // How far inside its outline the ray passes, about in world units: a soft edge, and a bright
    // line just inside it.
    float edge = (1.0 - sqrt(max(c2 + 1.0 - ((b2 * b2) / a2), 0.0))) * tall;
    float body = saturate(0.5 + (edge / w.px));
    float lines = HOLO_Thin(edge - (0.004 * S), 0.006 * S, w.px);
    float fill = 0.0;
    float pale = 0.0;
    float cloth = 0.0;
    float blush = 0.0;
    [branch]
    if (disc > 0.0)
    {
        float root = sqrt(disc);
        // The face, on the near side, in its own frame (x to the right as seen, y up, z out of
        // it), laid flat: across and up from the middle of the face.
        float t = (b2 - root) / a2;
        float3 p = (ray * t) - w.v;
        float3 u = normalize(HOLO_Unpose(p, pose) / radii);
        float facing = abs(dot(ray, normalize(p / (radii * radii))));
        float fp = (((w.px * t) / w.d) / max(facing, 0.3)) / S;
        float lat = asin(clamp(u.y, -1.0, 1.0));
        float2 f = float2(atan2(u.x, u.z) * r * cos(lat), lat * tall) / S;
        float2 mirror = float2(abs(f.x), f.y);
        // A shell of light, lighter toward the top and toward its edge, where it is seen edge-on,
        // and a paler muzzle.
        fill += 0.40 + (0.12 * u.y) + (0.30 * pow(saturate(1.0 - facing), 2.5));
        fill += 0.16 * Fill((length((f - float2(0.0, -0.068)) / float2(0.080, 0.052)) - 1.0) * 0.052, fp);
        // Big round eyes, looking down at the noodle, that blink now and then.
        float beat = frac(Ease(clock) * 3.0);
        float open = 1.0 - (0.92 * smoothstep(0.76, 0.79, beat) * (1.0 - smoothstep(0.84, 0.87, beat)));
        float2 e = mirror - float2(0.103, 0.016);
        float eye = (length(e / float2(0.043, (0.052 * open) + 0.003)) - 1.0) * 0.043;
        lines += HOLO_Thin(eye, 0.0065, fp);
        float pupil = Fill(length((e - float2(-0.007, -0.010)) / float2(1.0, open)) - 0.025, fp);
        fill += (0.42 * Fill(eye, fp)) - (0.40 * pupil * Fill(eye, fp));
        pale += (Fill(length(e - float2(0.008, 0.020)) - 0.010, fp) + (0.7 * Fill(length(e - float2(-0.016, -0.020)) - 0.005, fp))) * step(0.5, open);
        // A small nose, the muzzle's two curves under it, and a little round mouth, slurping.
        float2 k = f - float2(0.0, -0.040);
        fill += 0.50 * Fill(max((abs(k.x) * 0.866) - (k.y * 0.5), k.y) - 0.010, fp);
        lines += HOLO_Thin(length(mirror - float2(0.034, -0.066)) - 0.034, 0.0060, fp) * step(f.y, -0.064);
        float mouth = length(f - float2(0.0, -0.106)) - 0.017;
        lines += HOLO_Thin(mouth, 0.0065, fp);
        fill -= 0.12 * Fill(mouth, fp);
        blush = Fill((length((mirror - float2(0.152, -0.046)) / float2(0.034, 0.017)) - 1.0) * 0.017, fp);
        // Three tabby stripes on the brow.
        float stripe = f.x - (round(f.x / 0.036) * 0.036);
        lines += HOLO_Thin(stripe, 0.0060, fp) * step(abs(f.x), 0.05) * step(0.58, lat) * step(lat, 0.78);
        // The headband, tied a little aslant, with the shop's crest on its front: a ring with
        // three wisps of steam in it.
        float band = lat - (0.10 * u.x);
        lines += HOLO_Thin((band - 0.29) * tall / S, 0.0065, fp) + HOLO_Thin((band - 0.50) * tall / S, 0.0065, fp);
        cloth += Fill((abs(band - 0.395) - 0.105) * tall / S, fp);
        float2 c = f - float2(0.0, 0.090);
        float crest = length(c) - 0.034;
        lines += HOLO_Thin(crest, 0.0055, fp);
        fill += 0.20 * Fill(crest, fp);
        float wx = c.x - (round(c.x / 0.014) * 0.014);
        lines += 0.8 * HOLO_Thin(wx - (0.003 * sin(c.y * 200.0)), 0.0048, fp) * step(abs(c.x), 0.021) * step(abs(c.y), 0.020);
    }
    // The ears and the whiskers, placed in the plane across the view so they turn with the head, by the head's own axes as they show there (the head is far
    // enough away that its depth barely changes how big they look).
    float3 ax = HOLO_Pose(float3(S, 0.0, 0.0), pose);
    float3 ay = HOLO_Pose(float3(0.0, S, 0.0), pose);
    float3 az = HOLO_Pose(float3(0.0, 0.0, S), pose);
    float3x3 place = float3x3(dot(ax, w.side), dot(ax, w.lift), 0.0, dot(ay, w.side), dot(ay, w.lift), 0.0, dot(az, w.side), dot(az, w.lift), 0.0);
    float ears = 0.0;
    [branch]
    if (w.q.y > 0.02)
    {
        [loop]
        for (int s = 0; s < 2; s++)
        {
            float3 m = float3((s == 0) ? -1.0 : 1.0, 1.0, 1.0);
            float3 a = mul(float3(0.220, 0.100, 0.030) * m, place);
            float3 b = mul(float3(0.065, 0.200, 0.050) * m, place);
            float3 tip = mul(float3(0.212, 0.305, 0.030) * m, place);
            lines += HOLO_Edge(w, a, tip, 0.0065 * S, r) + HOLO_Edge(w, tip, b, 0.0065 * S, r);
            float outer = HOLO_Face(w, a, b, tip);
            fill += 0.24 * outer;
            ears = max(ears, outer);
        }
    }
    [branch]
    if ((w.q.y < 0.10) && (w.q.y > -0.22))
    {
        [loop]
        for (int j = 0; j < 6; j++)
        {
            float3 m = float3((j < 3) ? -1.0 : 1.0, 1.0, 1.0);
            float k = (j < 3) ? (j - 1.0) : (j - 4.0);
            float3 from = mul(float3(0.090, -0.060 + (0.016 * k), 0.228) * m, place);
            float3 to = mul(float3(0.315, -0.050 + (0.048 * k), 0.170) * m, place);
            lines += 0.6 * HOLO_Edge(w, from, to, 0.0042 * S, r);
        }
    }
    float3 colour = (HOLO_CYAN * 0.66 * saturate(lines)) + (HOLO_BLUE * 0.80 * saturate(fill)) + (HOLO_PALE * ((0.75 * saturate(pale)) + (0.32 * saturate(cloth)))) + (HOLO_PINK * 0.22 * blush);
    return float4(colour, max(body * 0.58, ears * 0.25));
}

// The noodle the cat is slurping: a wavy strand from its mouth `top` down into the broth at `end`
// (both placed in the plane across the view), swinging to and fro, with a fainter twin beside it
// where it twists. Returns its light.
float HOLO_Noodle(float2 q, float2 top, float2 end, float px, float clock)
{
    float span = top.y - end.y;
    float s = saturate((top.y - q.y) / span);
    float swing = 0.045 * sin((Ease(clock) * TAU * 1.5) + 0.4);
    float x = lerp(top.x, end.x, s) + (swing * sin(PI * s)) + (0.0055 * sin(s * 34.0));
    float lean = ((end.x - top.x) + (swing * PI * cos(PI * s)) + (0.187 * cos(s * 34.0))) / span;
    float off = abs(q.x - x) / sqrt(1.0 + (lean * lean));
    // Two strands twisting round each other: a pale core, and a second just off it.
    float twin = abs(off - (0.006 * abs(sin(s * 17.0))));
    float light = HOLO_Thin(off, 0.0075, px) + (0.6 * HOLO_Thin(twin, 0.0055, px)) + (0.10 * exp(-off / 0.008));
    return light * step(end.y, q.y) * step(q.y, top.y + 0.004);
}

// Steam off the broth in three soft wisps that sway and swell and fade in place, from `from`,
// where the broth's middle shows in the plane across the view. Returns how thick it is.
float HOLO_Steam(float2 q, float2 from, float clock)
{
    float sway = Ease(clock) * TAU;
    float2 s = q - from;
    float y = s.y - 0.01;
    float rise = smoothstep(0.0, 0.06, y) * (1.0 - smoothstep(0.12, 0.34, y));
    // The wisps, 0.075 apart, wavering as they rise: the point's place among them, and which.
    float x = (s.x / 0.075) + 0.5 - ((0.24 + (0.67 * y)) * sin((y * 16.0) + sway + (round(s.x / 0.075) * 2.1)));
    float a = (frac(x) - 0.5) * 0.075 / (0.016 + (0.050 * saturate(y / 0.3)));
    float swell = 0.75 + (0.25 * sin((sway * 2.0) + (round(s.x / 0.075) * 1.7)));
    return exp(-(a * a)) * swell * rise * step(abs(s.x), 0.12);
}

// The ramen landmark as the eye sees it along `n` from `eye` (below the street for its
// reflection): the head, in `ray`, slipped while it glitches, and bobbed by `bob`; the bowl,
// which stands still and does not glitch; the noodle; and the steam over all. `scan` is the
// hologram's level lines. Returns its colour, premultiplied, and how much it hides.
float4 HOLO_Ramen(float3 n, float3 ray, float eye, float pixel, float clock, float bob, float scan)
{
    float bearing = HOLO_PLACES[4].x;
    float3 fwd = float3(cos(bearing), 0.0, sin(bearing));
    float3 side = float3(-fwd.z, 0.0, fwd.x);
    // The bowl's frame: up out of the bowl, tipped toward the eye, and back away from it.
    float3 up_ = float3(-fwd.x * sin(HOLO_BOWL.z), cos(HOLO_BOWL.z), -fwd.z * sin(HOLO_BOWL.z));
    float3 away = float3(fwd.x * cos(HOLO_BOWL.z), sin(HOLO_BOWL.z), fwd.z * cos(HOLO_BOWL.z));
    float3 bowl_at = float3(fwd.x * HOLO_BOWL.x, HOLO_BOWL.y, fwd.z * HOLO_BOWL.x);
    float3 head_at = float3(fwd.x * HOLO_CAT.x, HOLO_CAT.y + bob, fwd.z * HOLO_CAT.x);
    HoloView w = HOLO_View(ray, head_at, eye, pixel);
    // It faces the eye halfway through its turn, looking down at the bowl and nodding a little as
    // it slurps.
    float2 pose = float2(bearing + (0.5 * PI) + ((Ease(clock) - 0.5) * 0.9), 0.34 + (0.05 * sin((Ease(clock) * TAU * 2.0) + 0.5)));
    // Where the broth's middle shows in the head's plane: the noodle ends there and the steam
    // rises from it.
    float2 broth = HOLO_Place(w, bowl_at + (up_ * HOLO_BROTH) - head_at).xy;
    float3 colour = float3(0.0, 0.0, 0.0);
    float alpha = 0.0;
    [branch]
    if (length(w.q) < 0.62)
    {
        float4 head = HOLO_Cat(w, ray, clock, pose);
        colour = head.rgb * scan;
        alpha = head.a;
    }
    // The bowl, in front of the head.
    float3 from = float3(0.0, eye, 0.0) - bowl_at;
    float3 o = float3(dot(from, side), dot(from, up_), dot(from, away));
    float3 d = float3(dot(n, side), dot(n, up_), dot(n, away));
    float3 close = o - (d * dot(o, d));
    [branch]
    if (dot(close, close) < 0.40 * 0.40)
    {
        float4 bowl = HOLO_Bowl(o, d, pixel);
        colour = lerp(colour, bowl.rgb, bowl.a);
        alpha = lerp(alpha, 1.0, bowl.a);
    }
    // The noodle, hanging in front of the bowl's back into the broth.
    [branch]
    if ((abs(w.q.x - broth.x) < 0.14) && (w.q.y > broth.y) && (w.q.y < -0.05))
    {
        float2 mouth = HOLO_Place(w, HOLO_Pose(float3(0.0, -0.102, 0.233) * (HOLO_CAT.z / 0.26), pose)).xy;
        colour += HOLO_PALE * 0.55 * scan * HOLO_Noodle(w.q, mouth, broth, w.px, clock);
    }
    // Steam, faintly warm low down where the broth lights it.
    [branch]
    if ((abs(w.q.x - broth.x) < 0.25) && (w.q.y > broth.y) && (w.q.y < broth.y + 0.36))
    {
        float steam = HOLO_Steam(w.q, broth, clock);
        colour += lerp(float3(0.62, 0.48, 0.40), float3(0.50, 0.50, 0.60), saturate((w.q.y - broth.y) / 0.3)) * 0.55 * steam;
        alpha = lerp(alpha, 1.0, 0.15 * saturate(steam));
    }
    return float4(colour, alpha);
}

// The holograms as the eye sees them in direction `n`. Returns their light, premultiplied, and
// how much they hide what is behind; `dist` is how far away (level) the one in view is, or a
// large number where none is, and `light` the faint glow round it. Below the horizon they are
// seen again in the wet street, blurred and dim like the buildings' reflections.
float4 HOLO_Layer(float3 n, float phi, float e, float pixel, float clock, out float dist, out float3 light)
{
    dist = 1.0e4;
    light = float3(0.0, 0.0, 0.0);
    float4 result = float4(0.0, 0.0, 0.0, 0.0);
    // The street reflects the ray up again, as if from an eye as far below it as the real one
    // is above.
    float mirrored = step(n.y, 0.0);
    float eye = lerp(EYE, -EYE, mirrored);
    n.y = abs(n.y);
    float shine = lerp(1.0, 0.10 + (0.42 * exp(e / 0.10)), mirrored);
    pixel *= lerp(1.0, 4.0, mirrored);

    // Which one the ray passes near, if any: round the hologram itself, or up the narrow column
    // of its projector's beam. Nothing is worked out elsewhere, and they never overlap.
    int which = -1;
    bool body = false;
    float level = max(length(n.xz), 1e-4);
    float2 flat = n.xz / level;
    float slope = n.y / level;
    [loop]
    for (int k = 0; k < 5; k++)
    {
        float4 h = HOLO_PLACES[k];
        float4 cone = HOLO_BEAMS[k];
        float2 at = float2(cos(h.x), sin(h.x)) * h.y;
        float3 v = float3(at.x, h.z - eye, at.y);
        float along = dot(n, v);
        bool near_body = (along > 0.0) && ((dot(v, v) - (along * along)) < (cone.w * cone.w));
        // The beam: within its width of the projector's upright, in plan, and between the lens
        // and the hologram in slope.
        bool near_beam = (dot(flat, at) > 0.0) && (abs((flat.x * at.y) - (flat.y * at.x)) < cone.z + 0.03)
            && (slope * h.y > h.w + cone.x - 0.03 - eye) && (slope * h.y < h.z - eye);
        if (near_body || near_beam)
        {
            which = k;
            body = near_body;
        }
    }
    [branch]
    if (which >= 0)
    {
        float4 h = HOLO_PLACES[which];
        float4 cone = HOLO_BEAMS[which];
        float size = HOLO_SIZES[which].x;
        float3 tint = ((which == 0) || (which == 4)) ? HOLO_CYAN : ((which == 2) ? HOLO_PINK : HOLO_TEAL);
        // Each bobs gently up and down, out of step with the others.
        float bob = 0.016 * sin((Ease(clock) * TAU) + (which * 1.9));
        float3 centre = float3(cos(h.x) * h.y, h.z + bob, sin(h.x) * h.y);
        HoloView still = HOLO_View(n, centre, eye, pixel);
        float4 c = float4(0.0, 0.0, 0.0, 0.0);
        float stutter = 1.0;
        [branch]
        if (body)
        {
            // The glitch: a slice slips sideways, and the ray is moved with it.
            float2 glitch = HOLO_Glitch(still.q.y / 0.3, clock, HOLO_SIZES[which].z, (which * 3.0) + 1.0);
            float slip = glitch.x * 0.3;
            stutter = glitch.y;
            HoloView w = still;
            w.q.x += slip;
            float3 ray = normalize(n - (w.side * (slip / w.d)));
            float scan = HOLO_Scan(w.q.y, 0.0045 * w.d, w.px, clock) * stutter;
            [branch]
            if (which == 0)
            {
                c = HOLO_Globe(w, still, ray, clock, -bob, h.w + cone.x - h.z - bob, scan);
            }
            else if (which == 1)
            {
                c = HOLO_Crane(w, clock, scan);
            }
            else if (which == 2)
            {
                c = HOLO_Lantern(w, ray, clock, scan);
            }
            else if (which == 3)
            {
                c = HOLO_Helix(w, clock, scan);
            }
            else
            {
                c = HOLO_Ramen(n, ray, eye, pixel, clock, bob, scan);
            }
        }
        // The projector stands still on its roof; it does not glitch. The ramen shop's
        // hologram has none.
        [branch]
        if (which < 4)
        {
            float3 beam;
            float foot = h.w - h.z - bob;
            float4 mast = HOLO_Projector(still, foot, foot + cone.x, cone.y, cone.z, (which == 0) ? 1.3 : 1.0, Ease(clock) * 1.2, tint, beam);
            c.rgb = lerp(c.rgb + beam, mast.rgb, mast.a);
            c.a = max(c.a, mast.a);
        }
        // Where lines cross, front over back, the light is held under the city's neon cap.
        c.rgb = min(c.rgb, 0.85);
        // The building it stands on hides the foot of the projector, below the railing round its
        // roof. In the ring loop that building is drawn in front and hides it anyway; this keeps
        // the foot hidden through the gaps in the railing and in the rippled street reflection.
        // The ramen shop's bowl sits on its name board, so the board's top cuts it off.
        float host = HOLO_SIZES[which].y;
        float wall = (host * slope) + eye;
        float shown = saturate(0.5 - ((h.w + 0.0135 - wall) / (pixel * host * (1.0 + (slope * slope)))));
        result = float4(c.rgb * shine, c.a * lerp(1.0, 0.5, mirrored)) * shown;
        // The faint light it throws into the wet air round it, gone before the edge of where it
        // is worked out.
        float out_ = length(still.q) / size;
        light = tint * 0.030 * exp(-out_ / 0.9) * (1.0 - smoothstep(1.2, 2.2, out_)) * shine * stutter * shown;
        // The ramen shop's is put in just in front of its building, as if fixed to its face: its
        // bowl sits on the name board and its head floats before the floors above.
        dist = (which == 4) ? 1.65 : h.y;
    }
    return result;
}
