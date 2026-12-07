// ---------------------------------------------------------------------------------------------
// Spiral railways: three of the round towers have a railway deck winding up round them, and
// sleek bullet trains spiral round it, white with a blue stripe, a long nose at each end and
// a band of lit windows. The deck is a dark steel ribbon a little out from the wall, lit along
// its face by a row of blue lamps and underneath by a blue strip.
//
// Each tower's spiral is worked out from the tower itself (TOWER_Make, as the rings make it),
// so it fits the tower the city draws. The view ray is met with the cylinder the deck's face
// lies on: the deck and the trains are bands on it, and the deck's underside is found from how
// far the ray climbs on its way in to the wall. The tower hides the far side of its spiral.
//
// A train cannot simply run round with the clock, which swings to and fro: it would stop and go
// back in plain view. Each train has its own stretch of the clock instead; through it the train
// runs a few turns up (or down) from behind its tower to behind its tower again, so it comes into
// sight from behind the wall and goes out of sight behind it. Coming back down the clock it runs
// the other way, which reads as another train. Outside its stretch it is not there.

// How far out from the wall the deck's face is, as a share of the tower's radius; the deck's
// thickness and the trains' height, as shares of it too; and how much the spiral climbs a turn.
static const float SPIRAL_OUT = 0.26;
static const float SPIRAL_DECK = 0.12;
static const float SPIRAL_TRAIN = 0.24;
static const float SPIRAL_PITCH = 1.30;
// A train's length, in turns of its spiral: short enough to hide wholly behind the tower.
static const float SPIRAL_LENGTH = 0.22;
// The blue of the lamps and the trains' stripe.
static const float3 SPIRAL_BLUE = float3(0.16, 0.48, 0.92);

// Spiral k's tower (0: the first ring's tower at 160 degrees; 1 and 2: the third ring's at -106
// and 139 degrees), as the rings make it, and the distance of its ring.
Tower SPIRAL_Tower(int k, out float D)
{
    float place = (k == 0) ? 8.0 : ((k == 1) ? 4.0 : 19.0);
    float cells = (k == 0) ? 9.0 : 22.0;
    D = (k == 0) ? 0.7 : 3.0;
    float angle = TAU / cells;
    return TOWER_Make(place + 1000.0 + ((k == 0) ? 0.0 : 194.0), ((place + 0.5) * angle) - PI, D, angle * D, (k == 0) ? 0.25 : 0.9, (k == 0) ? 1.5 : 4.4);
}

// Where the ray along `n` from height `eye` meets the upright cylinder of radius `r` round
// `centre` (in plan): the near and far hits along the ray, or (-1, -1) where it misses.
float2 SPIRAL_Cylinder(float3 n, float2 centre, float r)
{
    float a = max(dot(n.xz, n.xz), 1e-6);
    float b = dot(n.xz, centre);
    float disc = (b * b) - (a * (dot(centre, centre) - (r * r)));
    if (disc < 0.0)
    {
        return float2(-1.0, -1.0);
    }
    float root = sqrt(disc);
    return float2(b - root, b + root) / a;
}

// How long a screen pixel is along direction `way` on a surface met `t` along the ray `n`.
float SPIRAL_Stretch(float3 n, float3 way, float t, float pixel)
{
    float d = dot(n, way);
    return pixel * t * rsqrt(max(1.0 - (d * d), 0.0025));
}

// Train j (0 or 1) of a spiral of `turns` turns: through its stretch of the clock its middle
// goes from the back of one turn to the back of another, train 0 climbing and train 1 coming
// down; `seed` sets each spiral's stretches apart. Returns its middle along the spiral (in
// turns from the deck's foot, at the back), its fade and in .z how far it moves in about half a
// frame (in turns), to smear its windows.
float3 SPIRAL_Run(int j, float turns, float clock, float seed)
{
    float start = ((j == 0) ? 0.06 : 0.30) + (0.04 * seed);
    float run = 0.26;
    float through = (clock - start) / run;
    float span = max(min(4.0, turns - 2.0), 1.0);
    float go = (j == 0) ? through : (1.0 - through);
    // It fades over a fixed 0.03 turns of travel, which is over while its nose is still behind
    // the wall however many turns the run has (a share of the run would show on the long ones).
    float edge = 0.03 / span;
    float there = smoothstep(0.0, edge, through) * (1.0 - smoothstep(1.0 - edge, 1.0, through)) * step(0.0, through) * step(through, 1.0);
    return float3(1.0 + (span * go), there, span / run * 0.002);
}

