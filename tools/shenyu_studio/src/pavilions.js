import { landmark, radial, stairs, flat } from './landmark.js';
import { roof } from './roofs.js';

function storey(part, width, depth, floor, height, level, library, entrance) {
	const center = floor + height / 2;
	const sides = part.detail === 'simple' ? 12 : 10;
	part.box(library ? 'ivory' : 'red', 0, center, 0, width * 2, height, depth * 2);
	part.sides((side, front) => {
		const extent = front ? width : depth;
		const edge = front ? depth : width;
		const bays = front ? 3 : 2;
		const pitch = extent * 2 / bays;
		for (const altitude of [floor + 0.14, floor + height - 0.14]) {
			part.box('wood', 0, altitude, edge, extent * 2 + 0.38, 0.28, 0.23);
			part.box('gold', 0, altitude, edge + 0.12, extent * 2 + 0.4, 0.055, 0.04);
		}
		for (let index = 0; index < bays; index++) {
			const left = index * pitch - extent;
			const offset = left + pitch / 2;
			part.post('lacquer', left, center, edge, 0.135, height, 0.132, sides);
			for (const altitude of [floor + 0.17, floor + height - 0.24]) {
				part.post('gold', left, altitude, edge, 0.195, 0.21, 0.195, part.detail === 'simple' ? sides : 8);
			}
			if (entrance && side === 0 && index === 1) {
				part.box('ink', offset, center, edge + 0.05, pitch - 0.22, height - 0.18, 0.17);
				for (const sign of [-1, 1]) {
					const door = sign * pitch * 0.192;
					part.box('red', door, center, edge + 0.15, pitch * 0.36, height - 0.28, 0.1);
					part.box('gold', sign * 0.046, center, edge + 0.23, 0.055, height - 0.3, 0.05);
					part.ring('gold', door * 0.48, center, edge + 0.24, 0.095, 0.024);
				}
				part.box('gold', 0, floor + height - 0.11, edge + 0.17, pitch, 0.43, 0.12);
				part.box('roof', 0, floor + height - 0.11, edge + 0.25, pitch - 0.11, 0.31, 0.08);
				part.jewel('shine', 0, floor + height - 0.11, edge + 0.3, 0.17, 0.14);
				continue;
			}
			part.box('wood', offset, center, edge + 0.04, pitch * 0.77, height * 0.73, 0.14);
			part.box(library ? 'ice' : 'window', offset, center, edge + 0.13, pitch * 0.64, height * 0.61, 0.06);
			for (const sign of [-1, 0, 1]) {
				part.box('wood', offset + pitch * sign * 0.18, center, edge + 0.18, 0.05, height * 0.62, 0.046);
				if (level >= 2) part.box('brass', offset, center + sign * height * 0.19, edge + 0.18, pitch * 0.66, 0.052, 0.06);
			}
			if (level >= 4) part.box('gold', offset, center, edge + 0.21, 0.2, 0.2, 0.05, [0, 0, Math.PI / 4]);
		}
	});
}

