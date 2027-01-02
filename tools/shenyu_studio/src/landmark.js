import { DoubleSide, Group, Quaternion, SphereGeometry, Vector3 } from 'three';
import { Part, paint } from './parts.js';
import { paints } from './materials.js';
import { STYLES } from './styles.js';
import definitions from '../../../data/buildings.json' with { type: 'json' };

export const flat = [Math.PI / 2, 0, 0];
export const turn = Math.PI * 2;
const globe = new SphereGeometry(1, 32, 20);

export function sphere(part, key, height, radius, stretch = 1) {
	part.put(key, globe, [0, height, 0], [radius, radius * stretch, radius]);
}

export function radial(part, count, draw, start = 0) {
	for (let index = 0; index < count; index++) {
		part.yaw.makeRotationY(start + turn * index / count);
		draw(index);
	}
	part.yaw.identity();
}

export function seal(part, radius, height, key, count = 16) {
	for (const offset of [0, 0.28]) part.ring(key, 0, height, 0, radius - offset, 0.031, flat);
	radial(part, count, index => {
		part.box(key, 0, height, radius - 0.14, index % 2 ? 0.17 : 0.32, 0.038, 0.12);
		part.jewel(key, 0, height, radius - 0.49, 0.12, 0.037, index % 2 ? 0.17 : 0.3);
	});
}

export function stairs(part, width, start, bottom, rise, run, steps) {
	for (let index = 0; index < steps; index++) {
		const height = rise * (steps - index) / steps;
		part.slab('ivory', 0, bottom + height / 2, start + run * (index + 0.5) / steps,
			width, height, run / steps);
	}
	for (const sign of [-1, 1]) {
		const side = sign * (width / 2 + 0.075);
		part.rod('gold', [side, bottom + rise + 0.16, start], [side, bottom + 0.14, start + run], 0.09);
		part.post('wood', side, bottom + rise / 2, start, 0.15, rise + 0.32);
		part.ball('shine', side, bottom + rise + 0.23, start, 0.14);
	}
}

function terrace(part, width, depth, level, dark) {
	part.slab('slate', 0, 0.13, 0, width, 0.26, depth);
	part.slab('gold', 0, 0.28, 0, width - 0.04, 0.055, depth - 0.04);
	part.slab(dark ? 'night' : 'stone', 0, 0.36, 0, width - 0.06, 0.11, depth - 0.06);
	for (let row = 0; row < width; row++) {
		for (let col = 0; col < depth; col++) {
			const accent = (row * 7 + col * 3) % 5 === 0;
			part.box(dark ? (accent ? 'slate' : 'blueStone') : (accent ? 'marble' : 'ivory'),
				row - width / 2 + 0.5, 0.455, col - depth / 2 + 0.5, 0.982, 0.09, 0.982);
		}
	}
	part.sides((side, front) => {
		const span = front ? width : depth;
		const edge = (front ? depth : width) / 2;
		part.box('gold', 0, 0.51, edge - 0.26, span - 0.42, 0.03, 0.088);
		if (level >= 2) {
			part.box('gold', 0, 0.51, edge - 0.47, span - 0.88, 0.03, 0.034);
			for (let index = 1; index < span; index++) {
				part.box('gold', index - span / 2, 0.516, edge - 0.36, 0.14, 0.036, 0.14, [0, Math.PI / 4, 0]);
			}
		}
		if (level >= 3) {
			const corner = span / 2 - 0.56;
			part.box('wood', corner, 0.54, edge - 0.56, 0.63, 0.08, 0.63);
			part.post('gold', corner, 0.61, edge - 0.56, 0.3, 0.09, 0.22, 8);
			part.jewel('shine', corner, 0.68, edge - 0.56, 0.16, 0.085);
		}
	});
	return part.finish('Foundation');
}

