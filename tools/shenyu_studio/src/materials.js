import { DoubleSide } from 'three';
import { paint } from './parts.js';

const finishes = {
	jade: { roof: 0x104356, tile: 0x2c8989, teal: 0x30a79c, banner: 0x195269 },
	sun: { roof: 0xb35112, tile: 0xf2a12a, teal: 0xffc443, banner: 0xac2518 },
	dusk: { roof: 0x252c53, tile: 0x454f8a, teal: 0x747cb2, banner: 0x494189 },
};

export function paints(palette, style) {
	const { roof, ...detail } = finishes[palette];
	const colors = {
		stone: 0xa69f91, ivory: 0xefdcb4, slate: 0x4b4e62, lacquer: 0xab3022,
		rim: 0x0a313a, ...detail,
	};
	return {
		...Object.fromEntries(Object.entries(colors).map(([key, color]) => [key, paint(key, color, {}, style)])),
		wood: paint('wood', 0x52231d, { side: DoubleSide }, style),
		roof: paint('roof', roof, { side: DoubleSide }, style),
		gold: paint('gold', 0xe69731, { metalness: 0.32, roughness: 0.36 }, style),
		shine: paint('shine', 0xffd573, { metalness: 0.23 }, style),
		window: paint('window', 0xffb336, { emissive: 0xff9425, emissiveIntensity: 0.66 }, style),
		silk: paint('silk', 0xff5416, { emissive: 0xff4810, emissiveIntensity: 0.77 }, style),
		light: paint('light', 0xffffab, { emissive: 0xffc333, emissiveIntensity: 1.58 }, style),
	};
}
