// Shader Pack: a sky in the manner of the big Minecraft shader packs. The sky's colour is worked
// out from how sunlight scatters in air (Rayleigh, Mie) along the real length of air the light
// crosses, so the noon blue, the gold of the late afternoon and the red of sunset all come from
// the game's own sun height. Clouds are lit by marching toward the sun through them, dark at
// their bases and silver at their edges against the sun; at night there are stars and the moon.
// It is filmic (ACES), and the reflection variant draws all of it, so water, glass and metal in
// the game reflect the same sky. Uses the sunset sky's helpers (Noise2, Cloud, Ease, Fill).

// Straight up, how much of each colour the air scatters away (Rayleigh, red to blue) and how much
// the haze does (Mie), and how far forward the haze throws light.
static const float3 PACK_RAYLEIGH = float3(0.0464, 0.108, 0.265);
static const float PACK_MIE = 0.014;
static const float PACK_FORWARD = 0.68;
// Ozone takes yellow and green out of sunlight on its long way through at sunset (it scatters
// nothing), which is what keeps the sky overhead blue then instead of olive. It lies high, so
// the sunlight crosses all of it whatever part of the sky is lit.
static const float3 PACK_OZONE = float3(0.016, 0.046, 0.002);
// The sun's strength, and its disc's angular radius (a little over the real sun's, for a game).
static const float PACK_SUN = 11.0;
static const float PACK_DISC = 0.012;

// How much air the light crosses toward elevation sine `mu`, as a share of straight up (Kasten and
// Young's air mass: about 38 at the horizon).
float PACK_AirMass(float mu)
{
    float up = saturate(mu);
    return 1.0 / (up + (0.50572 * pow(degrees(asin(up)) + 6.07995, -1.6364)));
}

// The light reaching the ground from the sun at elevation sine `mus`: reddened by the air and
// fading through twilight once the sun is down.
float3 PACK_Sunlight(float mus)
{
    return PACK_SUN * exp(-(PACK_RAYLEIGH + PACK_MIE + PACK_OZONE) * PACK_AirMass(mus)) * smoothstep(-0.12, 0.02, mus);
}

// The sky's light along `d` (above the horizon) with the sun toward `sun`: sunlight scattered
// toward the eye along the air in front of it, plus a little bounced about again (the fill that
// keeps the shadow side of the sky blue). Higher up the view looks through thinner air, whose
// sunlight has crossed less of the atmosphere, so at sunset the sky overhead stays blue while
// the horizon toward the sun burns orange.
float3 PACK_Air(float3 d, float3 sun)
{
    float3 tau = PACK_RAYLEIGH + PACK_MIE;
    float c = dot(d, sun);
    float rayleigh = 0.0597 * (1.0 + (c * c));
    float g = PACK_FORWARD;
    float mie = 0.0796 * (1.0 - (g * g)) / pow(max(1.0 + (g * g) - (2.0 * g * c), 1e-4), 1.5);
    float3 scatter = ((PACK_RAYLEIGH * (rayleigh + 0.015)) + (PACK_MIE * mie)) / tau;
    float mass = PACK_AirMass(sun.y);
    float3 lit = PACK_SUN * exp(-((tau * lerp(1.0, 0.25, sqrt(saturate(d.y)))) + PACK_OZONE) * mass) * smoothstep(-0.12, 0.02, sun.y);
    return lit * scatter * (1.0 - exp(-tau * PACK_AirMass(d.y)));
}

// The cloud deck's density at deck point `p`, 0 to 1: billowing fbm with clear gaps.
float PACK_Density(float2 p)
{
    return smoothstep(0.46, 0.64, Cloud(p));
}

// ACES filmic curve (Narkowicz's fit), then to the display's gamma.
float3 PACK_Film(float3 x)
{
    x = max(x, 0.0);
    return pow(saturate((x * ((2.51 * x) + 0.03)) / ((x * ((2.43 * x) + 0.59)) + 0.14)), 1.0 / 2.2);
}

