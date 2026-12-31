// The two clients agree at the VS, but not at the edges of the title.
extern float clock_s;
extern float drift;
extern float edition;
extern vec2 sheet;
extern Image left_word;
extern Image right_word;
extern vec2 detached;
extern float strain;

vec4 title_pixel(Image image, vec2 uv) {
    vec4 c = Texel(image, uv);
    if (detached.x > 0.0) c.a *= 1.0 - Texel(left_word, uv).a;
    if (detached.y > 0.0) c.a *= 1.0 - Texel(right_word, uv).a;
    return c;
}

vec4 effect(vec4 tint, Image image, vec2 uv, vec2 screen) {
    vec2 p = fract(uv * sheet);
    if (edition == -3.0) {
        float tile = mod(floor(p.x*64.0) + floor(p.y*42.0), 2.0);
        return vec4(mix(vec3(0.08), vec3(0.85,0.0,0.65), tile), Texel(image, uv).a*0.52);
    }
    float wave = p.x + 0.6*p.y + 0.08*sin(p.y*12.0 + clock_s) - clock_s*0.26;
    vec3 foil = 0.55 + 0.45*cos(6.283*(wave + vec3(0.0, 0.67, 0.33)));
    float shine = pow(max(0.0, cos(wave*6.283)), 12.0);
    if (edition < 0.0) {
        float side = smoothstep(0.38, 0.62, p.x)*2.0 - 1.0;
        float tear = step(0.94, fract(floor(p.y*48.0)*0.371 + floor(clock_s*13.0)*0.17));
        bool loose = edition == -2.0;
        float error = drift * (side + tear*0.32);
        if (loose) {
            side = sign(strain);
            error += strain * (0.012*sin(p.y*40.0 + clock_s*12.0) + tear*0.048);
        }
        uv.x -= error;
        vec2 echo = uv + vec2(error*0.52 + (loose ? strain*0.014 : 0.0), 0.0);
        vec4 c = loose ? Texel(image, uv) : title_pixel(image, uv);
        vec4 ghost = loose ? Texel(image, echo) : title_pixel(image, echo);
        vec3 client = mix(vec3(0.0,0.88,1.0), vec3(1.0,0.17,0.28), side*0.5+0.5);
        c.rgb *= mix(vec3(1.0), foil + 0.45, 0.32 + shine*0.45);
        if (ghost.a > c.a) c = vec4(client, ghost.a*0.72);
        if (tear > 0.0 && (abs(drift) > 0.025 || (loose && abs(strain) > 0.55))) {
            float check = mod(floor(p.x*80.0)+floor(p.y*52.0),2.0);
            c.rgb = mix(vec3(0.12),vec3(1.0,0.0,0.82),check);
        }
        return c*tint;
    }

    // Cosmetic cardstock only. Never sample outside the base tile in the atlas.
    vec4 c = Texel(image, uv);
    if (edition == 5.0) return vec4(1.0-c.rgb, c.a)*tint;
    if (edition == 1.0) c.rgb = vec3(0.50,0.78,0.96) + 0.35*shine;
    if (edition == 2.0) c.rgb = mix(vec3(1.0,0.63,0.82), foil, 0.32) + 0.35*shine;
    if (edition == 3.0) c.rgb = 0.35 + foil*0.75;
    if (edition == 4.0) c.rgb = vec3(0.09,0.05,0.18) + foil*0.18;
    c.rgb += shine*0.12;
    return c*tint;
}
