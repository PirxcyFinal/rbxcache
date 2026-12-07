static const float TAU = 6.2831853;

// Per curtain: height of its foot (0 horizon, 1 top of the picture), how far the foot wanders,
// how far the light reaches above the foot, and brightness.
// Spread further apart vertically (0.11, 0.29, 0.47) so each wave is distinct.
static const float4 SHAPE[3] = {
    float4(0.11, 0.055, 0.12, 0.95),
    float4(0.29, 0.065, 0.16, 0.80),
    float4(0.47, 0.050, 0.20, 0.60)
};

// Alternating colors per wave: Purple -> Pink -> Purple
static const float3 COLOR_LOW[3] = {
    float3(0.55, 0.14, 1.00),  // Wave 1 base: Electric Purple
    float3(0.95, 0.22, 0.72),  // Wave 2 base: Neon Pink
    float3(0.45, 0.12, 0.95)   // Wave 3 base: Deep Violet
};
static const float3 COLOR_HIGH[3] = {
    float3(0.28, 0.06, 0.90),  // Wave 1 top: Deep Indigo-Purple
    float3(0.58, 0.14, 0.95),  // Wave 2 top: Magenta-Purple
    float3(0.82, 0.26, 0.92)   // Wave 3 top: Soft Lavender-Pink
};

static const float4 PHASE_A[3] = { float4(0.7, 2.9, 5.1, 1.3), float4(3.8, 0.4, 2.2, 4.6), float4(5.6, 1.9, 3.3, 0.2) };
static const float4 PHASE_B[3] = { float4(4.1, 0.9, 2.7, 5.8), float4(1.5, 3.6, 5.0, 0.6), float4(2.4, 4.9, 0.3, 3.1) };

float Hash2(float2 p) { return frac(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }
float Hash3(float3 p) { return frac(sin(dot(p, float3(127.1, 311.7, 74.7))) * 43758.5453); }

// Smooth 2D value noise for tilting the water surface waves.
float Noise2(float2 p)
{
    float2 cell = floor(p);
    float2 f = frac(p);
    f = f * f * (3.0 - (2.0 * f));
    return lerp(lerp(Hash2(cell), Hash2(cell + float2(1.0, 0.0)), f.x),
                lerp(Hash2(cell + float2(0.0, 1.0)), Hash2(cell + float2(1.0, 1.0)), f.x), f.y);
}

// Eases the clock smoothly at both ends so the water motion never jerks.
float Ease(float clock)
{
    float c = saturate(clock);
    return c * c * (3.0 - (2.0 * c));
}

// Visc's logo (visc_logo.hlsl) stands low over the sea toward -Z, 10 degrees up, LOGO_WIDTH
// radians across, lit in the curtains' colours. RIGHT and UP span the sky round it, as a viewer
// facing it sees them.
static const float3 LOGO_AT = float3(0.0, 0.17365, -0.98481);
static const float3 LOGO_RIGHT = float3(1.0, 0.0, 0.0);
static const float3 LOGO_UP = float3(0.0, 0.98481, 0.17365);
static const float LOGO_WIDTH = 0.50;

// One distance from the logo's table, at column and row `c`.
float LogoTexel(uint2 c)
{
    uint i = (c.y * LOGO_COLUMNS) + c.x;
    uint4 q = LOGO_DATA[i >> 4];
    uint lane = (i >> 2) & 3u;
    uint bits = (lane == 0u) ? q.x : ((lane == 1u) ? q.y : ((lane == 2u) ? q.z : q.w));
    return ((((bits >> ((i & 3u) * 8u)) & 255u) / 255.0) - 0.5) * 2.0 * LOGO_RANGE;
}

// How far `p` is from the logo's outline, in cells of its grid, negative inside. `p` is in cells
// from the middle of the grid, across and down.
float Logo(float2 p)
{
    float2 size = float2(LOGO_COLUMNS, LOGO_ROWS);
    float2 g = clamp(p + (size * 0.5) - 0.5, 0.0, size - 1.001);
    uint2 c = (uint2)g;
    float2 f = g - (float2)c;
    float d = lerp(lerp(LogoTexel(c), LogoTexel(c + uint2(1, 0)), f.x), lerp(LogoTexel(c + uint2(0, 1)), LogoTexel(c + uint2(1, 1)), f.x), f.y);
    return d + length(max(abs(p) - (size * 0.5), 0.0));
}
