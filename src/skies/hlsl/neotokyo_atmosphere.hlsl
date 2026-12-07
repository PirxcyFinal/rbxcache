// ---------------------------------------------------------------------------------------------
// The air over and between the buildings: a heavy overcast low over the city, lit from below by
// its lights; searchlights on far roofs behind the city, their pale beams swinging slowly to and
// fro up into the cloud; a soft mist lying low in the streets, thicker the farther it is; and the
// colour grade over it all.
//
// The sky clock only swings to and fro, so everything here moves to and fro with it: the cloud
// drifts a little one way and back, the beams lean one way and back, out of step with each
// other, and the mist's wisps slide along the streets and back. All of it is soft and dim and
// changes slowly, so the picture as a whole never brightens or darkens with the clock.

// The underside of the cloud, this high over the street in the rings' units (the tallest
// buildings reach 6.8), where the searchlights' beams end in a soft pool of light.
static const float ATMO_DECK = 9.5;
// The searchlights' pale blue-white, and how bright a beam is near its lamp.
static const float3 ATMO_BEAM = float3(0.60, 0.72, 1.00);
static const float ATMO_BEAM_LEVEL = 0.30;
// The mist's cool blue, lit from the street, and how quickly it thins with height over the
// street and how much of it there is low down, for each unit of distance.
static const float3 ATMO_MIST = float3(0.14, 0.18, 0.28);
static const float ATMO_MIST_DEEP = 0.20;
static const float ATMO_MIST_THICK = 0.29;

// The overcast over `sky` along `n` (`up` is n.y, at least 0). A solid grey cloud deck: it
// blankets almost the whole sky, with only thin ragged seams, dull slate overhead and a little
// warmer grey where the city lights it from below toward the horizon. Its billows drift a little
// to and fro with the clock, the broad masses one way and the fine detail the other, so it
// slowly churns rather than slides. `cover` is how much cloud is there, 0 in a seam.
float3 ATMO_Overcast(float3 sky, float3 n, float up, float clock, out float cover)
{
    float2 deck = (n.xz / (abs(n.y) + 0.25)) * 1.1;
    float sway = Ease(clock) - 0.5;
    float body = Cloud(deck + (float2(0.10, 0.04) * sway));
    float fine = Cloud((deck * 2.2) + 31.0 - (float2(0.16, -0.09) * sway));
    // Heavier mix and a low threshold so the deck reads as continuous grey cloud, not patches.
    float cloud = saturate((body * 0.80) + (fine * 0.35) + 0.18);
    cover = smoothstep(0.12, 0.32, cloud);
    float underlit = pow(1.0 - up, 2.4);
    // Blue-grey, as in the references: deep slate blue overhead, a paler cool blue along the
    // horizon where the city lights the underside.
    float3 colour = lerp(float3(0.095, 0.115, 0.175), float3(0.24, 0.29, 0.40), underlit);
    // Soft billow variation: thick parts a touch brighter, seams a touch darker - still grey.
    colour *= 0.72 + (0.55 * smoothstep(0.25, 0.75, cloud));
    // No clear night left overhead; seams only dent the grey a little.
    sky *= 1.0 - (0.70 * (1.0 - cover) * smoothstep(0.06, 0.40, up));
    return lerp(sky, colour, cover * smoothstep(0.0, 0.03, up));
}

