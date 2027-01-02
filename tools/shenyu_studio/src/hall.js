import { Part } from './parts.js';

function pillar(p, x, z, floor, top, upper, low, simple) {
	const r = (upper ? 0.105 : 0.165) * (low ? 1.18 : 1);
	p.post('lacquer', x, (floor + top) / 2, z, r, top - floor, r * 0.88);
	const bands = simple ? [
		[floor + 0.14, 1.36, 'stone'], [top - 0.58, 1.24, 'gold'],
	] : low ? [
		[floor + 0.10, 1.46, 'stone'], [floor + 0.29, 1.2, 'gold'],
		[top - 0.68, 1.18, 'gold'], [top - 0.48, 1.32, 'rim'],
	] : [
		[floor + 0.08, 1.63, 'stone'], [floor + 0.21, 1.38, 'gold'],
		[floor + 0.34, 1.18, 'rim'], [floor + 0.43, 1.1, 'shine'],
		[top - 0.73, 1.08, 'gold'], [top - 0.56, 1.26, 'rim'],
	];
	for (const [y, size, key] of bands) p.post(key, x, y, z, r * size, low ? 0.16 : 0.115);
	// 逐级挑出的斗拱与檐下横梁。
	for (let i = 0; i < (simple ? 1 : low ? 2 : 3); i++) {
		const key = ['gold', 'lacquer', 'teal'][i];
		const span = r * (3 + 1.55 * i);
		p.box(key, x, top - 0.47 + i * (low ? 0.18 : 0.135), z, span, low ? 0.17 : 0.13, r * 2);
		p.box(key, x, top - 0.41 + i * (low ? 0.18 : 0.135), z + r * i, r * 1.85, low ? 0.16 : 0.12, span);
	}
}

function lantern(p, x, y, z, r) {
	p.post('gold', x, y + r * 2, z, 0.017, r * 2.5);
	p.ball('silk', x, y, z, r, r * 1.24);
	for (const sign of [-1, 1]) {
		p.post('gold', x, y + sign * r * 1.12, z, r * 0.57, 0.08);
		p.post('shine', x, y + sign * r * 0.59, z, r * 0.9, 0.027);
	}
	p.post('lacquer', x, y - r * 2, z, 0.068, r * 1.48, 0.024);
}

