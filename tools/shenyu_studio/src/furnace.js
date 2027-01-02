import { Group, Quaternion, Vector3 } from 'three';
import { Part, paint } from './parts.js';
import { STYLES } from './styles.js';

export const furnaceDefaults = {
	level: 10, palette: 'jade', girth: 100, height: 100,
	azimuth: -38, strength: 100, glow: true, style: 'animation',
};

export const furnaceRanges = {
	level: [1, 10], girth: [88, 112], height: [90, 118],
	azimuth: [-180, 180], strength: [40, 160],
};

const FLOOR = 0.92;
const TAU = Math.PI * 2;
const flat = [Math.PI / 2, 0, 0];

export function furnaceDimensions(options = {}) {
	const { girth, height, level } = { ...furnaceDefaults, ...options };
	const rise = 2.05 + level * 0.135;
	const apex = FLOOR + (3.8 + rise - FLOOR) * height / 100;
	return { girth: girth / 100, height: height / 100, rise, apex, focus: apex };
}

export function flameRotation(seconds) {
	return new Quaternion().setFromAxisAngle(new Vector3(0, 1, 0), seconds * Math.PI / 6);
}

export function furnaceFrame(settings) {
	const { apex } = furnaceDimensions(settings);
	return { width: 134.4, height: 40 + Math.ceil(apex * 8 * Math.sqrt(1.5) + 12), below: 40, scale: 5 };
}

export function furnaceLights(settings) {
	const { height } = furnaceDimensions(settings);
	return [[0, FLOOR + (4.32 - FLOOR) * height, 0, 0.55]];
}

function foundry({ palette, style }) {
	const bronze = { jade: 0x874429, sun: 0xc97525, dusk: 0x514063 }[palette];
	const colors = {
		slate: 0x292640, tile: 0x646486, paving: 0x535578, edge: 0x85839e,
		bronze, recess: 0x391d23, copper: 0xae6026, gold: 0xf5aa45, shine: 0xffdf87,
	};
	const metals = Object.entries(colors).map(([name, color]) => [
		name, paint(name, color, ['bronze', 'copper', 'gold', 'shine'].includes(name)
			? { metalness: 0.38, roughness: 0.34 } : {}, style),
	]);
	const materials = Object.fromEntries(metals);
	for (const [name, color] of [['silk', 0xff5106], ['window', 0xffaa00], ['light', 0xfff36a]]) {
		materials[name] = paint(name, color, { emissive: color, emissiveIntensity: 1, toneMapped: false }, style);
	}
	return materials;
}

function terrace(part, level, simple) {
	part.slab('slate', 0, 0.2, 0, 8, 0.4, 8);
	part.slab('slate', 0, 0.64, 0, 6.08, 0.48, 6.08);
	const count = simple ? 6 : 10;
	const pitch = 6 / count;
	for (let row = 0; row < count; row++) {
		for (let col = 0; col < count; col++) {
			part.box((row * 7 + col * 3) % 5 ? 'paving' : 'tile',
				-3 + pitch * (col + 0.5), 0.88, -3 + pitch * (row + 0.5), pitch - 0.012, 0.08, pitch - 0.012);
		}
	}
	part.sides(() => {
		for (let index = 0; index < 14; index++) {
			part.box(index % 3 ? 'tile' : 'paving', -3.25 + 0.5 * index, 0.355, 3.5, 0.485, 0.21, 0.99);
		}
		part.box('edge', 0, 0.89, 3.02, 6.08, 0.06, 0.04);
		for (const offset of [2.53, 2.73]) part.box('gold', 0, 0.924, offset, offset * 2, 0.014, 0.033);
		for (const height of [0.51, 0.81]) part.box('copper', 0, height, 3.045, 6.08, 0.028, 0.022);
		if (level >= 2) {
			part.box('slate', 2.59, 0.936, 2.59, 0.55, 0.02, 0.55, [0, Math.PI / 4, 0]);
			part.ring('gold', 2.59, 0.95, 2.59, 0.245, 0.031, flat);
			part.box('gold', 2.59, 0.95, 2.59, 0.21, 0.026, 0.21, [0, Math.PI / 4, 0]);
		}
		if (level >= 6) {
			for (let index = -5; index <= 5; index++) {
				const center = index * 0.5;
				part.box('gold', center, 0.926, 2.63, 0.094, 0.015, 0.094, [0, Math.PI / 4, 0]);
				part.box('copper', center, 0.66, 3.046, 0.145, 0.145, 0.02, [0, 0, Math.PI / 4]);
				if (!simple) for (const side of [-1, 1]) {
					part.box('copper', center + side * 0.15, 0.66, 3.046, 0.16, 0.034, 0.02);
					part.box('copper', center + side * 0.2, 0.66, 3.046, 0.034, 0.18, 0.02);
				}
			}
		}
	});
	return part.finish('ForgeBase');
}

