// The look's deeper ambient occlusion, spliced onto the end of Roblox's AO composite passes (SSAO
// and HBAO). `c` is the occlusion factor they write, which is multiplied into the scene: raised to
// STRENGTH it darkens corners, creases and the ground under things, down to FLOOR and no further,
// while open surfaces (a factor of 1) stay as they were. Never lighter than Roblox had it.
float4 main(float4 c : COLOR0) : SV_Target
{
    float3 x = saturate(c.rgb);
    return float4(min(c.rgb, max(pow(x, STRENGTH), FLOOR)), c.a);
}
