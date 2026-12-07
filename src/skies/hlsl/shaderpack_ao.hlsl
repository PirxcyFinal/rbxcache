// Shader Pack's deeper ambient occlusion, spliced onto the end of Roblox's AO composite passes
// (SSAO and HBAO). `c` is the occlusion factor they write, which is multiplied into the scene;
// raised to a power it darkens corners, creases and the ground under things more, while open
// surfaces (a factor of 1) stay as they were.
float4 main(float4 c : COLOR0) : SV_Target
{
    return float4(pow(saturate(c.rgb), 1.6), c.a);
}
