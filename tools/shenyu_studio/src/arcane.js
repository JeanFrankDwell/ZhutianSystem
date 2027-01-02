import { flat, landmark, radial, seal, sphere, stairs, turn } from './landmark.js';

export const observatory = landmark('observatory', {
	name: 'Observatory', label: '星塔高度', palette: 'dusk', dark: true,
	top: 10.25, pad: 10, radius: 2.06, focus: 7.22, motion: 'Armillary',
}, ({ make, body, motion, level, simple, settings }) => {
	const tower = make();
	seal(tower, 3.4, 0.54, 'gold', settings.studyDetail ? 8 : 24);
	for (const [height, radius, thickness, key] of [
		[0.68, 2.36, 0.36, 'night'], [0.93, 2.23, 0.14, 'gold'], [1.21, 2.12, 0.47, 'blueStone'],
		[1.54, 1.91, 0.2, 'gold'], [1.8, 1.8, 0.33, 'roof'], [4.87, 1.39, 0.23, 'gold'],
		[5.16, 1.69, 0.37, 'blueStone'], [5.45, 1.9, 0.2, 'gold'], [5.68, 2.05, 0.29, 'roof'],
	]) tower.post(key, 0, height, 0, radius, thickness, radius, 8);
	tower.post('roof', 0, 3.4, 0, 1.58, 3.15, 1.17, 8);
	radial(tower, 8, () => {
		tower.rod('gold', [0, 1.64, 1.69], [0, 4.99, 1.25], 0.114, 0.08);
		tower.jewel('ice', 0, 2.05, 1.71, 0.16, 0.4);
		tower.ball('shine', 0, 5.71, 2.02, 0.13);
		if (level >= 4) tower.jewel('tile', 0, 6, 1.86, 0.21, 0.57);
	});
	radial(tower, settings.studyDetail ? 4 : 8, () => {
		tower.jewel('gold', 0, 3.43, 1.35, 0.41, 1.39, 0.26);
		tower.jewel('ice', 0, 3.44, 1.44, 0.27, 1.14, 0.22);
		if (level >= 2) tower.jewel('shine', 0, 1.22, 2, 0.26, 0.22);
		if (!simple) tower.jewel('star', 0, 3.43, 1.56, 0.1, 0.88);
	}, turn / 16);
	sphere(tower, 'indigo', 7.22, 1.45);
	for (let index = 0; index < (simple ? 44 : 98); index++) {
		const angle = index * 2.4;
		const altitude = Math.sin(index * 13.7);
		const radius = Math.sqrt(1 - altitude ** 2) * 1.45;
		tower.jewel(index % 4 ? 'star' : 'ice', radius * Math.cos(angle), 7.22 + 1.45 * altitude,
			radius * Math.sin(angle), index % 4 ? 0.03 : 0.08, index % 4 ? 0.05 : 0.14);
	}
	tower.post('gold', 0, 8.67, 0, 0.42, 0.31, 0.24);
	tower.jewel('ice', 0, 9.59, 0, 0.35, 0.66);
	motion.ring('gold', 0, 0, 0, 1.53, 0.072, [0.48, 0, 0.37]);
	motion.ring('gold', 0, 0, 0, 1.57, 0.06, [0.2, 1.54, 0]);
	motion.ring('ice', 0, 0, 0, 2.04, 0.039, [1.32, 0, 0]);
	if (level >= 3) motion.ring('shine', 0, 0, 0, 1.78, 0.04, [1.97, 0, 0]);
	if (level >= 5) radial(motion, 12, index => {
		motion.jewel('gold', 0, 0, 2.12, 0.085, index % 3 ? 0.13 : 0.28);
	});
	body.add(tower.finish('StarTower'));
});

