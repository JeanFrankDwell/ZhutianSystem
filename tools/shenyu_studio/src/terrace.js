import { Part } from './parts.js';

function lamp(p, x, y, z, simple) {
	const tier = (key, dy, r, h, top) => p.post(key, x, y + dy, z, r, h, top, 8);
	if (simple) {
		tier('stone', 0.11, 0.5, 0.22, 0.4);
		tier('rim', 0.53, 0.39, 0.5, 0.28);
		tier('gold', 0.8, 0.36, 0.12, 0.44);
	} else {
		tier('stone', 0.11, 0.49, 0.22, 0.4);
		tier('gold', 0.27, 0.42, 0.12, 0.42);
		tier('rim', 0.53, 0.36, 0.40, 0.24);
		tier('gold', 0.74, 0.32, 0.12, 0.43);
		tier('shine', 0.84, 0.44, 0.08, 0.44);
		tier('wood', 0.92, 0.32, 0.1, 0.26);
	}
	p.ball('light', x, y + 1.13, z, 0.22, 0.3);
	p.jewel('light', x, y + 1.44, z, 0.13, 0.32);
	if (!simple) for (let i = 0; i < 6; i++) {
		const u = Math.sin(i * Math.PI / 3), v = Math.cos(i * Math.PI / 3);
		p.rod('gold', [x + u * 0.24, y + 0.83, z + v * 0.24],
			[x + u * 0.39, y + 1.24, z + v * 0.39], 0.093, 0.008);
	}
}

function railing(p, from, to, z, count, low, simple) {
	if (simple) {
		const mid = (from + to) / 2, span = to - from;
		p.box('stone', mid, 0.9, z, span, 0.44, 0.18);
		p.box('ivory', mid, 1.27, z, span, 0.14, 0.26);
		for (const x of [from, to]) {
			p.box('stone', x, 1.0, z, 0.32, 0.9, 0.32);
			p.box('ivory', x, 1.48, z, 0.42, 0.16, 0.42);
		}
		return;
	}
	const span = (to - from) / count;
	for (let i = 0; i <= count; i++) {
		const x = from + span * i;
		p.box('stone', x, 1.01, z, low ? 0.26 : 0.19, low ? 0.9 : 0.76, low ? 0.26 : 0.19);
		p.box('ivory', x, 1.4, z, low ? 0.32 : 0.26, low ? 0.16 : 0.10, low ? 0.32 : 0.26);
		p.post('gold', x, 1.52, z, low ? 0.18 : 0.145, low ? 0.22 : 0.17, 0.034, 4);
		if (!i) continue;
		p.box('stone', x - span / 2, 0.83, z, span, low ? 0.25 : 0.19, low ? 0.16 : 0.11);
		p.box('ivory', x - span / 2, 1.25, z, span, low ? 0.16 : 0.11, low ? 0.19 : 0.14);
		p.box('gold', x - span / 2, 1.13, z, span, low ? 0.07 : 0.04, low ? 0.12 : 0.08);
		if (!low) p.box('stone', x - span / 2, 1, z, 0.11, 0.33, 0.12);
	}
}