// A bullet train's side at `a` along it from its nose (world units, 0 to `len`) and `v` up it
// from the deck (0 to `h`); `fa`, `fv` a screen pixel along and up, `blur` its motion smear
// along. Returns its colour in .rgb and how much it covers in .a. `back` is 1 seen from the
// spiral's far side, where its inner side shows, in shadow.
float4 SPIRAL_Train(float a, float v, float len, float h, float fa, float fv, float blur, float back, float3 tint)
{
    // A long tapering nose at each end, the roof curving down into it.
    float nose = 0.34 * len;
    float end_ = min(a, len - a);
    float roof = h * sqrt(saturate(end_ / nose)) * (0.35 + (0.65 * saturate(end_ / nose)));
    float cover = Fill(max(v - roof, -v) / fv, 1.0) * Fill(-end_ / fa, 1.0);
    // Three cars, with a dark join between them.
    float car = len / 3.0;
    float sa = sqrt((fa * fa) + (blur * blur));
    float joint = Fill(abs(a - (car * clamp(round(a / car), 1.0, 2.0))) - (0.006 * len), sa);
    float rise = v / h;
    // Pearl white, a little bluer low down, with a sheen along the upper body; the window band
    // with lit windows, smeared along by its speed; the blue stripe and the dark skirt.
    float3 body = lerp(float3(0.46, 0.50, 0.58), float3(0.64, 0.66, 0.72), saturate(rise * 1.4));
    body += float3(0.14, 0.15, 0.17) * exp(-abs(rise - 0.82) * 14.0);
    float windows = Fill(abs(rise - 0.62) - 0.11, fv / h) * step(nose * 0.70, end_);
    float pane = 0.035 * len;
    float lit = Fill(abs(frac(a / pane) - 0.5) - 0.30, sa / pane);
    lit = lerp(lit, 0.6, saturate((sa / pane) - 0.6));
    body = lerp(body, float3(0.04, 0.05, 0.09) + (float3(0.80, 0.72, 0.55) * 0.50 * lit), windows);
    body = lerp(body, SPIRAL_BLUE * 0.75, Fill(abs(rise - 0.28) - 0.07, fv / h));
    body = lerp(body, float3(0.06, 0.07, 0.10), Fill(rise - 0.10, fv / h));
    body *= 1.0 - (0.55 * joint);
    // A headlight low in the leading nose, a red lamp in the trailing one, and the city's neon
    // along its lower edge.
    float lamp = Fill(length(float2((end_ - (0.05 * len)) / len, (rise - 0.16) * 0.3)) - 0.016, max(fa / len, fv / h * 0.3));
    body = lerp(body, (a < (0.5 * len)) ? float3(0.85, 0.84, 0.76) : float3(0.80, 0.10, 0.10), lamp);
    body += tint * 0.10 * saturate(1.0 - (rise * 2.0));
    return float4(body * lerp(1.0, 0.45, back), cover);
}