function feet(part, level, simple) {
	for (let index = 0; index < 6; index++) {
		part.yaw.makeRotationY(Math.PI / 4 + index * TAU / 6);
		part.post('recess', 0, 1.04, 2.01, 0.44, 0.24, 0.44, 10);
		part.post('copper', 0, 1.19, 2.01, 0.44, 0.07, 0.38, 10);
		part.post('bronze', 0, 1.52, 2.01, 0.22, 0.61, 0.32, 8);
		part.rod('bronze', [0, 1.67, 2.02], [0, 2.3, 1.55], 0.36, 0.46);
		part.ball('copper', 0, 2, 2.04, 0.41, 0.48, 0.37);
		part.jewel('gold', 0, 1.55, 2.25, 0.14, 0.29, 0.1);
		if (level < 4) continue;
		part.ball('recess', 0, 1.87, 2.36, 0.21, 0.13, 0.09);
		part.jewel('gold', 0, 2.26, 2.36, 0.17, 0.27, 0.11);
		for (const side of [-1, 1]) {
			part.ball('bronze', side * 0.29, 2.2, 2.13, 0.145, 0.24, 0.15);
			part.rod('gold', [0, 2.13, 2.42], [side * 0.34, 2.32, 2.27], 0.085, 0.045);
			part.ball('recess', side * 0.15, 2.09, 2.37, 0.1, 0.068, 0.065);
			part.ball('gold', side * 0.1, 1.97, 2.4, 0.12, 0.084, 0.09);
			if (!simple) {
				part.ball('shine', side * 0.15, 2.1, 2.43, 0.038);
				part.rod('shine', [side * 0.14, 1.92, 2.45], [side * 0.12, 1.8, 2.46], 0.037, 0);
				part.curve('gold', [[side * 0.34, 2.16, 2.19], [side * 0.34, 1.92, 2.3],
					[side * 0.21, 1.73, 2.31], [side * 0.09, 1.78, 2.35]], 0.038);
			}
		}
		part.ball('recess', 0, 2.02, 2.47, 0.1, 0.057, 0.06);
	}
	return part.finish('BeastFeet');
}

function vessel(part, level, simple, studyDetail) {
	part.lathe('bronze', [[0, 1.57], [1, 1.57], [1.5, 1.81], [1.96, 2.32],
		[2.12, 2.66], [2.16, 3], [2.1, 3.34], [1.8, 3.68], [1.75, 3.98]], 60);
	for (const [height, radius] of [[1.83, 1.49], [2.65, 2.1], [3.48, 1.98], [3.71, 1.78]]) {
		part.ring('copper', 0, height, 0, radius, 0.062, flat);
	}
	if (level >= 3) {
		for (const [height, radius] of [[2.74, 2.13], [3.4, 2.05]]) {
			part.ring('gold', 0, height, 0, radius, simple ? 0.05 : 0.033, flat);
		}
	}
	if (level >= 5 && !studyDetail) {
		for (let index = 0; index < 10; index++) {
			part.yaw.makeRotationY(Math.PI / 4 + index * TAU / 10);
			for (const side of [-1, 1]) {
				const curl = [[0, -0.18], [0.31, -0.22], [0.54, -0.07], [0.48, 0.15],
					[0.27, 0.22], [0.12, 0.09], [0.21, -0.05], [0.34, 0.02]];
				const points = curl.map(([arc, elevation]) => {
					const radius = 2.19 - Math.abs(elevation + 0.07) * 0.17;
					return [side * radius * Math.sin(arc / 2.15), 3.08 + elevation, radius * Math.cos(arc / 2.15)];
				});
				part.curve('gold', points, simple ? 0.083 : 0.062, 20);
				if (!simple) part.ball('shine', ...points.at(-1), 0.071);
			}
			part.jewel('shine', 0, 3.07, 2.18, 0.088, 0.15, 0.085);
		}
	}
	if (level >= 8) {
		for (let index = 0; index < 32; index++) {
			part.yaw.makeRotationY(index * TAU / 32);
			part.jewel('copper', 0, 2.48, 2.025, 0.17, 0.21, 0.093);
			if (!simple) part.ball('gold', 0, 3.83, 1.76, 0.062);
		}
	}
	return part.finish('FurnaceBody');
}

