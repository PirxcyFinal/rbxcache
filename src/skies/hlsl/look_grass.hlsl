// The look's grass, spliced onto the end of Roblox's grass shader (GrassFSUnified). `c` is the
// colour it writes and `grid` the shader's own second input, its light-grid coordinates, from
// which the place in the world is worked back so the pattern stays on the ground: lusher and drier
// patches, each blade its own shade, the yellow-green moved toward real foliage, fading out with
// distance. No early return: the splice runs the code up to its end.
// From SpawnTrap (MIT, see LICENSE-SpawnTrap.txt).
cbuffer CB0 : register(b0) { float4 cb0[61]; }

float Hash(float2 p) { return frac(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }

float Noise(float2 p)
{
    float2 i = floor(p);
    float2 f = frac(p);
    f = f * f * (3 - 2 * f);
    return lerp(lerp(Hash(i), Hash(i + float2(1, 0)), f.x), lerp(Hash(i + float2(0, 1)), Hash(i + 1), f.x), f.y);
}

float4 main(float4 c : COLOR0, float4 grid : TEXCOORD1) : SV_Target
{
    float3 scale = cb0[21].xyz;
    bool valid = abs(scale.x) > 1e-6 && abs(scale.y) > 1e-6 && abs(scale.z) > 1e-6;

    float3 g = (grid.xyz - cb0[22].xyz) / (valid ? scale : float3(1, 1, 1));
    float3 world = float3(g.y, g.x - 6, g.z);

    float fade = valid ? saturate(1 - distance(world, cb0[11].xyz) / 260) : 0;

    float2 p = world.xz;

    // Big patches: lusher and darker areas, and some dry ones.
    float patch = Noise(p / 14) * 0.65 + Noise(p / 47 + 31) * 0.35;
    float dry = smoothstep(0.55, 0.85, Noise(p / 33 + 7)) * DRY;

    // Each blade (a cell about a third of a stud) its own shade.
    float blade = Hash(floor(p * 3) + 0.5) - 0.5;

    float bright = 1 + (patch - 0.5) * 0.55 * PATCH + blade * 0.28 * BLADE;
    float3 tint = lerp(float3(0.93, 1.03, 0.97), float3(1.16, 1.0, 0.6), dry);
    tint = lerp(float3(1, 1, 1), tint, PATCH);

    // Roblox's grass is yellow-green: toward real foliage.
    tint *= lerp(float3(1, 1, 1), float3(0.88, 0.97, 1.0), OLIVE * (1 - dry));

    float3 x = c.rgb * lerp(float3(1, 1, 1), tint * bright, fade);
    return float4(max(x, 0), c.a);
}