// The spiral railways along `n`. Returns premultiplied colour and coverage; `dist` is how far
// out the ring is whose tower it winds round, less a little (so it goes in just before that
// ring, the tower's own, and in front of it: the tower hides the far side here), and `light`
// the trains' headlights' and the lamps' faint light in the air.
float4 SPIRAL_Layer(float3 n, float phi, float e, float pixel, float clock, out float dist, out float3 light)
{
    dist = 1.0e4;
    light = float3(0.0, 0.0, 0.0);
    // The wet street gives it back, as if seen from an eye as far below it, blurred and dimmer.
    float mirrored = step(n.y, 0.0);
    float eye = lerp(EYE, -EYE, mirrored);
    float3 ray = float3(n.x, abs(n.y), n.z);
    float shine = lerp(1.0, 0.10 + (0.42 * exp(e / 0.10)), mirrored);
    pixel *= lerp(1.0, 4.0, mirrored);
    // Which spiral, if any, the ray passes: the nearest in bearing for its size.
    float best = 10.0;
    int k = 0;
    [unroll]
    for (int i = 0; i < 3; i++)
    {
        float turn = phi - ((i == 0) ? 2.793 : ((i == 1) ? -1.857 : 2.428));
        turn = abs(turn - (TAU * round(turn / TAU))) / ((i == 0) ? 0.29 : 0.13);
        k = (turn < best) ? i : k;
        best = min(best, turn);
    }
    float4 result = float4(0.0, 0.0, 0.0, 0.0);
    [branch]
    if (best < 1.0)
    {
        float D;
        Tower w = SPIRAL_Tower(k, D);
        float2 centre = float2(cos(w.bearing), sin(w.bearing)) * w.Dc;
        float rs = w.R * (1.0 + SPIRAL_OUT);
        // The spiral runs from low on the tower (passing in front of its LED band) to near its
        // top, a whole number of turns.
        float foot = w.top * 0.12;
        float pitch = w.R * SPIRAL_PITCH;
        float turns = floor(((w.top * 0.92) - foot) / pitch);
        float deck = w.R * SPIRAL_DECK;
        float height = w.R * SPIRAL_TRAIN;
        float2 outer = SPIRAL_Cylinder(ray, centre, rs);
        float2 wall = SPIRAL_Cylinder(ray, centre, w.R);
        // Where the tower's wall is met, which hides what is behind it.
        float wall_t = ((wall.x > 0.0) && ((eye + (wall.x * ray.y)) < w.top)) ? wall.x : 1.0e5;
        float seed = Pick(w.id, 990u);
        float3 run0 = SPIRAL_Run(0, turns, clock, seed);
        float3 run1 = SPIRAL_Run(1, turns, clock, seed);
        float3 tint = w.neon;
        [loop]
        for (int side = 0; side < 2; side++)
        {
            float t = (side == 0) ? outer.x : outer.y;
            if ((t <= 0.0) || (t > wall_t) || (result.a > 0.995))
            {
                continue;
            }
            float3 p = float3(ray.x * t, eye + (ray.y * t), ray.z * t);
            float2 r = p.xz - centre;
            // How far round from the back of the tower (the side away from the eye) and up the
            // spiral the point is, in turns; and how far it is above the deck line there.
            float round_ = frac((atan2(r.y, r.x) - w.bearing) / TAU);
            float u = ((p.y - foot) / pitch) - round_;
            float k_ = round(u);
            float s = k_ + round_;
            float dy = (u - k_) * pitch;
            float3 around = normalize(float3(-r.y, 0.0, r.x));
            float fa = SPIRAL_Stretch(ray, around, t, pixel);
            float fv = SPIRAL_Stretch(ray, float3(0.0, 1.0, 0.0), t, pixel);
            float facing = saturate(dot(-ray.xz, r / rs) * 1.2);
            float back = (float)side;
            float on = step(-0.02, s) * step(s, turns + 0.02);
            float3 colour = float3(0.0, 0.0, 0.0);
            float cover = 0.0;
            // The deck's face: dark steel lit from the city below, a row of blue lamps along it.
            float face = Fill(abs(dy + (0.5 * deck)) - (0.5 * deck), fv) * on;
            float along = s * TAU * rs;
            float lamps = Fill(abs(frac(along / (deck * 2.2)) - 0.5) - 0.18, fa / (deck * 2.2));
            lamps = lerp(lamps, 0.36, saturate((fa / (deck * 2.2)) - 0.5));
            float3 steel = float3(0.07, 0.075, 0.10) * (0.6 + (0.6 * facing)) + (tint * 0.05);
            steel = lerp(steel, SPIRAL_BLUE * 0.80, lamps * Fill(abs(dy + (0.5 * deck)) - (0.18 * deck), fv) * (1.0 - (0.6 * back)));
            colour = steel;
            cover = face;
            // The trains, riding on the deck.
            [unroll]
            for (int j = 0; j < 2; j++)
            {
                float3 rj = (j == 0) ? run0 : run1;
                float nose_ = rj.x + (0.5 * SPIRAL_LENGTH);
                float a = (nose_ - s) * TAU * rs;
                float len = SPIRAL_LENGTH * TAU * rs;
                [branch]
                if ((rj.y > 0.0) && (a > -fa) && (a < len + fa) && (dy > -fv) && (dy < height + fv))
                {
                    // Train 1 comes down, so its nose is at the other end.
                    float4 train = SPIRAL_Train((j == 0) ? a : (len - a), dy, len, height, fa, fv, rj.z * TAU * rs, back, tint);
                    train.a *= rj.y;
                    colour = lerp(colour, train.rgb, train.a * (1.0 - face));
                    cover = max(cover, train.a);
                    float end_ = min(a, len - a);
                    light += float3(0.85, 0.84, 0.76) * 0.05 * rj.y * exp(-end_ / (0.02 * len)) * (1.0 - back);
                }
            }
            // Below the deck, on the near side, its underside shows where the ray climbs to it
            // before reaching the wall: dark steel with a blue strip down its middle.
            if ((side == 0) && (cover < 0.99))
            {
                float inward = ((wall.x > 0.0) ? wall.x : outer.y) - t;
                // The deck above the point: this turn's if the point is under it, else the next.
                float above = k_ + round_ + ((dy < -deck) ? 0.0 : 1.0);
                float bottom = foot + (above * pitch) - deck;
                float need = (bottom - p.y) / max(ray.y, 1e-4);
                float under = step(0.0, need) * step(need, inward) * step(0.0, above) * step(above, turns);
                float depth = saturate(need / max(inward, 1e-4));
                float3 belly = float3(0.035, 0.038, 0.052) + (tint * 0.04);
                belly = lerp(belly, SPIRAL_BLUE * 0.55, Fill(abs(depth - 0.5) - 0.12, 0.08));
                colour = lerp(belly, colour, cover);
                cover = max(cover, under);
            }
            result.rgb += (1.0 - result.a) * colour * cover;
            result.a += (1.0 - result.a) * cover;
        }
        result.rgb *= shine;
        light *= shine;
        dist = (result.a > 0.002) ? (D - 0.01) : 1.0e4;
    }
    return result;
}