function pavilion(context, library) {
	const { make, body, motion, level, simple, materials } = context;
	const part = make();
	const width = library ? 3.05 : 2.07;
	const top = library ? 8.4 : 6.94;
	const upper = library ? 1.51 : 1.22;
	const floor = library ? 4.65 : 4.01;
	const lower = library ? 3.58 : 3.23;
	const depth = library ? 1.66 : 1.58;
	for (const [key, height, breadth, thickness] of [
		['slate', 0.65, 0.57, 0.3], ['brass', 0.88, 0.42, 0.16], ['ivory', 1.06, 0.56, 0.2],
	]) part.box(key, 0, height, 0, (width + breadth) * 2, thickness, (depth + breadth) * 2);
	stairs(part, 1.68, depth + 0.51, 0.5, 0.66, 1.29, 4);
	storey(part, width, depth, 1.16, lower - 1.16, level, library, true);
	storey(part, upper, upper, floor - 0.56, top - floor - 1.04, level, library, false);
	const eaves = (name, height, rise, span, reach) => {
		const canopy = roof(materials, { name, y: height, rise, width: span, depth: reach, curl: 0.52 },
			part.detail, simple ? 1.15 : 1, context.settings.studyDetail);
		canopy.scale.y = 0.76;
		canopy.position.y = height * 0.24;
		body.add(canopy);
	};
	eaves('FirstEaves', lower, 1.52, width + 0.83, depth + 0.84);
	eaves('UpperEaves', top - 1.6, 2.1, upper + 0.73, upper + 0.73);
	if (library) {
		for (const sign of [-1, 1]) {
			part.box('roof', sign * 4.43, 0.55, 0, 1.0, 0.08, 6.27);
			for (let index = -3; index <= 3; index++) {
				part.box('ice', sign * 4.43, 0.61, index * 0.83, 0.36, 0.035, 0.36, [0, Math.PI / 4, 0]);
			}
		}
		part.post('gold', 0, top + 0.32, 0, 0.39, 0.51, 0.23);
		part.jewel('ice', 0, top + 1.24, 0, 0.4, 0.89);
		radial(motion, 3, () => {
			motion.box('ivory', 0, 0, 3.43, 1.13, 1.66, 0.084);
			for (const sign of [-1, 1]) {
				motion.rod('gold', [-0.74, sign * 0.82, 3.43], [0.74, sign * 0.82, 3.43], 0.103);
				motion.jewel('ice', 0, sign * 0.52, 3.49, 0.088, 0.13);
			}
			motion.ring('brass', 0, 0, 3.48, 0.31, 0.04);
			motion.jewel('teal', 0, 0, 3.49, 0.19, 0.28, 0.055);
		}, 0.61);
	} else {
		part.ball('gold', 0, top + 0.42, 0, 0.35);
		part.jewel('shine', 0, top + 0.85, 0, 0.16, 0.33);
		part.sides(() => {
			for (const offset of [-2.6, -1.6, 1.6, 2.6]) {
				const pile = Math.abs(offset) > 2 ? level : 2;
				for (let coin = 0; coin < pile; coin++) {
					part.post(coin % 2 ? 'shine' : 'gold', offset, 0.61 + coin * 0.098, 3.09, 0.31, 0.089, 0.31, 12);
				}
				part.box('brass', offset, 0.665 + (pile - 1) * 0.098, 3.09, 0.16, 0.03, 0.16);
			}
		});
		radial(motion, 5, () => {
			motion.ring('gold', 0, 0, 3.19, 0.25, 0.112);
			motion.ring('shine', 0, 0, 3.27, 0.27, 0.032);
		});
	}
	if (level >= 3) for (const sign of [-1, 1]) {
		part.post('gold', sign * 1.28, 1.57, 2.16, 0.072, 0.88);
		part.ball('silk', sign * 1.28, 2.02, 2.16, 0.21, 0.28);
		part.post('gold', sign * 1.28, 2.31, 2.16, 0.21, 0.07);
	}
	if (level >= 5) part.ring('shine', 0, top + 0.5, 0, 0.56, 0.05, flat);
	body.add(part.finish(library ? 'Archive' : 'Vault'));
}

export const laboratory = landmark('system_lab', {
	name: 'SystemLab', label: '楼阁高度', top: 10.53, pad: 9, radius: 2.19, focus: 6.43, motion: 'Scrolls',
}, context => pavilion(context, true));

export const treasury = landmark('celestial_treasury', {
	name: 'CelestialTreasury', label: '宝阁高度', palette: 'sun', top: 8.12, pad: 12,
	radius: 1.72, focus: 5.04, motion: 'Coins',
}, context => {
	if (context.settings.palette === 'sun') {
		context.materials.roof.color.setHex(0x8f2013);
		context.materials.tile.color.setHex(0xd84021);
		context.materials.teal.color.setHex(0xff6828);
	}
	pavilion(context, false);
});
