    float clock = TIME;

    // A bright, pale overcast, with the ground below the horizon a snowy blue-white.
    float2 deck = (n.xz / (abs(n.y) + 0.35)) * 1.1;
    float cloud = saturate((Cloud(deck) * 0.7) + (Cloud((deck * 2.1) + 31.0) * 0.3));
    float3 sky = lerp(float3(0.30, 0.35, 0.42), CLOUD_COLOUR, smoothstep(0.25, 0.75, cloud));
    float haze = pow(1.0 - saturate(abs(n.y)), 4.5);
    sky = lerp(sky, float3(0.56, 0.60, 0.66), haze * 0.55);
    sky = lerp(sky, float3(0.50, 0.55, 0.62), saturate(-n.y * 3.0) * 0.8);

#if !ENV
    // The flakes sit on the view sphere (bearing and elevation), not on the screen, so they stay
    // where they are in the world as the camera turns. Five screen heights go round the horizon,
    // one about Roblox's field of view; a whole number, so the sheets meet behind the camera.
    float2 u = float2(atan2(n.z, n.x), -asin(clamp(n.y, -1.0, 1.0))) * (5.0 / 6.2831853);
    // One screen pixel in the same units (fwidth adds the two screen axes, so a pixel is 0.707 of it).
    float pixel = max(length(fwidth(n)) * 0.7071, 0.0002) * (5.0 / 6.2831853);

    // Four sheets from near to far. Nearer flakes are larger and fewer and change more slowly;
    // far ones are fine and change a little faster. All are far slower than the storm's rain.
    float snow = 0.0;
    snow += SnowSheet(u, pixel, clock, 0.0, 7.0, 5.0, SPEED * 1.3, 0.0058) * 1.00;
    snow += SnowSheet(u, pixel, clock, 1.0, 11.0, 8.0, SPEED * 1.6, 0.0040) * 0.85;
    snow += SnowSheet(u, pixel, clock, 2.0, 17.0, 12.0, SPEED * 2.0, 0.0028) * 0.70;
    snow += SnowSheet(u, pixel, clock, 3.0, 26.0, 18.0, SPEED * 2.4, 0.0019) * 0.55;
    // Looking steeply up or down, where the sheets' columns crowd together, it thins out.
    snow *= 1.0 - smoothstep(0.6, 0.9, abs(n.y));
    snow = 1.0 - exp(-snow * AMOUNT);

    // Soft white over the cloud, a little fainter in the haze.
    sky = lerp(sky, SNOW_COLOUR, saturate(snow * (0.90 - (0.18 * haze))));
#endif
    return sky;
