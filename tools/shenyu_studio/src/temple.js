import { Group, Quaternion, SphereGeometry, Vector3 } from 'three';
import { Part } from './parts.js';
import { roof } from './roofs.js';
import { terrace } from './terrace.js';
import { hall } from './hall.js';
import { STYLES } from './styles.js';
import { paints } from './materials.js';

export const templeDefaults = {
	level: 5, palette: 'jade', curl: 65, span: 100, height: 100,
	azimuth: -38, strength: 100, glow: true, style: 'animation',
};

export const templeRanges = {
	level: [1, 5], curl: [0, 100], span: [94, 112], height: [90, 120],
	azimuth: [-180, 180], strength: [40, 160],
};

export function templeDimensions({ level, span, height, curl }) {
	const y = 1.495 + 3.505 * height / 100;
	const scale = span / 100;
	const lift = 0.24 + curl * 0.011;
	const roofs = [{ name: 'LowerRoof', y, rise: 2.25, width: 4.6 * scale, depth: 4.25 * scale, curl: lift }];
	if (level >= 3) {
		roofs.push({ name: 'UpperRoof', y: y + 2.9, rise: 2.35, width: 3.4 * scale, depth: 3.1 * scale, curl: lift });
	}
	const apex = roofs.at(-1).y + roofs.at(-1).rise;
	return { y, roofs, apex, focus: apex + (level >= 4 ? 1.63 : 1.05) };
}

export function haloRotation(seconds) {
	return new Quaternion().setFromAxisAngle(new Vector3(0, 1, 0), Math.PI / 6)
		.multiply(new Quaternion().setFromAxisAngle(new Vector3(0, 0, 1), seconds * Math.PI / 12));
}

export function templeFrame(settings) {
	const { roofs, focus } = templeDimensions(settings);
	const width = 201.6;
	const below = 48 + 12;
	const vertical = 32 * Math.SQRT2 * Math.cos(Math.PI / 6) / 4;
	const tips = roofs.map(roof => (roof.y + roof.curl + 0.86) * vertical
		+ (roof.width + roof.depth + 0.48) * 4 + 4);
	const above = Math.ceil(Math.max((focus * vertical + below * 0.1) / 0.9, ...tips));
	return { width, height: above + below, below, scale: 5 };
}

export function templeLights(settings) {
	const { focus, y } = templeDimensions(settings);
	const lights = [];
	if (settings.level >= 4) lights.push([0, focus, 0, 0.79]);
	if (settings.level >= 2) {
		for (const x of [-4.94, 4.94]) {
			for (const z of [-4.94, 4.94]) lights.push([x, 1.99, z, 0.61]);
		}
	}
	for (const x of [-1.42, 1.42]) {
		for (const z of [-3.47, 3.47]) lights.push([x, y - 1.06, z, 0.51]);
	}
	return lights;
}

function finial(materials, level, y, detail) {
	const low = detail !== 'full';
	const simple = detail === 'simple';
	const p = new Part(materials, detail);
	for (const [key, dy, r, height, top] of [
		['rim', 0.26, 0.37, 0.18, 0.32], ['shine', 0.38, 0.4, 0.08, 0.38],
		['gold', 0.61, 0.23, 0.39, 0.084], ['shine', 0.8, 0.15, 0.14, 0.21],
	]) p.post(key, 0, y + dy, 0, r, height, top, 8);
	if (level < 4) {
		p.jewel('gold', 0, y + 1.05, 0, 0.18, 0.39);
	} else {
		const spokes = simple ? 4 : low ? 6 : 8;
		for (let i = 0; i < spokes; i++) {
			const a = i * Math.PI * 2 / spokes;
			p.rod('gold', [0, y + 0.74, 0], [0.53 * Math.sin(a), y + 1.19, 0.53 * Math.cos(a)], 0.147, 0);
		}
		const pearl = new SphereGeometry(0.39, simple ? 14 : 24, simple ? 9 : 16);
		p.put('light', pearl, [0, y + 1.63, 0]);
		pearl.dispose();
	}
	const crown = p.finish('Crown');
	if (level >= 5) {
		const ring = new Part(materials, detail);
		ring.ringSegments = simple ? 28 : 56;
		ring.ring('shine', 0, 0, 0, 0.82, 0.034);
		ring.ring('gold', 0, 0, 0, 0.97, 0.019);
		if (!simple) ring.ring('gold', 0, 0, 0, 0.64, 0.025, [1.22, 0, 0.34]);
		for (let i = 0; i < 24; i += simple ? 8 : low ? 4 : 1) {
			const u = Math.cos(i * Math.PI / 12), v = Math.sin(i * Math.PI / 12);
			const length = i % 6 === 0 ? 1.31 : i % 3 === 0 ? 1.1 : 0.97;
			ring.rod('shine', [u * 0.84, v * 0.84, 0], [u * length, v * length, 0], i % 3 ? 0.018 : 0.084, 0.006);
			if (!(i % 6)) ring.ball('light', u * 0.9, v * 0.9, 0, 0.075);
		}
		const halo = ring.finish('Halo');
		halo.rotation.y = Math.PI / 6;
		halo.position.y = y + 1.63;
		crown.add(halo);
	}
	return crown;
}

export function createTemple(options = {}) {
	const settings = { ...templeDefaults, ...options };
	const { level, palette } = settings;
	const style = STYLES[settings.style] ? settings.style : 'animation';
	const { detail, lineScale = 1 } = STYLES[style];
	const model = new Group();
	model.name = 'MainTemple';
	model.scale.setScalar(0.25);
	const materials = paints(palette, style);
	const { y, roofs, apex } = templeDimensions(settings);
	model.add(terrace(materials, level, detail), hall(materials, 1.495, y, false, level, detail, STYLES[style]));
	if (level >= 3) model.add(hall(materials, y + 0.78, roofs[1].y, true, level, detail, STYLES[style]));
	for (const spec of roofs) model.add(roof(materials, spec, detail, lineScale, settings.studyDetail));
	model.add(finial(materials, level, apex, detail));
	return model;
}