export function hall(materials, floor, top, upper, level, detail = 'full', { lineScale = 1, clearEntry = false } = {}) {
	const low = detail !== 'full';
	const simple = detail === 'simple';
	const p = new Part(materials, detail);
	if (simple) p.facets = upper ? 8 : 12;
	const xRadius = upper ? 1.94 : 3.12;
	const zRadius = upper ? 1.65 : 2.72;
	const height = top - floor;
	p.box('wood', 0, floor + height / 2, 0, xRadius * 2 - 0.62, height, zRadius * 2 - 0.62);
	p.sides((i, front) => {
		const w = front ? xRadius : zRadius;
		const z = front ? zRadius : xRadius;
		const panels = simple ? (upper ? 1 : 3) : (upper ? 3 : 5);
		const step = (w - 0.32) * 2 / panels;
		for (let j = 0; j < panels; j++) {
			const x = (j - Math.floor(panels / 2)) * step;
			const door = front && x === 0 && !upper;
			const entry = door && clearEntry;
			const sill = floor + (entry ? 0.12 : upper ? 0.26 : 0.62);
			const lintel = top - (upper ? 0.63 : 0.78);
			const y = (sill + lintel) / 2, h = lintel - sill;
			p.box('lacquer', x, y, z - 0.305, step - 0.04, h + 0.23, 0.11);
			p.box(door ? 'wood' : 'window', x, y, z - 0.24,
				simple && !door ? step * 0.56 : step * 0.82, simple && !door ? h * 0.62 : h, 0.04);
			for (const s of [-1, 1]) {
				p.box('gold', x, y + s * h / 2, z - 0.194, step * 0.9, low ? 0.085 * lineScale : 0.051, low ? 0.1 : 0.07);
				if (!simple) p.box('gold', x + s * step * 0.41, y, z - 0.194, low ? 0.08 : 0.05, h, low ? 0.075 : 0.047);
			}
			if (door) {
				if (entry) p.box('gold', 0, sill - 0.06, z - 0.16, step * 0.9, 0.12, 0.23);
				else p.box('lacquer', x, y - 0.25, z - 0.19, low ? 0.085 : 0.046, h + 0.44, low ? 0.075 : 0.045);
				if (low) {
					p.ring('shine', 0, sill + (entry ? 0.92 : 0.42), z - 0.12, 0.14, 0.043 * lineScale);
				} else {
					for (const s of [-1, 1]) {
						p.ring('shine', s * 0.15, sill + 0.31, z - 0.14, 0.09, 0.021);
						for (let k = 0; k < 5; k++) p.ball('gold', s * 0.32, sill + k * 0.26, z - 0.18, 0.045);
					}
				}
			} else {
			if (!simple) for (const k of low ? [0] : [-1, 0, 1]) {
					p.box('wood', x + k * step * 0.21, y, z - 0.204, low ? 0.075 : 0.039, h, low ? 0.065 : 0.035);
					p.box('wood', x, y + k * h * 0.31, z - 0.195, step * 0.85, low ? 0.075 : 0.038, low ? 0.07 : 0.042);
				}
				if (!simple) {
					p.box('rim', x, y, z - 0.16, 0.24, 0.24, 0.047, [0, 0, Math.PI / 4]);
					p.jewel('gold', x, y, z - 0.122, 0.12, 0.12, 0.05);
				}
			}
		}

		// 正背面各自生成两根角柱，侧面只补开间柱，门洞中心留空。
		const columns = !upper && clearEntry
			? (front ? [-1, -1/3, 1/3, 1] : [-1/3, 1/3])
			: simple ? (upper ? [-1, 1] : [-1, 0, 1])
			: upper ? [-1, -0.33, 0.33] : [-1, -0.70, -0.33, 0.33, 0.70];
		for (const fraction of columns) pillar(p, w * fraction, z, floor, top, upper, low, simple);
		for (const [key, dy, h, d] of [
			['gold', -0.67, 0.056, 0.26], ['rim', -0.52, 0.22, 0.23],
			['gold', -0.4, 0.054, 0.45], ['wood', -0.2, 0.32, 0.62],
		]) p.box(key, 0, top + dy, z, 2 * w + 0.45, low ? Math.max(h, 0.09) * lineScale : h, d);
		for (let k = 0; k <= 16; k += simple ? 8 : low ? 2 : 1) {
			const x = (k - 8) * w / 8;
			p.box('lacquer', x, top - 0.13, z + 0.48, low ? 0.16 : 0.1, low ? 0.2 : 0.16, 1.35, [0.04, 0, 0]);
			p.box('gold', x, top - 0.155, z + 1.15, low ? 0.18 : 0.103, low ? 0.17 : 0.115, low ? 0.08 : 0.04);
		}
		if (upper) {
			p.box('rim', 0, floor + 0.05, z, 2 * w + 0.5, 0.24, 0.54);
			p.box('gold', 0, floor + 0.17, z, 2 * w + 0.5, 0.068, 0.55);
		}
		if (front && !upper) {
			p.box('gold', 0, top - 0.86, z + 0.37, 1.79, 0.68, 0.19);
			p.box('rim', 0, top - 0.86, z + 0.49, 1.68, 0.55, 0.08);
			if (!simple) {
				p.ring('shine', 0, top - 0.86, z + 0.55, 0.21, 0.025);
				p.jewel('light', 0, top - 0.86, z + 0.54, 0.1, 0.18, 0.06);
			}
			for (const sign of [-1, 1]) {
				if (!simple) p.box('gold', sign * 0.5, top - 0.86, z + 0.55, 0.37, 0.037, 0.05);
				lantern(p, sign * 1.42, top - 1.06, z + 0.75, 0.19);
			}
		}
		if (level >= 4 && !upper) {
			for (const sign of [-1, 1]) {
				const x = sign * (w - 0.52), y = top - 1.57, f = z + 0.68;
				if (!simple) p.box('gold', x, top - 0.37, f, 0.76, 0.062, 0.075);
				p.box('banner', x, y, f, simple ? 0.66 : 0.54, 2.36, 0.046);
				if (!simple) for (const s of [-1, 1]) {
					p.box('shine', x + s * 0.24, y, f + 0.03, 0.032, 2.37, 0.02);
					p.box('gold', x, y + s, f + 0.036, 0.5, 0.048, 0.025);
				}
				p.jewel('shine', x, y + 0.25, f + 0.03, simple ? 0.28 : 0.2, simple ? 0.62 : 0.48, 0.035);
				if (!simple) {
					p.jewel('banner', x, y + 0.25, f + 0.053, 0.11, 0.27, 0.022);
					p.jewel('gold', x, y - 1.17, f, 0.27, 0.29, 0.05);
				}
			}
		}
	});
	return p.finish(upper ? 'UpperHall' : 'MainHall');
}
