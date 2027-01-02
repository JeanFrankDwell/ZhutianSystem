uniform float edge_transmission : hint_range(0.0, 1.0);

// Grazing angles approximate the thinner path through a rounded cloud.
float cloud_opacity(float view_cosine) {
	return 1.0 - edge_transmission * (1.0 - smoothstep(0.04, 0.74, view_cosine));
}
