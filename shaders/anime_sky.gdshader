shader_type sky;

// Style 4: Painted Anime Sky (Genshin Impact / Makoto Shinkai aesthetic)
// Azure-periwinkle zenith -> lavender-rose midband -> radiant peach-gold sunset horizon,
// stylized glowing sun disc + halo, and billowing cel-shaded drifting painted clouds.
// Controlled dynamically by day_night_weather.gd via sun_dir, dusk_amount, night_amount, storm_amount.

uniform vec3 sun_dir = vec3(-0.22, 0.18, -0.96);
uniform float dusk_amount : hint_range(0.0, 1.0) = 0.88;
uniform float night_amount : hint_range(0.0, 1.0) = 0.0;
uniform float storm_amount : hint_range(0.0, 1.0) = 0.0;
uniform float cloud_speed : hint_range(0.0, 2.0) = 0.028;
uniform float cloud_density : hint_range(0.0, 1.0) = 0.56;
uniform float horizon_glow : hint_range(0.0, 1.5) = 0.92;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.52;
	mat2 rot = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p = rot * p * 2.09 + vec2(1.7, 9.2);
		a *= 0.48;
	}
	return v;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float s_len = length(sun_dir);
	vec3 sdir = s_len > 0.0001 ? sun_dir / s_len : vec3(0.0, 0.22, -0.97);
	vec3 mdir = normalize(-sdir + vec3(0.0, 0.35, 0.0));

	float elev = clamp(dir.y, -1.0, 1.0);
	float h = clamp(elev, 0.0, 1.0);
	float sun_dot = clamp(dot(dir, sdir), 0.0, 1.0);

	// 1. Day anime azure sky
	vec3 day_zenith = vec3(0.16, 0.44, 0.86);
	vec3 day_mid = vec3(0.38, 0.69, 0.96);
	vec3 day_horizon = vec3(0.84, 0.92, 1.00);
	vec3 day_col = mix(day_horizon, day_mid, smoothstep(0.0, 0.28, h));
	day_col = mix(day_col, day_zenith, smoothstep(0.24, 0.88, h));

	// 2. Golden-rose anime sunset sky (Style 4 hero palette!)
	vec3 dusk_zenith = vec3(0.18, 0.33, 0.70);
	vec3 dusk_mid = vec3(0.40, 0.57, 0.88);
	vec3 dusk_lavender = vec3(0.84, 0.60, 0.73);
	vec3 dusk_horizon = vec3(1.00, 0.72, 0.44);
	vec3 dusk_col = mix(dusk_horizon, dusk_lavender, smoothstep(0.0, 0.16, h));
	dusk_col = mix(dusk_col, dusk_mid, smoothstep(0.14, 0.36, h));
	dusk_col = mix(dusk_col, dusk_zenith, smoothstep(0.32, 0.88, h));

	// Warm golden-peach scatter washing toward the sun direction
	float sun_wash = pow(sun_dot, 4.0) * (1.0 - smoothstep(0.0, 0.58, h));
	dusk_col = mix(dusk_col, vec3(1.00, 0.80, 0.50), sun_wash * 0.46 * horizon_glow);

	// 3. Luminous indigo-violet anime night sky
	vec3 night_zenith = vec3(0.05, 0.07, 0.20);
	vec3 night_mid = vec3(0.11, 0.15, 0.34);
	vec3 night_horizon = vec3(0.20, 0.24, 0.46);
	vec3 night_col = mix(night_horizon, night_mid, smoothstep(0.0, 0.26, h));
	night_col = mix(night_col, night_zenith, smoothstep(0.22, 0.85, h));

	vec3 sky_col = mix(day_col, dusk_col, dusk_amount);
	sky_col = mix(sky_col, night_col, night_amount);

	// Dramatic slate-lavender tint during storms (never flat muddy grey!)
	vec3 storm_zenith = vec3(0.16, 0.21, 0.34);
	vec3 storm_horiz = vec3(0.38, 0.44, 0.58);
	vec3 storm_col = mix(storm_horiz, storm_zenith, smoothstep(0.0, 0.65, h));
	sky_col = mix(sky_col, storm_col, storm_amount * 0.62);

	// Subtle crisp twinkling stars during night
	if (night_amount > 0.15 && elev > 0.03) {
		vec2 star_uv = dir.xz / max(dir.y + 0.18, 0.18) * 18.0;
		vec2 scell = floor(star_uv);
		vec2 sf = fract(star_uv) - 0.5;
		float sh = hash21(scell);
		float s_twinkle = 0.72 + 0.28 * sin(TIME * 2.4 + sh * 45.0);
		float star = step(0.955, sh) * (1.0 - smoothstep(0.02, 0.16, length(sf))) * s_twinkle;
		float star_fade = smoothstep(0.04, 0.28, elev) * night_amount * (1.0 - storm_amount * 0.85);
		sky_col += vec3(0.88, 0.92, 1.00) * star * star_fade * 0.95;
	}

	// Crisp stylized anime sun disc & delicate warm golden corona (no oversized whiteout blob!)
	float vis = (1.0 - night_amount * 0.95) * (1.0 - storm_amount * 0.72);
	float sun_halo_wide = pow(sun_dot, 14.0) * 0.20 * vis;
	float sun_halo_tight = pow(sun_dot, 110.0) * 0.34 * vis;
	float sun_disc = smoothstep(0.9991, 0.9996, sun_dot) * vis;
	vec3 sun_hue = mix(vec3(1.0, 0.96, 0.84), vec3(1.0, 0.76, 0.44), dusk_amount * 0.82);
	sky_col += sun_hue * (sun_halo_wide + sun_halo_tight) + vec3(1.0, 0.94, 0.78) * sun_disc * 0.92;

	// Stylized soft anime moon during night
	if (night_amount > 0.2) {
		float mdot = clamp(dot(dir, mdir), 0.0, 1.0);
		float moon_halo = pow(mdot, 36.0) * 0.22 * night_amount * (1.0 - storm_amount * 0.65);
		float moon_disc = smoothstep(0.9987, 0.9993, mdot) * night_amount * (1.0 - storm_amount * 0.85);
		sky_col += vec3(0.76, 0.84, 1.0) * moon_halo + vec3(0.96, 0.97, 1.0) * moon_disc * 0.98;
	}

	// Billowing painted anime cumulus clouds (above horizon)
	if (elev > -0.02) {
		float plane_div = max(elev + 0.17, 0.17);
		vec2 cloud_uv = dir.xz / plane_div;
		float drift = TIME * cloud_speed;
		vec2 p_main = cloud_uv * 0.65 + vec2(drift, -drift * 0.42);
		vec2 p_warp = cloud_uv * 1.25 + vec2(-drift * 0.45, drift * 0.35);

		float warp = fbm(p_warp) * 0.34;
		float n_cloud = fbm(p_main + vec2(warp, -warp * 0.58));
		vec2 sun_off = normalize(sdir.xz + vec2(0.0001)) * 0.20;
		float n_sun = fbm(p_main + vec2(warp, -warp * 0.58) + sun_off);

		float density_bias = mix(0.47, 0.31, storm_amount) + (0.56 - cloud_density) * 0.28;
		float cloud_mask = smoothstep(density_bias, density_bias + 0.075, n_cloud);

		// Crisp 3-tier painterly anime shading inside clouds
		float lit_raw = clamp((n_cloud - n_sun) * 4.2 + 0.54 + sun_dot * 0.30, 0.0, 1.0);
		float cel_c1 = smoothstep(0.30, 0.40, lit_raw);
		float cel_c2 = smoothstep(0.62, 0.74, lit_raw);

		// Sunset peach-gold rims + lavender-periwinkle shadows
		vec3 day_c_dark = vec3(0.64, 0.75, 0.92);
		vec3 day_c_mid = vec3(0.90, 0.94, 0.99);
		vec3 day_c_hi = vec3(1.00, 1.00, 0.98);

		vec3 dusk_c_dark = vec3(0.46, 0.40, 0.68);
		vec3 dusk_c_mid = vec3(0.96, 0.66, 0.60);
		vec3 dusk_c_hi = vec3(1.02, 0.88, 0.68);

		vec3 night_c_dark = vec3(0.10, 0.13, 0.28);
		vec3 night_c_mid = vec3(0.22, 0.27, 0.48);
		vec3 night_c_hi = vec3(0.50, 0.58, 0.80);

		vec3 c_dark = mix(mix(day_c_dark, dusk_c_dark, dusk_amount), night_c_dark, night_amount);
		vec3 c_mid = mix(mix(day_c_mid, dusk_c_mid, dusk_amount), night_c_mid, night_amount);
		vec3 c_hi = mix(mix(day_c_hi, dusk_c_hi, dusk_amount), night_c_hi, night_amount);

		c_dark = mix(c_dark, vec3(0.18, 0.22, 0.34), storm_amount * 0.68);
		c_mid = mix(c_mid, vec3(0.36, 0.42, 0.54), storm_amount * 0.62);
		c_hi = mix(c_hi, vec3(0.62, 0.68, 0.78), storm_amount * 0.55);

		vec3 cloud_col = mix(c_dark, mix(c_mid, c_hi, cel_c2), cel_c1);
		// Extra golden silver-lining glow right around sunward cloud rims
		cloud_col += sun_hue * pow(sun_dot, 10.0) * (1.0 - cloud_mask * 0.40) * vis * 0.20;

		float horiz_fade = smoothstep(0.0, 0.14, elev);
		float wisp = smoothstep(0.56, 0.78, vnoise(cloud_uv * vec2(1.1, 3.2) + vec2(drift * 0.45, 0.0))) * 0.22 * smoothstep(0.06, 0.32, elev);
		vec3 wisp_col = mix(vec3(0.95, 0.97, 1.0), vec3(1.0, 0.84, 0.68), dusk_amount);
		wisp_col = mix(wisp_col, vec3(0.34, 0.40, 0.64), night_amount);
		sky_col = mix(sky_col, wisp_col, wisp * (1.0 - storm_amount * 0.5));
		sky_col = mix(sky_col, cloud_col, cloud_mask * horiz_fade * 0.94);
	}

	// Warm atmospheric bounce below horizon so ambient sky lighting never turns muddy brown
	if (elev < 0.0) {
		float g = clamp(-elev * 2.4, 0.0, 1.0);
		vec3 g_col = mix(mix(vec3(0.68, 0.76, 0.88), vec3(0.76, 0.58, 0.62), dusk_amount), vec3(0.14, 0.16, 0.30), night_amount);
		sky_col = mix(sky_col, g_col, g * 0.75);
	}

	COLOR = min(sky_col, vec3(1.45));
}