function handles(part, level, simple) {
	for (const angle of [Math.PI / 4, Math.PI * 1.25]) {
		part.yaw.makeRotationY(angle);
		for (const side of [-1, 1]) {
			const path = [[1.86, 3.43], [2.34, 3.66], [2.53, 4.19], [2.39, 4.5], [2.04, 4.44], [1.8, 4.09]];
			part.curve('bronze', path.map(([radius, height]) => [side * radius, height, 0]), 0.151, 18);
			for (const face of [-1, 1]) {
				part.curve('gold', path.map(([radius, height]) => [side * radius, height, face * 0.13]), 0.042, 18);
			}
			part.post('gold', side * 2.42, 4.49, 0, 0.21, 0.14, 0.13, 8);
			if (level >= 7) {
				part.jewel('shine', side * 2.42, 4.59, 0, 0.13, 0.17);
				part.curve('copper', [[side * 2.05, 3.28, 0], [side * 2.36, 3.36, 0],
					[side * 2.71, 3.73, 0], [side * 2.76, 3.96, 0], [side * 2.59, 3.92, 0]], simple ? 0.095 : 0.078);
				part.ball('gold', side * 2.73, 3.96, 0, 0.107);
			}
		}
	}
	return part.finish('Handles');
}

function lip(part, level) {
	part.lathe('recess', [[1.74, 3.9], [1.94, 4.02], [1.94, 4.2], [1.6, 4.2], [1.58, 3.76]], 60);
	part.lathe('gold', [[1.945, 4.1], [1.945, 4.22], [1.88, 4.29], [1.65, 4.29], [1.6, 4.2]], 60);
	part.lathe('silk', [[1.59, 3.91], [1.56, 3.75], [0, 3.75]], 60);
	if (level >= 9) {
		part.ring('shine', 0, 4.29, 0, 1.84, 0.032, flat);
		part.ring('copper', 0, 4.04, 0, 1.94, 0.047, flat);
	}
	return part.finish('FurnaceMouth');
}

function fire(part, rise, level, simple) {
	function tongue(key, angle, offset, width, length, bend) {
		part.sheet(key, simple ? 8 : 16, simple ? 11 : 24, (across, along) => {
			const phase = across * Math.PI;
			const radius = width * (1 - along) ** 0.84 * (0.84 + 0.26 * Math.sin(along * 9)
				+ 0.11 * Math.sin(phase * 3 + along * 11));
			const wave = bend * Math.sin(along * 9 + angle) * along;
			const distance = offset * (1 + 0.2 * Math.sin(along * 6));
			return [
				distance * Math.sin(angle) + radius * Math.sin(phase) + wave,
				3.8 + rise * length * along,
				distance * Math.cos(angle) + radius * Math.cos(phase) - wave * 0.72,
			];
		});
	}
	tongue('silk', 0, 0, 1.01, 1, 0.31);
	for (let index = 0; index < 7; index++) {
		const angle = index * TAU / 7;
		const length = 0.54 + 0.23 * Math.sin(index * 4.2);
		tongue('silk', angle, 0.7, 0.49, length, 0.28);
		tongue('window', angle, 0.79, 0.49, length * 0.86, 0.22);
		if (level >= 10) tongue('light', angle, 0.91, 0.38, length * 0.56, 0.14);
	}
	tongue('window', 0.7, 0.35, 0.85, 0.89, 0.28);
	tongue('light', 0.7, 0.65, 0.59, 0.63, 0.2);
	const flames = part.finish('Flames');
	for (const mesh of flames.children) mesh.castShadow = false;
	return flames;
}

export function createFurnace(options = {}) {
	const settings = { ...furnaceDefaults, ...options };
	const { detail } = STYLES[settings.style];
	const simple = detail === 'simple';
	const materials = foundry(settings);
	const makePart = () => {
		const part = new Part(materials, detail);
		if (simple) {
			part.latheSegments = 56;
			part.ringSegments = 56;
			part.curveSegments = 11;
			part.facets = 8;
		} else {
			part.latheSegments = 60;
			part.ringSegments = 60;
			part.radial = 8;
		}
		return part;
	};
	const { girth, height, rise } = furnaceDimensions(settings);
	const { level } = settings;
	const model = new Group();
	model.name = 'FaithFurnace';
	model.scale.setScalar(0.25);
	model.add(terrace(makePart(), level, simple));
	const cauldron = new Group();
	cauldron.name = 'Cauldron';
	cauldron.scale.set(girth, height, girth);
	cauldron.position.y = FLOOR * (1 - height);
	cauldron.add(feet(makePart(), level, simple), vessel(makePart(), level, simple, settings.studyDetail),
		handles(makePart(), level, simple), lip(makePart(), level), fire(makePart(), rise, level, simple));
	const sparks = makePart();
	for (let index = 0; index < level + 8; index++) {
		const fraction = (index * 0.618) % 1;
		const radius = 1.62 - fraction * 0.67;
		const size = 0.026 + 0.025 * Math.sin(index * 3.7) ** 2;
		sparks.jewel(index % 3 ? 'window' : 'light', radius * Math.sin(index * 4), rise * (0.29 + fraction * 0.71),
			radius * Math.cos(index * 4), size, size * 2.3);
	}
	const embers = sparks.finish('Embers');
	embers.position.y = 3.8;
	cauldron.add(embers);
	model.add(cauldron);
	return model;
}