function finishes(style, palette, special) {
	const materials = paints(palette, style);
	const colors = {
		marble: 0xcbbda8, night: 0x191731, blueStone: 0x444575, silver: 0xbae3ed,
		indigo: 0x272263, red: 0x8f2021, ink: 0x241c25, brass: 0x9e5424, ...special,
	};
	for (const [key, color] of Object.entries(colors)) materials[key] = paint(key, color, {}, style);
	for (const [key, color] of [['ice', 0x50eaff], ['arc', 0x6553ff], ['star', 0xd6ffff]]) {
		materials[key] = paint(key, color, { emissive: color, emissiveIntensity: 0.72, side: DoubleSide }, style);
	}
	for (const [key, color, opacity] of [['veil', 0x40bbfc, 0.22], ['ray', 0xffed89, 0.34]]) {
		materials[key] = paint(key, color, { side: DoubleSide, transparent: true, opacity,
			depthWrite: false, emissive: color, emissiveIntensity: 0.5 }, style);
	}
	return materials;
}

export function landmark(id, spec, assemble) {
	const definition = definitions.buildings.find(entry => entry.id === id);
	const { size, max_level: maxLevel, name } = definition;
	const width = 4 * size.x;
	const depth = 4 * size.y;
	const defaults = { level: maxLevel, height: 100, palette: spec.palette ?? 'jade',
		azimuth: -28, strength: 100, glow: true, style: 'animation' };
	const axis = spec.vertical ? new Vector3(0, 0, 1) : new Vector3(0, 1, 0);
	const dimensions = (options = {}) => {
		const scale = (options.height ?? 100) / 100;
		return { scale, apex: 0.5 + (spec.top - 0.5) * scale, focus: 0.5 + (spec.focus - 0.5) * scale };
	};
	return {
		id, name, footprint: [size.x, size.y], defaults, dimensions,
		shapeLabel: '建筑形制', controls: [{ key: 'height', label: spec.label }],
		ranges: { level: [1, maxLevel], height: [90, 115], azimuth: [-180, 180], strength: [40, 160] },
		create(options = {}) {
			const settings = { ...defaults, ...options };
			const { style, palette, level } = settings;
			const simple = style === 'cel';
			const materials = finishes(style, palette, spec.colors);
			const make = () => {
				const part = new Part(materials, STYLES[style].detail);
				part.latheSegments = simple ? 32 : 48;
				part.ringSegments = simple ? 32 : 48;
				part.largeRingSegments = 48;
				part.facets = simple ? 16 : 40;
				part.curveSegments = simple ? 16 : 48;
				return part;
			};
			const root = new Group();
			root.name = spec.name;
			root.scale.setScalar(0.25);
			const body = new Group();
			body.name = spec.name + 'Structure';
			body.scale.y = dimensions(settings).scale;
			body.position.y = 0.5 * (1 - body.scale.y);
			const motion = make();
			assemble({ make, body, motion, level, simple, materials, settings });
			const pivot = motion.finish(spec.motion);
			pivot.position.y = spec.focus;
			body.add(pivot);
			root.add(terrace(make(), width, depth, level, spec.dark), body);
			return root;
		},
		frame(settings) {
			const below = (width + depth) * 2 + 8;
			const above = Math.ceil(Math.max(below + 5, dimensions(settings).apex * Math.sqrt(96) + spec.pad));
			return { width: (width + depth) * 8.4, height: above + below, below, scale: 5 };
		},
		lights: settings => [[0, dimensions(settings).focus, 0, spec.glow ?? 0.45]],
		animation: {
			object: spec.motion, clip: spec.motion + 'Turn', times: [0, 4, 8, 12, 16],
			rotation: seconds => new Quaternion().setFromAxisAngle(axis, seconds * turn / 16),
		},
		view: {
			camera: [4.4, 5.8, 8], target: [0, Math.max(0.2, spec.top / 8 - 0.24), 0],
			radius: spec.radius, portraitRadius: Math.max(spec.radius, Math.hypot(width, depth) * 0.15),
		},
	};
}
