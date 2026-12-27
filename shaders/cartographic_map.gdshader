shader_type canvas_item;

// Ultra Pro Max GPU Cartographic Map Shader (GLSL ES 3.00 / GL Compatibility safe).
// Inputs:
//   provinces_id_tex : 2048x1024 RGBA8, filter_nearest, id = R + (G * 256)
//   relief_tex       : 2048x1024 RGB8 grayscale hillshade + bathymetry, filter_linear
//   owner_palette_tex: 256x2 RGBA8 (Row 0 = owner/base + type in A, Row 1 = occupier + flags in A)

uniform sampler2D provinces_id_tex : filter_nearest, repeat_disable;
uniform sampler2D relief_tex : filter_linear, repeat_disable;
uniform sampler2D owner_palette_tex : filter_nearest, repeat_disable;
uniform int selected_province_id = -1;
uniform int hovered_province_id = -1;
uniform float time = 0.0;
uniform float zoom_level = 1.0;

int decode_id(vec4 c) {
	int r = int(round(c.r * 255.0));
	int g = int(round(c.g * 255.0));
	return r + (g * 256);
}

vec4 fetch_palette(int id, int row) {
	int safe_id = clamp(id, 0, 255);
	return texelFetch(owner_palette_tex, ivec2(safe_id, row), 0);
}