export const gate = landmark('projection_gate', {
	name: 'ProjectionGate', label: '门扉高度', palette: 'dusk', dark: true, vertical: true,
	top: 7.25, pad: 11, radius: 1.68, focus: 4, motion: 'Vortex',
}, ({ make, body, motion, level, simple }) => {
	const arch = make();
	seal(arch, 3.37, 0.54, 'gold');
	arch.box('night', 0, 0.89, 0, 6.22, 0.78, 2.6);
	stairs(arch, 2.5, 1.3, 0.5, 0.8, 1.84, 5);
	arch.ring('night', 0, 4, 0, 2.57, 0.59);
	for (const side of [-1, 1]) {
		arch.ring('gold', 0, 4, side * 0.49, 2.29, 0.055);
		arch.ring('arc', 0, 4, side * 0.42, 2.12, 0.06);
		arch.ring('tile', 0, 4, side * 0.51, 2.87, 0.075);
		const offset = side * 2.62;
		arch.box('blueStone', offset, 1.81, 0, 1.2, 2.6, 1.95);
		for (const height of [0.8, 1.14, 2.87, 3.14]) arch.box('gold', offset, height, 0, 1.32, 0.11, 2.03);
		arch.jewel('gold', offset, 2, 1, 0.4, 0.78, 0.12);
		arch.jewel('arc', offset, 2, 1.1, 0.25, 0.57, 0.1);
		if (level >= 3) arch.jewel('tile', offset, 3.44, 0, 0.77, 0.88);
	}
	for (let index = -6; index <= 6; index++) {
		const angle = index * Math.PI / 10;
		const east = 2.63 * Math.sin(angle);
		const height = 4 + 2.63 * Math.cos(angle);
		arch.box('roof', east, height, 0, 0.78, 1.01, 1.18, [0, 0, -angle]);
		for (const side of [-1, 1]) {
			arch.ring('gold', east, height, side * 0.61, 0.302, 0.041);
			arch.jewel('arc', east, height, side * 0.61, 0.22, 0.28, 0.14);
			if (level >= 4) arch.jewel('star', east, height, side * 0.72, 0.084, 0.18, 0.06);
		}
	}
	arch.ball('indigo', 0, 4, 0, 2.19, 2.19, 0.12);
	for (const side of [-1, 1]) {
		motion.ball('star', 0, 0, side * 0.19, 0.32, 0.32, 0.08);
		for (let arm = 0; arm < 6; arm++) {
			const path = Array.from({ length: simple ? 5 : 18 }, (_, step) => {
				const fraction = step / (simple ? 4 : 17);
				const radius = 0.18 + fraction * 1.88;
				const angle = arm * turn / 6 + fraction * 3.7;
				return [radius * Math.sin(angle), radius * Math.cos(angle), side * 0.19];
			});
			motion.curve(arm % 2 ? 'arc' : 'ice', path, arm % 2 ? 0.125 : 0.068, 30);
		}
	}
	for (let index = 0; index < 9 * level; index++) {
		const angle = index * 2.4;
		const radius = 0.38 + 1.6 * Math.sin(index * 7.34) ** 2;
		motion.ball('star', radius * Math.sin(angle), radius * Math.cos(angle), index % 2 ? 0.34 : -0.34, 0.039);
	}
	body.add(arch.finish('RuneArch'));
});

export const barrier = landmark('divine_barrier', {
	name: 'DivineBarrier', label: '光穹高度', top: 6.22, pad: 14, radius: 1.66, focus: 3.64, motion: 'Ward',
}, ({ make, body, motion, level, simple }) => {
	const pillars = make();
	seal(pillars, 3.28, 0.55, 'ice', 24);
	for (const [height, radius] of [[0.72, 2.24], [0.95, 1.96], [1.18, 1.65]]) {
		pillars.post('roof', 0, height, 0, radius, 0.25, radius, 24);
		pillars.ring('gold', 0, height + 0.1, 0, radius, 0.052, flat);
	}
	pillars.post('ice', 0, 1.34, 0, 1.41, 0.09, 1.41, 32);
	pillars.jewel('ice', 0, 2.37, 0, 0.51, 0.93);
	pillars.post('veil', 0, 2.25, 0, 1.16, 1.84, 0.65, 24);
	radial(pillars, 6, () => {
		for (const [key, height, radius, length] of [
			['wood', 0.81, 0.61, 0.62], ['gold', 1.15, 0.52, 0.14], ['lacquer', 2.22, 0.37, 2.04],
			['gold', 3.2, 0.51, 0.22], ['roof', 3.52, 0.59, 0.46], ['gold', 3.84, 0.47, 0.16],
		]) pillars.post(key, 0, height, 2.95, radius, length, radius, 8);
		pillars.jewel('gold', 0, 2.14, 3.31, 0.26, 0.8, 0.11);
		pillars.jewel('ice', 0, 4.25, 2.95, 0.25, 0.52);
		if (level >= 3) pillars.jewel('tile', 0, 2.15, 3.39, 0.17, 0.55, 0.09);
	}, turn / 12);
	for (const height of [3.23, 3.77]) pillars.ring('gold', 0, height, 0, 2.88, 0.105, flat);
	pillars.lathe('wood', [[2.86, 3.25], [2.86, 3.76]], 40);
	const dome = make();
	dome.sheet('veil', simple ? 48 : 56, simple ? 16 : 20, (across, rise) => {
		const radius = Math.cos(rise * Math.PI / 2) * 2.8;
		return [radius * Math.sin(across * Math.PI), 3.78 + 1.86 * Math.sin(rise * Math.PI / 2), radius * Math.cos(across * Math.PI)];
	});
	const shell = dome.finish('LightDome');
	shell.children[0].castShadow = false;
	const ribSteps = simple ? 12 : 4;
	if (simple) pillars.curveSegments = 24;
	radial(pillars, 6, () => {
		pillars.curve('ice', Array.from({ length: ribSteps + 1 }, (_, step) => {
			const angle = step * Math.PI / (2 * ribSteps);
			return [0, 3.78 + 1.86 * Math.sin(angle), 2.8 * Math.cos(angle)];
		}), 0.036, simple ? 24 : 18, true);
	}, turn / 12);
	pillars.jewel('light', 0, 5.7, 0, 0.32, 0.52);
	radial(motion, 12 + level * 4, () => {
		motion.box('shine', 0, -0.14, 2.89, 0.25, 0.25, 0.05, [0, 0, Math.PI / 4]);
	});
	for (const offset of [0.55, 1.07]) motion.ring('ice', 0, offset, 0, offset < 1 ? 2.85 : 2.51, 0.035, flat);
	body.add(pillars.finish('GuardianPillars'), shell);
});