// Searchlight k (0 to 4): where its lamp stands, on a roof just behind the city, and which way
// its beam points with the clock eased to `swing`. Each leans a little to one side and sweeps to
// and fro across that lean, at its own pace and out of step with the others. They stand where
// the near city leaves the sky most open above it (at bearings of -150, -63, 0, 45 and 141
// degrees, placed against its outline by tools/place_beams.py), so from the street their beams
// show above the roofs and between them. `out_` is the way out to the lamp (cos and sin of its
// bearing).
void ATMO_Lamp(int k, float swing, out float3 base, out float3 axis)
{
    float2 out_ = (k == 0) ? float2(-0.866, -0.500) : ((k == 1) ? float2(0.454, -0.891) : ((k == 2) ? float2(1.0, 0.0) : ((k == 3) ? float2(0.707, 0.707) : float2(-0.777, 0.629))));
    float far_ = (k == 0) ? 7.5 : ((k == 1) ? 8.0 : ((k == 2) ? 7.5 : ((k == 3) ? 8.5 : 7.5)));
    float inward = (k == 2) ? 0.0 : 0.05;
    float side = (k == 0) ? 0.15 : ((k == 1) ? -0.20 : ((k == 2) ? -0.25 : ((k == 3) ? 0.12 : -0.25)));
    float pace = (k == 0) ? 0.50 : ((k == 1) ? 0.42 : ((k == 2) ? 0.58 : ((k == 3) ? 0.46 : 0.54)));
    float phase = (k == 0) ? 0.0 : ((k == 1) ? 2.2 : ((k == 2) ? 4.1 : ((k == 3) ? 1.3 : 3.2)));
    float2 across = float2(-out_.y, out_.x);
    float sweep = side + (0.11 * sin((TAU * pace * swing) + phase));
    float2 lean = (-out_ * inward) + (across * sweep);
    base = float3(out_.x * far_, 1.0, out_.y * far_);
    axis = normalize(float3(lean.x, 1.0, lean.y));
}

// The searchlights' light along `n` (at bearing `phi`): each beam a soft cone of lit wet air,
// brightest near its lamp and widening and fading as it rises, ending in a pool of light on the
// cloud's underside. Seen through the cloud above the deck only where the cloud is thin. Worked
// out from how near the view ray passes the beam's line; a beam narrower than a pixel spreads to
// a pixel with its light kept the same, so far beams do not shimmer. `cover` is the overcast's
// at this point. As it swings, each beam with its glow and its pool stays within 0.44 of a
// bearing of its own and below an elevation of 1.24, and those bearings are far enough apart
// that only one beam is ever near a point of the sky, so only the nearest is worked out.
float3 ATMO_Searchlights(float3 n, float phi, float pixel, float clock, float cover)
{
    float best = 10.0;
    int k = 0;
    [unroll]
    for (int j = 0; j < 5; j++)
    {
        float turn = phi - ((j == 0) ? -2.38 : ((j == 1) ? -1.33 : ((j == 2) ? -0.27 : ((j == 3) ? 0.92 : 2.14))));
        turn = abs(turn - (TAU * round(turn / TAU)));
        k = (turn < best) ? j : k;
        best = min(best, turn);
    }
    float3 light = float3(0.0, 0.0, 0.0);
    [branch]
    if (best < 0.44)
    {
        float3 base;
        float3 axis;
        ATMO_Lamp(k, Ease(clock), base, axis);
        float3 w0 = float3(0.0, EYE, 0.0) - base;
        float b = dot(n, axis);
        float d = dot(n, w0);
        float denom = max(1.0 - (b * b), 0.05);
        float top = (ATMO_DECK - base.y) / axis.y;
        // The point of the beam's line nearest the ray, and how far along the ray it is.
        float s = clamp((dot(axis, w0) - (b * d)) / denom, 0.0, top * 1.4);
        float t = (s * b) - d;
        float3 gap = w0 + (t * n) - (s * axis);
        float r = 0.09 + (0.06 * s);
        float w = max(r, 0.7 * pixel * max(t, 0.0));
        // A soft cone of light with a brighter core down its middle.
        float soft = exp(-dot(gap, gap) / (w * w));
        float core = soft * soft;
        float glow = ((0.45 * soft) + (0.55 * core * core * soft)) * (r / w);
        // Brightest near the lamp, thinning as the beam spreads and rises; the wider it is the
        // dimmer, as its light spreads; brighter seen along it, through more lit air.
        glow *= exp(-s / 14.0) * sqrt(0.09 / r) * min(rsqrt(denom), 2.0);
        // Into the cloud: hidden where it is thick, and gone a little way above the deck.
        float above = smoothstep(top * 0.92, top * 1.05, s);
        glow *= (1.0 - (0.85 * cover * above)) * (1.0 - smoothstep(top, top * 1.4, s)) * step(0.0, t);
        // The pool on the cloud's underside where the beam meets it.
        float2 at = (base.xz + (axis.xz * top)) - (n.xz * ((ATMO_DECK - EYE) / max(n.y, 0.02)));
        float spread = 1.8 * (0.09 + (0.06 * top));
        float pool = 0.55 * exp(-dot(at, at) / (1.5 * spread * spread));
        pool *= smoothstep(0.02, 0.10, n.y) * (0.30 + (0.70 * cover));
        light = ATMO_BEAM * ((glow * ATMO_BEAM_LEVEL) + (pool * 0.14));
    }
    return light;
}

