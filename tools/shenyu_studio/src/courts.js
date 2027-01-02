import { flat, landmark, radial, seal, stairs, turn } from './landmark.js';

export const ascension = landmark('ascension_platform', {
	name: 'AscensionPlatform', label: '祭台高度', top: 8.2, pad: 9, radius: 1.74,
	focus: 4.12, motion: 'LightShafts', glow: 0.86,
}, ({ make, body, motion }) => {
	const platform = make();
	for (const [key, height, size, thickness] of [
		['wood', 1.12, 4.74, 1.24], ['brass', 1.73, 4.89, 0.12], ['ivory', 1.87, 4.99, 0.18],
		['wood', 2.09, 2.49, 0.26], ['roof', 2.94, 2.12, 1.49], ['gold', 3.72, 2.32, 0.14],
		['wood', 3.92, 2.7, 0.27],
	]) platform.slab(key, 0, height, 0, size, thickness, size);
	platform.sides(() => {
		stairs(platform, 1.67, 2.44, 0.5, 1.46, 1.35, 8);
		for (const sign of [-1, 1]) {
			platform.box('brass', sign * 1.72, 2.12, 2.32, 1.23, 0.29, 0.18);
			platform.ring('gold', sign * 1.72, 1.16, 2.38, 0.35, 0.057);
			platform.jewel('gold', sign * 1.72, 1.16, 2.41, 0.19, 0.26, 0.05);
		}
		for (const [offset, height, length] of [[2.32, 1.52, 1.99], [1.05, 3.05, 2.26]]) {
			platform.post('wood', offset, height, offset, 0.16, length, 0.16, 8);
			platform.ball('gold', offset, height + length / 2, offset, 0.17);
		}
		platform.ring('gold', 0, 2.94, 1.09, 0.61, 0.062);
		for (const sign of [-1, 1]) {
			platform.curve('gold', [[0, 2.4, 1.12], [sign * 0.41, 2.91, 1.12], [0, 3.48, 1.12]], 0.061);
		}
		platform.jewel('shine', 0, 2.94, 1.12, 0.16, 0.35, 0.064);
	});
	platform.post('light', 0, 4.07, 0, 1.04, 0.12, 1.04, 8);
	platform.ring('gold', 0, 4.15, 0, 1.05, 0.093, flat);
	const beam = make();
	beam.post('ray', 0, 6.12, 0, 0.71, 4, 0.29, 24);
	beam.post('ray', 0, 5.36, 0, 0.86, 2.48, 0.62, 24);
	const rays = beam.finish('HeavenLight');
	rays.children[0].castShadow = false;
	radial(motion, 14, index => {
		const height = 0.93 + 2.68 * Math.sin(3.9 * index) ** 2;
		motion.post('light', 0, height / 2, 0.69, 0.052, height, 0.009);
		motion.jewel('shine', 0, height, 0.95, 0.061, 0.14);
	});
	body.add(platform.finish('FourStairs'), rays);
});

export const arena = landmark('training_arena', {
	name: 'TrainingArena', label: '战旗高度', palette: 'dusk', top: 5.76, pad: 43,
	focus: 0.58, motion: 'BattleSeal', radius: 2.45, glow: 0.26,
}, ({ make, body, motion, level }) => {
	const court = make();
	seal(court, 3.52, 0.548, 'brass', 32);
	court.ring('wood', 0, 0.544, 0, 3.72, 0.052, flat);
	court.sides(() => {
		const corner = 4.53;
		for (const [key, height, width, length] of [
			['slate', 0.77, 1.42, 0.54], ['brass', 1.12, 1.18, 0.19], ['wood', 1.37, 0.84, 0.33],
			['gold', 1.62, 0.95, 0.16], ['roof', 1.92, 0.73, 0.44],
		]) court.box(key, corner, height, corner, width, length, width);
		court.post('wood', corner, 3.72, corner, 0.095, 3.34);
		court.jewel('gold', corner, 5.39, corner, 0.21, 0.37);
		for (const sign of [-1, 1]) {
			const offset = sign * 2.85;
			court.box('wood', offset, 1.02, corner, 3.22, 0.82, 0.24);
			for (const height of [0.68, 1.44]) court.box('gold', offset, height, corner, 3.3, 0.082, 0.35);
			for (const step of [-1, 0, 1]) {
				court.box('brass', offset + step * 0.9, 1.07, corner + 0.14, 0.42, 0.42, 0.05, [0, 0, Math.PI / 4]);
			}
			court.post('slate', sign * 1.38, 1.12, corner, 0.25, 1.22, 0.22, 8);
			court.ball('gold', sign * 1.38, 1.76, corner, 0.24);
			if (level >= 3) {
				const base = sign * 2.12;
				court.rod('silver', [base, 0.51, 4.96], [base + sign * 0.47, 2.23, 4.96], 0.032, 0.17, 4);
				court.box('gold', base + sign * 0.47, 2.23, 4.96, 0.74, 0.11, 0.21);
				court.rod('wood', [base + sign * 0.47, 2.23, 4.96], [base + sign * 0.65, 2.81, 4.96], 0.094);
				court.ball('gold', base + sign * 0.65, 2.81, 4.96, 0.13);
			}
		}
	});
	radial(court, 4, () => {
		const reach = 4.53 * Math.SQRT2;
		court.box('gold', 0, 5.01, reach, 2.11, 0.12, 0.12);
		court.box('banner', 0, 3.68, reach + 0.13, 1.56, 2.59, 0.12);
		for (const sign of [-1, 1]) court.box('gold', sign * 0.72, 3.68, reach + 0.21, 0.069, 2.56, 0.05);
		court.jewel('gold', 0, 3.82, reach + 0.23, 0.55, 0.97, 0.054);
		court.jewel('gold', 0, 3.82, reach - 0.13, 0.5, 0.91, 0.062);
		court.jewel('red', 0, 3.82, reach - 0.18, 0.32, 0.71, 0.047);
		for (const edge of [-0.72, 0.72]) court.box('gold', edge, 3.68, reach + 0.041, 0.072, 2.56, 0.067);
		court.jewel('red', 0, 3.82, reach + 0.27, 0.39, 0.72, 0.045);
		court.jewel('shine', 0, 3.82, reach + 0.32, 0.23, 0.43, 0.04);
		for (let index = -2; index <= 2; index++) {
			court.jewel('banner', index * 0.31, 2.42, reach + 0.13, 0.16, 0.33, 0.06);
		}
		if (level >= 4) for (const sign of [-1, 1]) {
			court.rod('lacquer', [sign * 0.95, 5, reach], [sign * 0.95, 4.12, reach], 0.066, 0.032);
			court.ball('gold', sign * 0.95, 4.1, reach, 0.079);
		}
	}, turn / 8);
	motion.ring('gold', 0, 0, 0, 1.88, 0.053, flat);
	radial(motion, 8, () => {
		motion.jewel('brass', 0, 0, 1.21, 0.19, 0.035, 0.61);
		motion.box('gold', 0, 0, 2.13, 0.28, 0.039, 0.28, [0, Math.PI / 4, 0]);
		if (level >= 5) motion.jewel('gold', 0, 0, 2.58, 0.17, 0.046, 0.29);
	});
	body.add(court.finish('WarStandards'));
});