export function terrace(materials, level, detail = 'full') {
	const low = detail !== 'full';
	const simple = detail === 'simple';
	const p = new Part(materials, detail);
	// 台基各层以地面为原点，底层尺寸 12 × 12（每格四个建模单位）。
	for (const [key, bottom, top, side] of [
		['slate', 0, 0.25, 12], ['stone', 0.25, 0.34, 11.91], ['rim', 0.34, 0.54, 11.7],
		['gold', 0.54, 0.58, 11.82], ['ivory', 0.58, 0.7, 11.96], ['stone', 0.70, 0.74, 11.74],
	]) p.slab(key, 0, (bottom + top) / 2, 0, side, top - bottom, side);

	for (const [key, y, w, h, depth] of [
		['slate', 0.83, 4.26, 0.18, 3.91], ['gold', 0.95, 4.21, 0.065, 3.86],
		['stone', 1.13, 4.1, 0.31, 3.75], ['slate', 1.32, 4.18, 0.09, 3.83],
		['ivory', 1.42, 4.26, 0.14, 3.91], ['gold', 1.49, 4.05, 0.025, 3.7],
		['slate', 1.5, 3.99, 0.026, 3.64],
	]) p.slab(key, 0, y, 0, w * 2, h, depth * 2);

	p.sides((i, front) => {
		const tileCount = simple ? 5 : low ? 7 : 11;
		const tileHalf = simple ? 4.5 : low ? 4.7 : 5;
		const tileWidth = simple ? 2.25 : low ? 1.52 : 0.983;
		for (let tile = 0; tile < tileCount; tile++) {
			const k = tileCount === 1 ? 0 : -tileHalf + tile * tileHalf * 2 / (tileCount - 1);
			p.box('slate', k, 0.75, 5.01, tileWidth, 0.16, 0.94);
			if (!simple) p.box('stone', k, 0.84, 5.01, tileWidth * 0.94, 0.055, 0.91);
			p.box('slate', k, 0.435, 5.858, tileWidth * 0.88, simple ? 0.2 : 0.14, 0.04);
			if (!simple) p.jewel('gold', k, 0.435, 5.88, 0.15, 0.08, 0.03);
		}
		if (!simple) for (const line of low ? [5.05] : [4.48, 5.53]) {
			p.box('gold', 0, 0.75, line, line * 2, 0.028, 0.058);
		}
		if (level >= 2) lamp(p, 4.94, 0.77, 4.94, simple);
		if (front) {
			railing(p, -4.18, -1.95, 5.55, 2, low, simple);
			railing(p, 1.95, 4.18, 5.55, 2, low, simple);
		} else {
			railing(p, -4.18, 4.18, 5.55, low ? 5 : 7, low, simple);
		}

		for (const k of simple ? [-3, 0, 3] : [-3, -2, -1, 0, 1, 2, 3]) {
			p.box('stone', k * 1.13, 1.52, front ? 3.16 : 3.53, 1.106, 0.024, 0.9);
		}
		const len = front ? 4.03 : 3.68, z = front ? 3.75 : 4.1;
		if (simple) {
			p.box('slate', 0, 1.14, z, len * 1.86, 0.23, 0.05);
			p.box('gold', 0, 1.16, z + 0.035, len * 1.52, 0.06, 0.045);
		} else {
			for (const k of [-3, -2, -1, 0, 1, 2, 3]) {
				p.box('slate', k * len / 3.5, 1.14, z, 0.9, 0.23, 0.034);
				p.box('gold', k * len / 3.5, 1.14, z + 0.025, 0.7, 0.05, 0.03);
			}
		}
		if (!front) return;
		// 正背两道玉阶及两侧鎏金斜栏。
		for (const k of simple ? [0, 2, 4, 6] : low ? [0, 1, 3, 5, 7] : [0, 1, 2, 3, 4, 5, 6, 7]) {
			p.slab('stone', 0, 0.79 + k * 0.09, 5.68 - k * 0.26, 2.88, 0.13, 0.275);
			if (k === 6 || !simple) p.box('ivory', 0, 0.85 + k * 0.09, 5.803 - k * 0.26, 2.89, 0.04, 0.04);
		}
		for (const sign of [-1, 1]) {
			const x = sign * 1.58;
			p.box('stone', x, 1.19, 4.82, 0.31, 0.48, 2.22, [0.333, 0, 0]);
			p.box('gold', x, 1.43, 4.88, 0.14, 0.053, 2.27, [0.333, 0, 0]);
			for (const [y, depth] of [[1.02, 5.69], [1.66, 3.79]]) {
				p.box('ivory', x, y, depth, 0.39, 0.62, 0.39);
				if (simple) {
					p.box('gold', x, y + 0.38, depth, 0.42, 0.16, 0.42);
				} else {
					p.post('gold', x, y + 0.35, depth, 0.28, 0.14, 0.18, 8);
					p.ball('shine', x, y + 0.49, depth, 0.14);
				}
			}
		}
	});
	return p.finish('Terrace');
}