// The mist's wisps along bearing `phi` and elevation `e`, 0 to 1: long low banks, a few dozen
// degrees long, drifting a little along the street and back with the clock. Whole turns of each
// wave go round the horizon, so they close up at the back. One pattern serves every ring of
// buildings.
float ATMO_Wisp(float phi, float e, float clock)
{
#if ENV
    return 0.5;
#else
    float x = phi + ((Ease(clock) - 0.5) * 0.10);
    return 0.5 + (0.28 * sin((5.0 * x) + (e * 9.0))) + (0.22 * sin((12.0 * x) - (e * 23.0) + 1.7));
#endif
}

// How much mist lies between the eye and a ring of buildings `D` away, along elevation `e`
// (`slope` is its tangent), 0 to 1; `wisp` comes from ATMO_Wisp. The mist lies on the street
// and thins quickly with height, so it gathers in the street gaps and round the feet of the
// farther buildings. The first stretch of street, before the nearest buildings, is kept clear so
// their signs stay crisp; beyond it, what counts is how thick the mist is where the view passes
// three quarters of the way out (in the street's reflection, by the height of what is
// reflected), so it is seen lying out there rather than as a veil over everything.
float ATMO_Mist(float slope, float e, float D, float wisp)
{
    float low = exp(-abs((0.75 * D * slope) + EYE) / ATMO_MIST_DEEP);
    // Less of it over the street's reflection, which the wet street already blurs and dims.
    float level = (e < 0.0) ? 0.25 : 1.0;
    float depth = max(D - 0.45, 0.0) * low * ATMO_MIST_THICK * level * (0.25 + (1.5 * wisp));
    return depth / (1.0 + depth);
}

// ---------------------------------------------------------------------------------------------
// The colour grade the user's reference pictures have, fitted to them brightness band by
// brightness band (thread storage sky/grade/fit_grade_b.py): a cool blue balance, a little more
// colour, deep navy rather than black in the shadows and the brightest light a touch warmer, so
// the neon stays vivid against the blue, rolled off softly at the top. It takes the place of the
// earlier film curve.
float3 ATMO_Grade(float3 c)
{
    float3 luma = float3(0.2126, 0.7152, 0.0722);
    float before = dot(c, luma);
    c *= float3(0.674, 0.912, 1.074);
    float l = dot(c, luma);
    c = l + ((c - l) * 1.106);
    c = pow(max(c, 0.0), 1.015) * 1.162;
    c += float3(0.000, 0.000, 0.045) * (1.0 - smoothstep(0.0, 0.35, before));
    c *= 1.0 + (float3(0.039, -0.007, -0.024) * smoothstep(0.35, 0.9, before));
    // A soft shoulder over 0.7, so the brightest neon rolls off instead of glaring: with it a
    // little less of the picture is over 0.8 than with the old film curve, and none clips.
    float3 over = max(c - 0.7, 0.0);
    return c - over + (over / (1.0 + (4.0 * over)));
}
