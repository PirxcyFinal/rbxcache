// Autumn: a golden evening. The sun sits low on the game sun's bearing, the sky warm at the
// horizon and soft blue overhead, with a few clouds lit gold from beneath. Two rows of red,
// orange and yellow trees with a few dark evergreens stand round a stubble field strewn with
// fallen leaves, and maple leaves tumble down in front. Everything is fixed in the sky; the
// leaves glide down as the sky clock runs up and back up as it runs down, swaying and spinning on
// the way, so they read as drifting whichever way it runs.

static const float TAU = 6.2831853;
static const float PI = 3.14159265;

float Hash1(float x) { return frac(sin(x * 127.1) * 43758.5453); }
float Hash2(float2 p) { return frac(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }

// Four random numbers, 0 to 1, from a point at once: cheaper where a leaf needs many.
float4 Hash4(float3 p)
{
    float4 q = frac(p.xyzx * float4(0.1031, 0.1030, 0.0973, 0.1099));
    q += dot(q, q.wzxy + 33.33);
    return frac((q.xxyz + q.yzzw) * q.zywx);
}

float Noise2(float2 p)
{
    float2 cell = floor(p);
    float2 f = frac(p);
    f = f * f * (3.0 - (2.0 * f));
    return lerp(lerp(Hash2(cell), Hash2(cell + float2(1.0, 0.0)), f.x),
                lerp(Hash2(cell + float2(0.0, 1.0)), Hash2(cell + float2(1.0, 1.0)), f.x), f.y);
}

// Layers of noise, 0 to 1.
float Cloud(float2 p)
{
    float sum = 0.0;
    float weight = 0.5;
    for (int octave = 0; octave < 4; octave++)
    {
        sum += weight * Noise2(p);
        p = (p * 2.03) + 19.19;
        weight *= 0.5;
    }
    return sum;
}

// The sky clock eased to a stop at both ends, so nothing driven by it jerks where it turns at zero.
float Ease(float clock)
{
    float c = saturate(clock);
    return c * c * (3.0 - (2.0 * c));
}

// How much of a shape covers a point, from its distance `d` (negative inside), `edge` wide.
float Cover(float d, float edge)
{
    return 1.0 - smoothstep(-edge, edge, d);
}

// How much of a pattern `freq` cycles to a unit to keep where one pixel spans `px` units: finer
// than a few pixels to a cycle it would only shimmer as the view turns, so it fades out.
float Keep(float freq, float px)
{
    return 1.0 - smoothstep(0.15, 0.35, freq * px);
}

float2 Spin(float2 p, float a)
{
    float c = cos(a);
    float s = sin(a);
    return float2((p.x * c) + (p.y * s), (-p.x * s) + (p.y * c));
}

// How far `p` is from the segment `a` to `b`, which is `ra` thick at `a` and `rb` at `b`.
float Limb(float2 p, float2 a, float2 b, float ra, float rb)
{
    float2 pa = p - a;
    float2 ba = b - a;
    float h = saturate(dot(pa, ba) / dot(ba, ba));
    return length(pa - (ba * h)) - lerp(ra, rb, h);
}

// The smaller of two distances, rounded where they meet, so a crown reads as one mass.
float Merge(float a, float b, float k)
{
    float h = saturate(0.5 + (0.5 * (b - a) / k));
    return lerp(b, a, h) - (k * h * (1.0 - h));
}

// Where the sun is: about eight degrees up, on the bearing of the game's own sun so the shadows
// in the game lean the same way, or toward the south-west if the game gives no sun.
static const float SUN_RISE = 0.14;
float3 SunDirection()
{
    float3 lamp = -G[16].xyz;
    float bearing = (dot(lamp.xz, lamp.xz) > 1e-6) ? atan2(lamp.z, lamp.x) : 0.6;
    return float3(cos(bearing) * cos(SUN_RISE), sin(SUN_RISE), sin(bearing) * cos(SUN_RISE));
}

// The warm light of the low sun, on everything it reaches.
static const float3 SUNLIGHT = float3(1.0, 0.84, 0.62);

// The sky right at the horizon, `toward` 1 on the sun's bearing and 0 opposite it: the chosen
// colour toward the sun, dustier and pinker away from it. Kept below full strength, so the
// brightest part of a view stays clear of glare.
float3 Horizon(float toward)
{
    float3 warm = SKY_COLOUR * 0.70;
    float3 dusk = (SKY_COLOUR * float3(0.70, 0.60, 0.66)) + float3(0.02, 0.03, 0.08);
    return lerp(dusk, warm, toward * toward);
}

// The open sky in direction `d`, before clouds: the horizon's colour rising through a band of
// peach and pale gold to a soft blue overhead, with a small, tight glow round the sun.
float3 SkyColour(float3 d, float toward, float angle)
{
    float up = saturate(d.y);
    float3 sky = Horizon(toward);
    float3 band = lerp(float3(0.76, 0.61, 0.54), float3(0.80, 0.63, 0.43), toward * toward);
    sky = lerp(sky, band, smoothstep(0.02, 0.22, up));
    sky = lerp(sky, float3(0.62, 0.66, 0.76), smoothstep(0.14, 0.48, up));
    sky = lerp(sky, float3(0.42, 0.56, 0.77), smoothstep(0.38, 0.95, up));
    sky += float3(1.0, 0.62, 0.28) * 0.10 * exp(-angle / 0.20);
    sky += float3(1.0, 0.80, 0.52) * 0.18 * exp(-angle / 0.045);
    return sky;
}

// The leafy bunches of a crown: round bunches packed over it, nearer ones in front, each rounded
// like a small dome. `p` is in the tree's units. Returns the surface's normal (x along the row,
// y up, z toward the viewer) in .xyz, blended over a few pixels where one bunch overlaps another
// so the seams do not crawl, and in .w how far out of the gaps between bunches the point is
// (0 deep in a gap, 1 on a bunch's crest).
float4 Bunches(float2 p, float seed)
{
    float2 g = p / 0.42;
    float2 first = floor(g - 0.5);
    float3 normal = float3(0.0, 0.0, 0.0);
    float total = 0.0;
    float crest = 0.0;
    [unroll]
    for (int k = 0; k < 4; k++)
    {
        float2 cell = first + float2(k % 2, k / 2);
        float4 h = Hash4(float3(cell, seed));
        // Jittered and sized so that no bunch from outside these four cells reaches the point.
        float2 d = g - (cell + 0.5 + ((h.xy - 0.5) * 0.5));
        float r = 0.55 + (0.20 * h.z);
        float h2 = (r * r) - dot(d, d);
        float rise = sqrt(max(h2, 0.0));
        float weight = (h2 > 0.0) ? exp(10.0 * (rise + (0.5 * h.w))) : 0.0;
        normal += float3(d, rise) * (weight / r);
        total += weight;
        crest = max(crest, rise / r);
    }
    return float4((total > 0.0) ? (normal / total) : float3(0.0, -0.3, 0.3), crest);
}

// One tree, in its own units: it stands at the origin, about two units tall. `seed` shapes and
// colours it; `light` is the way the sun comes from, in the tree's own frame (x along the row,
// y up, z toward the viewer), so a tree toward the sun shows its shaded side with glowing edges
// and one away from it shows its sunlit side. `near` is 1 for a tree close enough to show its
// bunches of leaves and its long shadow, 0 for a far one. `pixel` is a screen pixel in the
// tree's units. Returns the colour in .rgb and how much of the pixel the tree covers in .a.
float4 Tree(float2 p, float seed, float3 light, float near, float pixel)
{
    // Some lean the other way.
    float mirror = (Hash1(seed + 0.3) < 0.5) ? -1.0 : 1.0;
    p.x *= mirror;
    light.x *= mirror;
    float edge = max(pixel * 0.75, 0.002);
    float back = saturate(-light.z);
    float3 bark = float3(0.15, 0.10, 0.08) * (0.75 + (0.5 * saturate(p.x * light.x * 8.0)));
    float3 colour;
    float cover;
    [branch]
    if (Hash1(seed + 9.1) < 0.14)
    {
        // An evergreen: a tall, narrow spire of drooping tiers, dark against the autumn colours.
        float top = 1.9 + (0.5 * Hash1(seed + 3.3));
        float t = saturate((top - p.y) / (top - 0.15));
        float tier = frac((p.y * 4.5) + seed);
        float width = (0.03 + (0.42 * t)) * (0.68 + (0.32 * (1.0 - tier))) * (0.9 + (0.2 * Noise2(float2(p.y * 9.0, seed))));
        float spire = max(abs(p.x) - width, max(p.y - top, 0.10 - p.y));
        float trunk = Limb(p, float2(0.0, -0.4), float2(0.0, 0.3), 0.05, 0.04);
        float has_spire = Cover(spire, edge);
        cover = max(has_spire, Cover(trunk, edge));
        // Lit on the side toward the sun, each tier darker where the one above shades it, and
        // edged with light when the sun is behind it.
        float side = saturate((p.x / max(width, 0.01)) * light.x);
        float3 green = float3(0.05, 0.12, 0.07) * (0.75 + (0.55 * side) + (0.35 * saturate(light.z))) * (0.75 + (0.35 * tier));
        green += float3(0.42, 0.26, 0.10) * back * (1.0 - smoothstep(0.0, 0.05, -spire)) * 0.5;
        colour = lerp(bark, green, saturate(has_spire / max(cover, 0.0001)));
    }
    else
    {
        // A broadleaf tree: a short trunk under a broad, rounded crown with a scalloped edge.
        float lean = (Hash1(seed + 1.7) - 0.5) * 0.20;
        float2 crown = float2(lean, 1.05 + (0.15 * Hash1(seed + 2.2)));
        float2 radii = float2(0.82, 0.68) * float2(0.85 + (0.3 * Hash1(seed + 5.5)), 0.9 + (0.25 * Hash1(seed + 6.6)));
        float wood = Limb(p, float2(0.0, -0.4), crown * 0.8, 0.07, 0.045);
        colour = bark;
        cover = Cover(wood, edge);
        float2 dn = (p - crown) / radii;
        // Beyond the reach of its crown only the trunk is there; the crown is not worked out.
        [branch]
        if (dot(dn, dn) < 2.1)
        {
            float body = (length(dn) - 0.80) * 0.6;
            [loop]
            for (int k = 0; k < 9; k++)
            {
                float a = ((k / 9.0) * TAU) + (Hash1(seed + k) * 0.5);
                float2 at = crown + (float2(cos(a), sin(a)) * radii * 0.74);
                float r = 0.22 + (0.10 * Hash1(seed + (k * 3.1) + 5.0));
                body = Merge(body, length(p - at) - r, 0.10);
            }
            // A leafy, broken edge; its finer part only where it is big enough on screen to show.
            body += (Noise2((p * 6.0) + (seed * 7.0)) - 0.5) * 0.10;
            float fine = Keep(16.0, pixel);
            [branch]
            if (fine > 0.0)
            {
                body += (Noise2((p * 16.0) + seed) - 0.5) * 0.07 * fine;
            }
            float has_leaves = Cover(body, edge);

            // Its colour: red, orange or yellow round the chosen leaf colour, often with patches
            // of a second one, as a turning tree has.
            float3 red = lerp(LEAF_COLOUR, float3(0.66, 0.11, 0.05), 0.75);
            float3 yellow = lerp(LEAF_COLOUR, float3(0.92, 0.70, 0.16), 0.75);
            float pick = Hash1(seed + 4.4);
            float3 first = (pick < 0.34) ? red : ((pick < 0.67) ? LEAF_COLOUR : yellow);
            float3 second = (Hash1(seed + 8.2) < 0.5) ? lerp(first, red, 0.6) : lerp(first, yellow, 0.6);
            float3 leaves = lerp(first, second, smoothstep(0.35, 0.75, Noise2((p * 1.6) + (seed * 5.0))));

            // Lit as a rough dome. Near ones are covered in round bunches, each bright on its side
            // toward the sun and dark underneath, with darker gaps between, and a leafy texture;
            // where these would be too small on screen to read, the crown is lit as the dome alone.
            float3 normal = float3(dn, sqrt(saturate(1.0 - dot(dn, dn))) + 0.2);
            float4 bunch = float4(0.0, 0.0, 1.0, 1.0);
            float leafy = 1.0;
            float detail = near * Keep(2.4, pixel);
            [branch]
            if (detail > 0.0)
            {
                bunch = Bunches(p, seed);
                // Two scales of speckle, each turned off the grid the noise is built on, so its
                // squares do not show.
                leafy += ((Noise2((Spin(p, 0.6) * 13.0) + seed) - 0.5) * 0.30 * Keep(13.0, pixel)) + ((Noise2((Spin(p, 2.1) * 29.0) + (seed * 2.0)) - 0.5) * 0.30 * Keep(29.0, pixel));
            }
            normal = normalize(normal + (bunch.xyz * detail * 0.8));
            float sunlit = saturate((dot(normal, light) * 0.85) + 0.15);
            // Leaves in shade go deeper and richer rather than grey: yellow to orange, orange to red.
            float3 shaded = leaves * leaves * 0.42;
            leaves = lerp(shaded, leaves * SUNLIGHT * 1.05, sunlit) * lerp(1.0, lerp(0.75, 1.0, bunch.w), detail) * leafy;
            // With the sun behind it the crown glows a little, lit through, most at its thin edge
            // and the edges of its bunches.
            float through = 0.5 * detail * saturate(1.0 - bunch.w) * saturate(dot(bunch.xy, light.xy) * 3.0);
            float rim = max(1.0 - smoothstep(0.0, 0.10, -body), through) * back * lerp(0.35, 1.0, near);
            leaves += first * float3(0.30, 0.14, 0.04) * back;
            leaves = lerp(leaves, (lerp(first, yellow, 0.4) * 1.05) + float3(0.06, 0.03, 0.0), rim * 0.6);
            float both = max(has_leaves, cover);
            colour = lerp(bark, leaves, saturate(has_leaves / max(both, 0.0001)));
            cover = both;
        }
    }
    // A near tree's shadow on the field, long in the low sun: drawn out sideways away from it, or
    // toward the viewer when the sun is behind the tree. It lies under the tree.
    float2 reach = float2(0.25 + (0.85 * abs(light.x)), 0.035 + (0.10 * back));
    float2 from = p - float2(-light.x * 0.85, -0.40 - (0.09 * back));
    float shadow = Cover(length(from / reach) - 1.0, 0.45) * 0.45 * near;
    float under = shadow * (1.0 - cover);
    colour = ((colour * cover) + (float3(0.20, 0.12, 0.06) * under)) / max(cover + under, 0.0001);
    return float4(colour, cover + under);
}

// A row of trees round the horizon, `cells` places to a full turn, a share `chance` of them with
// a tree. `u` is how far round (0 to 1) and `e` the elevation in radians; `base` is where the
// trees stand and `size` how big one unit of a tree is, both in radians. No tree stands within
// `gap` radians of the sun's bearing `sun_phi`, so the sun is not hidden behind one. `near` is
// passed on to each tree. `pixel` is a screen pixel in radians.
float4 Grove(float u, float e, float cells, float base, float size, float row, float chance, float sun_phi, float gap, float near, float pixel)
{
    float4 result = float4(0.0, 0.0, 0.0, 0.0);
    float at = u * cells;
    float here = floor(at);
    // A real loop, so the long code of a tree is in the shader once.
    [loop]
    for (int k = -1; k <= 1; k++)
    {
        float place = here + k;
        // Each tree belongs to its place round the circle, whichever side of the seam it is seen from.
        float id = fmod(fmod(place, cells) + cells, cells) + (row * 101.0);
        float scale = size * (0.80 + (0.40 * Hash1(id + 2.3)));
        float centre = place + 0.5 + ((Hash1(id + 4.1) - 0.5) * 0.5);
        float2 p = float2(((at - centre) / cells) * TAU, e - base) / scale;
        float rel = sun_phi - ((centre / cells) * TAU);
        rel -= TAU * floor((rel / TAU) + 0.5);
        // Only a place with a tree, and only inside that tree's reach, is worth the work.
        float4 tree = float4(0.0, 0.0, 0.0, 0.0);
        [branch]
        if (Hash1(id + 0.9) < chance && abs(rel) > gap && abs(p.x) < 1.35 && p.y > -0.75 && p.y < 2.5)
        {
            float3 light = float3(sin(rel) * cos(SUN_RISE), sin(SUN_RISE), -cos(rel) * cos(SUN_RISE));
            tree = Tree(p, id * 1.37, light, near, pixel / scale);
        }
        result.rgb = (result.rgb * (1.0 - tree.a)) + (tree.rgb * tree.a);
        result.a = (result.a * (1.0 - tree.a)) + tree.a;
    }
    // Back to the colour itself, so a soft edge is the tree's colour, only fainter.
    return float4(result.rgb / max(result.a, 0.0001), result.a);
}

// A maple leaf in its own units, about one unit from its middle to the tip of its top point,
// its stalk hanging down -y. Five broad points, each with a sharp tip and a few teeth, the two
// lowest smaller, with narrow cuts between them. `sharp`, 0 to 1, is how much of the fine detail
// to draw: little when the leaf is small on screen, so it never breaks up into sparkles.
// Returns roughly the distance to its edge (below zero inside) in .x, and in .y how far the
// point is from the nearest vein.
float2 Maple(float2 r, float sharp)
{
    float rad = max(length(r), 1e-5);
    // The points sit every fifth of a turn from straight up, so the shape follows two and a half
    // times the angle `b` from straight up. Its sine and cosine come from the point itself by
    // the double- and half-angle rules, which costs less than finding the angle.
    float cb = r.y / rad;
    float sb = r.x / rad;
    float ch = sqrt(saturate(0.5 + (0.5 * cb)));
    float sh = sqrt(saturate(0.5 - (0.5 * cb))) * ((r.x < 0.0) ? -1.0 : 1.0);
    float c2 = (2.0 * cb * cb) - 1.0;
    float s2 = 2.0 * sb * cb;
    float sin25 = (s2 * ch) + (c2 * sh);
    float s = abs(sin25);
    float c = abs((c2 * ch) - (s2 * sh));
    float depth = lerp(0.40, 0.56, sharp);
    float lower = 0.62 + (0.38 * saturate((cb + 0.7) / 1.2));
    float tip = saturate(1.0 - (s * 2.2));
    float teeth = 1.0 - abs(sin25 * (3.0 - (4.0 * sin25 * sin25)));
    float outline = ((1.0 - depth) + (depth * sqrt(c)) + (lerp(0.10, 0.16, sharp) * tip * tip) + (0.06 * sharp * teeth * teeth * c)) * lower;
    // The outline swings in and out quickly at the cuts and the tips; scaling by how fast it
    // does keeps the edge about as wide there as anywhere.
    float slope = lower * min((1.25 * depth * s * rsqrt(max(c, 0.05))) + (1.8 * tip), 4.0);
    float d = (rad - outline) * rsqrt(1.0 + ((slope * slope) / max(rad * rad, 0.0225)));
    float stalk = Limb(r, float2(0.0, -0.4), float2(0.04, -1.2), 0.04, 0.03);
    d = min(d, lerp(1.0, stalk, sharp));
    return float2(d, (rad * s) / 2.5);
}

// Maple leaves tumbling down the sky, fixed in it like stars so turning the camera sweeps past
// them; the same scheme as the cherry petals. The sky is cut into rings of elevation `band`
// radians tall, each ring into as many cells as fit round it at that height, and a leaf lives in
// a cell with room to swing, so none is cut off at a cell's edge or at the seam behind the viewer.
//
// The whole layer glides `glide` radians down the sky as the sky clock runs up and back up as it
// runs down, slowing to a stop at each turn. On the way each leaf swings from side to side along
// a shallow arc, spins round, and turns over, showing its paler underside. In time it goes and
// another comes somewhere else: it fades and shrinks a little as it goes, as if drifting off,
// and is soon solid as it comes, so leaves are seldom seen half there. All of it runs off the
// same eased clock, so it all turns round together, smoothly.
//   rate    showings per run of the clock
//   spin    turns of spin per run of the clock
//   size    a leaf's radius, in radians
// Returns the leaf's colour in .rgb and how much of the pixel it covers in .a.
float4 LeafSky(float phi, float e, float pixel, float clock, float sheet, float band, float glide, float rate, float spin, float size)
{
    float eased = Ease(clock);
    // The layer slides down, so the place on it that shows here is higher up it.
    float field = e + (glide * eased);
    float row = floor(field / band);
    float ring = (row + 0.5) * band;
    float slots = max(1.0, floor((TAU * cos(clamp(ring, -1.55, 1.55))) / band));
    float slot_width = TAU / slots;
    float at = (phi + PI) / slot_width;
    float3 id = float3(min(floor(at), slots - 1.0), row, sheet * 91.0);
    float2 local = float2(frac(at), 1.0 - frac(field / band));
    float2 extent = float2(slot_width * max(cos(e), 0.02), band);
    // Neighbouring cells run at quite different speeds, so the leaves never all go together.
    float4 cell = Hash4(id);
    float drive = rate * eased * (0.5 + cell.x);
    float4 result = float4(0.0, 0.0, 0.0, 0.0);
    [unroll]
    for (int turn = 0; turn < 2; turn++)
    {
        // Two generations half a beat apart, each solid for half its life, so one is always
        // solid while the other comes or goes.
        float beat = drive + cell.y + (turn * 0.5);
        float age = frac(beat);
        float fade = smoothstep(0.0, 0.25, age) * (1.0 - smoothstep(0.75, 1.0, age));
        float3 showing = id + float3(floor(beat) * 13.7, turn * 3.1, 1.0);
        float4 h = Hash4(showing);
        // Each generation is there about three quarters of the time, so two of them this often
        // make LEAVES the share of cells with a leaf at any moment.
        [branch]
        if (h.x < LEAVES * 0.67 && fade > 0.0)
        {
            float4 k = Hash4(showing + 17.3);
            float radius = max(size * (0.75 + (0.5 * h.y)), pixel * 2.5);
            float2 w = radius / extent;
            float2 room = min(float2(w.x * 3.0, w.y * 1.9), 0.45);
            float2 centre = room + ((1.0 - (2.0 * room)) * h.zw);
            // The falling-leaf swing: side to side, lifting a little at each end.
            float rock = (TAU * 0.8 * SPEED * eased * (0.8 + (0.4 * k.x))) + (k.y * TAU);
            float swing = sin(rock);
            centre.x += w.x * 1.6 * swing;
            centre.y -= w.y * 0.6 * swing * swing;
            float grow = 0.7 + (0.3 * fade);
            float2 d = (local - centre) / (w * grow);
            radius *= grow;
            // The leaf and its stalk lie within 1.25 of its middle, its soft edge a little beyond;
            // the many pixels of the cell outside that are not worked out.
            float reach = 1.25 + clamp((pixel * 2.25) / radius, 0.04, 0.45);
            [branch]
            if (dot(d, d) < reach * reach)
            {
                float4 m = Hash4(showing + 41.9);
                // It spins one way or the other as it comes down, tipping into each swing.
                float turning = ((k.z < 0.5) ? -1.0 : 1.0) * spin * eased * TAU * (0.6 + (0.8 * k.w));
                float2 r = Spin(d, (m.x * TAU) + (0.6 * cos(rock)) + turning);
                // And it turns over, seen nearly edge on for a moment, then from its other side.
                float face = cos((rock * 0.5) + (turning * 0.5) + (m.y * TAU));
                float flip = 0.40 + (0.60 * abs(face));
                r.x /= flip;
                float sharp = saturate(((radius / pixel) - 5.0) / 10.0);
                float2 leaf = Maple(r, sharp);
                // A pixel wide at the edge, worked out from the leaf's size rather than from its
                // neighbours, which may belong to another leaf; capped, so a small leaf seen edge
                // on does not smear into a faint patch.
                float soft = clamp((pixel * 0.9) / (radius * flip), 0.04, 0.45);
                float show = Cover(leaf.x, soft) * saturate(fade * 2.0);

                // Each leaf its own shade: from the chosen colour toward red, yellow or brown.
                float3 toward = (m.z < 0.4) ? float3(0.70, 0.10, 0.05) : ((m.z < 0.75) ? float3(0.95, 0.70, 0.14) : float3(0.40, 0.22, 0.09));
                float3 colour = lerp(LEAF_COLOUR, toward, 0.15 + (0.5 * m.w));
                // Yellower toward the stalk, as a turning maple leaf is, with fine veins.
                colour = lerp(colour, colour * float3(1.0, 1.25, 0.8), 0.35 * saturate(1.0 - length(r)));
                colour *= 1.0 - (0.18 * sharp * (1.0 - smoothstep(0.015, 0.045, leaf.y)));
                // The underside is paler and duller.
                colour = lerp((colour * 0.72) + float3(0.13, 0.11, 0.07), colour, smoothstep(-0.2, 0.2, face));
                result.rgb = (result.rgb * (1.0 - show)) + (colour * show);
                result.a = (result.a * (1.0 - show)) + show;
            }
        }
    }
    // Back to the colour itself, so a soft edge is the leaf's colour, only fainter.
    return float4(result.rgb / max(result.a, 0.0001), result.a);
}

// Leaves lying on the field. The ground is cut into cells, `cell` units on a side; most hold
// one leaf, lying at its own angle. `pxg` is a screen pixel in ground units. A leaf too small on
// screen to draw fades out, leaving the field's own speckle of colour behind it.
// Returns the colour in .rgb and how much a leaf covers in .a.
float4 Fallen(float2 g, float cell, float pxg)
{
    float2 c = g / cell;
    float4 h = Hash4(float3(floor(c), 29.0));
    float4 k = Hash4(float3(floor(c), 61.0));
    float radius = cell * (0.16 + (0.08 * h.y));
    float2 r = Spin(((frac(c) - (0.3 + (0.4 * h.zw))) * cell) / radius, k.x * TAU);
    float sharp = saturate(((radius / pxg) - 5.0) / 10.0);
    float2 leaf = Maple(r, sharp);
    float soft = clamp((pxg * 0.9) / radius, 0.04, 0.45);
    float shown = smoothstep(2.0, 4.0, radius / pxg) * step(h.x, 0.6);
    float3 toward = (k.y < 0.4) ? float3(0.62, 0.12, 0.05) : ((k.y < 0.7) ? float3(0.88, 0.62, 0.14) : float3(0.38, 0.22, 0.10));
    float3 colour = lerp(LEAF_COLOUR, toward, 0.25 + (0.5 * k.z));
    colour *= 1.0 - (0.15 * sharp * (1.0 - smoothstep(0.015, 0.045, leaf.y)));
    return float4(colour, Cover(leaf.x, soft) * shown);
}