void fragment() {
	vec2 tex_size = vec2(textureSize(provinces_id_tex, 0));
	vec2 texel = vec2(1.0) / tex_size;

	int cid = decode_id(texture(provinces_id_tex, UV));
	float relief = texture(relief_tex, UV).r;

	vec4 base_p = fetch_palette(cid, 0);
	vec4 occ_p = fetch_palette(cid, 1);

	// Cell classification from Row 0 alpha: 0 = border, 128 = sea, 255 = land.
	bool is_border_frame = base_p.a < 0.25;
	bool is_sea = (base_p.a >= 0.25) && (base_p.a < 0.75);
	bool is_land = base_p.a >= 0.75;

	// Status flag bitfield from Row 1 alpha.
	int flags = int(round(occ_p.a * 255.0));
	bool is_occupied = (flags & 1) != 0;
	bool is_fogged = (flags & 2) != 0;
	bool is_highlighted = (flags & 4) != 0;

	vec3 col = base_p.rgb;

	if (is_border_frame) {
		// Deep framed war-room edge.
		vec2 frame_uv = abs(UV - vec2(0.5)) * 2.0;
		float edge_vignette = smoothstep(0.92, 1.0, max(frame_uv.x, frame_uv.y));
		col = mix(vec3(0.06, 0.08, 0.11), vec3(0.16, 0.13, 0.09), edge_vignette * 0.35);
	} else if (is_sea) {
		// Bathymetry shading + animated ocean shimmer + faint nautical graticule.
		float bathy = mix(0.62, 1.24, relief);
		col *= bathy;

		float w1 = sin(UV.x * 95.0 + UV.y * 42.0 + time * 1.15);
		float w2 = sin(UV.x * 61.0 - UV.y * 74.0 - time * 0.85);
		float shimmer = smoothstep(0.72, 1.0, (w1 * w2) * 0.5 + 0.5) * 0.085;
		col += vec3(0.14, 0.28, 0.36) * shimmer;

		// Faint cartographic latitude/longitude graticule lines.
		vec2 grid = abs(fract(UV * vec2(24.0, 12.0)) - vec2(0.5));
		float grat = 1.0 - smoothstep(0.492, 0.50, max(grid.x, grid.y));
		col = mix(col, vec3(0.28, 0.36, 0.42), (1.0 - grat) * 0.16);
	} else {
		// Land territory blended softly with parchment/terrain hillshade relief.
		if (is_occupied) {
			vec2 screen_px = UV * tex_size;
			float stripe_wave = fract((screen_px.x + screen_px.y) / 14.0 - time * 0.22);
			float stripe_fill = smoothstep(0.12, 0.16, stripe_wave) * (1.0 - smoothstep(0.50, 0.54, stripe_wave));
			float stripe_edge = smoothstep(0.07, 0.12, stripe_wave) * (1.0 - smoothstep(0.12, 0.16, stripe_wave));
			col = mix(col, occ_p.rgb, stripe_fill * 0.82);
			col = mix(col, vec3(0.08, 0.06, 0.05), stripe_edge * 0.45);
		}

		// Warm parchment-tinted multiply with relief map + subtle antique paper grain.
		float shade = mix(0.62, 1.16, relief);
		vec3 parchment = mix(vec3(0.94, 0.90, 0.82), vec3(1.04, 1.01, 0.95), relief);
		float grain = fract(sin(dot(floor(UV * tex_size * 0.5), vec2(12.9898, 78.233))) * 43758.5453);
		float grain_mod = 0.975 + grain * 0.05;
		col = col * shade * parchment * grain_mod;
	}

	// Fog of War desaturation/dimming and targeting highlight flags from palette alpha.
	if (is_fogged) {
		float lum = dot(col, vec3(0.299, 0.587, 0.114));
		vec3 desat = mix(vec3(lum), col, 0.35);
		col = mix(desat, desat * vec3(0.40, 0.45, 0.54) + vec3(0.02, 0.03, 0.05), 0.72);
	}
	if (is_highlighted) {
		col = mix(col, vec3(0.89, 0.77, 0.49), 0.22);
	}

	// Dynamic multi-tier borders via 4-directional 1px and 2px ID sampling.
	if (!is_border_frame) {
		int id_l = decode_id(texture(provinces_id_tex, UV + vec2(-texel.x, 0.0)));
		int id_r = decode_id(texture(provinces_id_tex, UV + vec2(texel.x, 0.0)));
		int id_u = decode_id(texture(provinces_id_tex, UV + vec2(0.0, -texel.y)));
		int id_d = decode_id(texture(provinces_id_tex, UV + vec2(0.0, texel.y)));

		bool diff_1px = (id_l != cid) || (id_r != cid) || (id_u != cid) || (id_d != cid);
		bool diff_2px = false;
		int id_l2 = cid;
		int id_r2 = cid;
		int id_u2 = cid;
		int id_d2 = cid;
		if (is_land) {
			id_l2 = decode_id(texture(provinces_id_tex, UV + vec2(-texel.x * 2.0, 0.0)));
			id_r2 = decode_id(texture(provinces_id_tex, UV + vec2(texel.x * 2.0, 0.0)));
			id_u2 = decode_id(texture(provinces_id_tex, UV + vec2(0.0, -texel.y * 2.0)));
			id_d2 = decode_id(texture(provinces_id_tex, UV + vec2(0.0, texel.y * 2.0)));
			diff_2px = (id_l2 != cid) || (id_r2 != cid) || (id_u2 != cid) || (id_d2 != cid);
		}

		if (diff_1px || diff_2px) {
			bool is_coast = false;
			bool is_nation_border_1 = false;
			bool is_nation_border_2 = false;
			bool is_frame_edge = false;

			vec4 p_l = fetch_palette(id_l, 0);
			vec4 p_r = fetch_palette(id_r, 0);
			vec4 p_u = fetch_palette(id_u, 0);
			vec4 p_d = fetch_palette(id_d, 0);

			if ((id_l == 0) || (id_r == 0) || (id_u == 0) || (id_d == 0)) {
				is_frame_edge = true;
			}

			bool n_sea_1 = (p_l.a < 0.75 && p_l.a >= 0.25) || (p_r.a < 0.75 && p_r.a >= 0.25) || (p_u.a < 0.75 && p_u.a >= 0.25) || (p_d.a < 0.75 && p_d.a >= 0.25);
			bool n_land_1 = (p_l.a >= 0.75) || (p_r.a >= 0.75) || (p_u.a >= 0.75) || (p_d.a >= 0.75);

			if ((is_land && n_sea_1) || (is_sea && n_land_1)) {
				is_coast = true;
			}

			if (is_land) {
				if ((p_l.a >= 0.75 && distance(p_l.rgb, base_p.rgb) > 0.015) ||
					(p_r.a >= 0.75 && distance(p_r.rgb, base_p.rgb) > 0.015) ||
					(p_u.a >= 0.75 && distance(p_u.rgb, base_p.rgb) > 0.015) ||
					(p_d.a >= 0.75 && distance(p_d.rgb, base_p.rgb) > 0.015)) {
					is_nation_border_1 = true;
				}
				if (diff_2px) {
					vec4 p_l2 = fetch_palette(id_l2, 0);
					vec4 p_r2 = fetch_palette(id_r2, 0);
					vec4 p_u2 = fetch_palette(id_u2, 0);
					vec4 p_d2 = fetch_palette(id_d2, 0);
					if ((p_l2.a >= 0.75 && distance(p_l2.rgb, base_p.rgb) > 0.015) ||
						(p_r2.a >= 0.75 && distance(p_r2.rgb, base_p.rgb) > 0.015) ||
						(p_u2.a >= 0.75 && distance(p_u2.rgb, base_p.rgb) > 0.015) ||
						(p_d2.a >= 0.75 && distance(p_d2.rgb, base_p.rgb) > 0.015)) {
						is_nation_border_2 = true;
					}
				}
			}

			if (is_frame_edge) {
				col = vec3(0.49, 0.39, 0.21); // Subtle brushed brass outer map frame rule.
			} else if (is_coast) {
				if (is_land) {
					col = mix(col, vec3(0.08, 0.06, 0.05), 0.84);
				} else {
					col = mix(col, vec3(0.24, 0.56, 0.66), 0.50);
				}
			} else if (is_nation_border_1) {
				col = mix(col, vec3(0.08, 0.06, 0.05), 0.88);
			} else if (is_nation_border_2) {
				col = col * 0.78;
			} else if (is_land && diff_1px) {
				// Subtle internal province border.
				col = mix(col, vec3(0.16, 0.13, 0.10), 0.36);
			} else if (is_sea && diff_1px) {
				// Dashed nautical border between navigable sea zones.
				float dash = step(0.5, fract((UV.x * tex_size.x + UV.y * tex_size.y) / 16.0));
				col = mix(col, vec3(0.36, 0.52, 0.62), dash * 0.38);
			}
		} else if (is_sea && relief > 0.72) {
			float shelf = smoothstep(0.72, 0.84, relief);
			col = mix(col, vec3(0.14, 0.38, 0.46), shelf * 0.22);
		} else if (is_land) {
			col = min(col * 1.04, vec3(1.0));
		}

		// Hover lift.
		if ((cid == hovered_province_id) && (hovered_province_id > 0) && (cid != selected_province_id)) {
			col = mix(col, col * 1.18 + vec3(0.06, 0.05, 0.03), 0.65);
		}

		// Selected province inner glow + animated brass pulse border.
		if ((cid == selected_province_id) && (selected_province_id > 0)) {
			float pulse = 0.65 + 0.35 * sin(time * 4.2);
			vec3 brass = vec3(0.95, 0.80, 0.44);
			col = mix(col, brass, 0.16 + 0.08 * pulse);
			float border_width = max(1.0, 2.2 / max(zoom_level, 0.65));
			int sl = decode_id(texture(provinces_id_tex, UV + vec2(-texel.x * border_width, 0.0)));
			int sr = decode_id(texture(provinces_id_tex, UV + vec2(texel.x * border_width, 0.0)));
			int su = decode_id(texture(provinces_id_tex, UV + vec2(0.0, -texel.y * border_width)));
			int sd = decode_id(texture(provinces_id_tex, UV + vec2(0.0, texel.y * border_width)));
			if ((sl != cid) || (sr != cid) || (su != cid) || (sd != cid) || diff_1px) {
				col = mix(col, vec3(1.0, 0.89, 0.56), 0.72 + 0.24 * pulse);
			}
		} else if (is_highlighted && diff_1px) {
			float tp = 0.55 + 0.45 * sin(time * 5.2);
			col = mix(col, vec3(1.0, 0.84, 0.42), 0.50 + 0.32 * tp);
		}
	}

	COLOR = vec4(col, 1.0);
}
