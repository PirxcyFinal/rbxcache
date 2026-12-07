// The look's terrain colour, spliced onto the end of Roblox's terrain shaders (SmoothCluster...).
// `c` is the colour they write. Strong colours are drawn back more than dull ones, and Roblox's
// yellow-green is moved toward olive. From SpawnTrap (MIT, see LICENSE-SpawnTrap.txt).
float4 main(float4 c : COLOR0) : SV_Target
{
    float3 x = max(c.rgb, 0);
    float l = dot(x, float3(0.2126, 0.7152, 0.0722));
    float hi = max(x.r, max(x.g, x.b));
    float s = hi > 0 ? (hi - min(x.r, min(x.g, x.b))) / hi : 0;

    x = lerp(l.xxx, x, lerp(1, SATURATION, saturate(s * 1.5)));

    // Yellow-green (green and red both well above blue) to olive: less red, a touch less green.
    float yellowGreen = saturate((min(x.r, x.g) - x.b) / max(hi, 1e-4) * 2) * saturate((x.g - x.r * 0.6) / max(hi, 1e-4) * 3);
    x *= lerp(float3(1, 1, 1), float3(0.86, 0.95, 1.0), yellowGreen * OLIVE);

    return float4(x * BRIGHTNESS, c.a);
}
