import { Part } from './parts.js';
import { Float32BufferAttribute } from 'three';

// 将瓦片下的阴影和青釉色差存为顶点色，GLB 也能保留这部分材质表现。
function glaze(group, y, rise) {
	for (const mesh of group.children) {
		if (!['roof', 'tile', 'teal'].includes(mesh.material.name)) continue;
		const positions = mesh.geometry.attributes.position;
		const colors = new Float32Array(positions.count * 3);
		for (let i = 0; i < positions.count; i++) {
			const h = Math.max(0, (positions.getY(i) - y) / rise);
			const gradient = 0.34 + 0.82 * Math.exp(-(((h - 0.105) / 0.29) ** 2));
			const reflect = 0.88 + 0.12 * Math.cos(positions.getX(i) * 12 + positions.getZ(i) * 8);
			const k = gradient * reflect;
			colors.set([Math.min(1, k * 0.94), Math.min(1, k), Math.min(1, k + 0.28 * h)], i * 3);
		}
		mesh.geometry.setAttribute('color', new Float32BufferAttribute(colors, 3));
		mesh.material.vertexColors = true;
	}
}

// 四坡攒尖顶。坡面、筒瓦、檐口和垂脊共享曲线，侧面交换进深与面阔。
export function roof(materials, { name, y, rise, width, depth, curl }, detail = 'full', lineScale = 1, studyDetail = false) {
	const low = detail !== 'full';
	const simple = detail === 'simple';
	const part = new Part(materials, detail);
	if (simple) part.curveSegments = 18;
	part.sides((side, front) => {
		const w = front ? width : depth, d = front ? depth : width;
		const surface = (u, v, offset = 0) => {
			const t = 1 - v;
			const flare = curl * Math.pow(Math.abs(u), 3.5) * t ** 1.65;
			return [w * t * u, y + rise * v ** 1.85 + flare + offset, d * t];
		};
		const columns = simple ? 28 : low ? 22 : 44;
		part.sheet('roof', columns, simple ? 10 : low ? 9 : 18, (u, v) => surface(u, v * 0.995));
		const shadowRows = low ? [0.2, 0.52, 0.8] : [0.08, 0.2, 0.32, 0.44, 0.56, 0.68, 0.8];
		for (const t of shadowRows) {
			part.curve('rim', Array.from({ length: 21 }, (_, i) => surface(i / 10 - 1, t, 0.001)),
				simple ? 0.06 : low ? 0.045 : 0.014, simple ? 8 : low ? 16 : 22);
		}
		// 改写画风只保留大瓦垄；清洁线与瓦当会在游戏尺寸下挤成噪点。
		const count = Math.round(w * (simple ? 1.72 : low ? 1.35 : 4.7));
		for (let i = 1 - count; i < count; i++) {
			const u = i / count;
			const limit = 1 - Math.abs(u) * 0.95 - 0.045;
			const rows = low ? 6 : 8;
			const line = Array.from({ length: rows + 1 }, (_, j) => {
				const v = limit * j / rows;
				return surface(u * (1 - 0.06 * v) / (1 - v), v, 0.018);
			});
			part.curve(i % 3 ? 'tile' : 'teal', line, simple ? 0.095 * lineScale : low ? 0.078 : 0.044,
				simple ? 7 : low ? 6 : 11);
			const [x, edge, z] = surface(u, 0);
			if (simple && i % 2) continue;
			part.post('gold', x, edge - (low ? 0.06 : 0.044), z + 0.023,
				simple ? 0.085 : low ? 0.075 : 0.049, simple ? 0.19 : low ? 0.16 : 0.11,
				simple ? 0.11 : low ? 0.09 : 0.064, 6);
		}
		part.sheet('wood', columns, 1, (u, v) => surface(u, 0, v * 0.22 - 0.22));
		const lip = simple ? [['gold', -0.20, 0.082], ['rim', -0.09, 0.125]]
			: low ? [['gold', -0.20, 0.074], ['rim', -0.09, 0.115], ['shine', 0, 0.068]]
			: [['gold', -0.20, 0.045], ['rim', -0.09, 0.07], ['shine', 0, 0.042]];
		for (const [key, offset, r] of lip) {
			part.curve(key, Array.from({ length: 19 }, (_, i) => surface(i / 9 - 1, 0, offset)), r * lineScale,
				simple ? 18 : low ? 14 : 36, true);
		}
		part.curve('gold', Array.from({ length: 13 }, (_, i) => surface(1, i / 12, 0.06)), low ? 0.15 * lineScale : 0.105, low ? 14 : 18, true);
		part.curve('shine', Array.from({ length: 13 }, (_, i) => surface(1, i / 12, 0.15)), low ? 0.052 * lineScale : 0.027, low ? 14 : 18, true);
		// 二道金线夹青瓦边，檐心收成菱形金饰。
		if (!simple) for (const t of low ? [0.062] : [0.045, 0.074]) {
			part.curve('gold', Array.from({ length: 29 }, (_, i) => surface(i / 14 - 1, t, 0.066)), low ? 0.055 : 0.022, low ? 16 : 38);
		}
		if (!simple) for (const s of [-1, 1]) {
			part.curve('shine', [surface(0, 0.025, 0.09), surface(s * 0.13, 0.106, 0.09),
				surface(s * 0.18, 0.105, 0.09), surface(s * 0.26, 0.14, 0.09)], low ? 0.052 : 0.026, low ? 6 : 10);
			part.rod('gold', [s * 0.34, y + 0.06, d], [0, y + 0.1, d - 0.57], low ? 0.072 : 0.042);
		}
		part.jewel('gold', 0, y + 0.07, d - 0.18, 0.19, 0.11, 0.3);
		if (!simple) part.jewel('teal', 0, y + 0.14, d - 0.18, 0.12, 0.085, 0.2);
		const tip = y + curl;
		part.curve('shine', [[w * 0.84, tip - 0.13, d * 0.84], [w, tip + 0.11, d],
			[w + 0.21, tip + 0.36, d + 0.21], [w + 0.24, tip + 0.59, d + 0.24]], low ? 0.1 : 0.064, low ? 7 : 10);
		part.jewel('gold', w + 0.24, tip + 0.62, d + 0.24, 0.095, 0.25);
		if (!simple) part.curve('gold', [[w - 0.48, tip - 0.015, d - 0.48], [w - 0.14, tip + 0.06, d - 0.14],
			[w + 0.02, tip + 0.36, d + 0.02], [w - 0.03, tip + 0.48, d - 0.03],
			[w - 0.1, tip + 0.4, d - 0.1]], low ? 0.08 : 0.046, low ? 7 : 10);
		if (!simple) for (const t of low ? [0.13] : [0.055, 0.135, 0.205]) {
			const [x, h, z] = surface(1, t, 0.2);
			part.ball('gold', x, h, z, low ? 0.13 : 0.097);
			part.jewel('shine', x, h + 0.09, z, low ? 0.08 : 0.064, low ? 0.2 : 0.16);
		}
		if (studyDetail) part.post('gold', w, tip - 0.36, d, 0.029, 0.79);
		else if (!simple) part.post('gold', w, tip - 0.48, d, low ? 0.042 : 0.019, 0.6);
		part.post('gold', w, tip - 0.86, d, low ? 0.17 : 0.14, low ? 0.28 : 0.23, low ? 0.09 : 0.066);
		part.jewel('light', w, tip - 1.05, d, 0.066, 0.13);
		if (!simple) part.post('lacquer', w, tip - 1.34, d, 0.04, 0.38, 0.014);
	});
	part.post('gold', 0, y + rise + 0.07, 0, 0.42, 0.34, 0.26, 8);
	const result = part.finish(name);
	glaze(result, y, rise);
	return result;
}
