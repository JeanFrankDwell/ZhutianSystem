import { BufferGeometry, Color, Float32BufferAttribute, IcosahedronGeometry, Group, Quaternion, Vector3 } from 'three';
import { mergeVertices } from 'three/addons/utils/BufferGeometryUtils.js';
import { Part, paint } from './parts.js';
import { paints } from './materials.js';
import { STYLES } from './styles.js';

const turn = Math.PI * 2;
const flat = [Math.PI / 2, 0, 0];
function pebble(detail) {
	const source = new IcosahedronGeometry(1, detail);
	source.deleteAttribute('uv');
	source.deleteAttribute('normal');
	const geometry = mergeVertices(source);
	source.dispose();
	const positions = geometry.attributes.position;
	for (let index = 0; index < positions.count; index++) {
		const point = new Vector3().fromBufferAttribute(positions, index);
		const ripple = 1 + 0.048 * Math.sin(5 * point.x + 2 * point.y) * Math.cos(4 * point.z - point.y);
		point.multiplyScalar(ripple);
		positions.setXYZ(index, point.x, point.y, point.z);
	}
	geometry.computeVertexNormals();
	return geometry;
}

function formation(simple, inverted) {
	const sides = simple ? 14 : 20;
	const rows = simple ? 9 : 12;
	const positions = [];
	const indices = [];
	for (let row = 0; row <= rows; row++) {
		const fraction = row / rows;
		const height = inverted ? 1 - fraction : fraction;
		const taper = inverted ? 1 - 0.36 * height : 1 - 0.71 * height;
		const rounding = inverted ? 0.3 : 0.14;
		const cap = Math.max(0, 1 - (1 - height) / rounding);
		const width = taper * Math.sqrt(Math.max(0, 1 - cap * cap));
		for (let side = 0; side < sides; side++) {
			const angle = turn * side / sides;
			const radius = width * (1 + 0.065 * Math.sin(3 * angle + height * 2)
				+ 0.037 * Math.cos(5 * angle - height * 3));
			positions.push(Math.sin(angle) * radius, fraction, Math.cos(angle) * radius);
			if (row === rows) continue;
			const current = row * sides + side;
			const next = row * sides + (side + 1) % sides;
			if (!inverted || row > 0) indices.push(current, next, current + sides);
			if (inverted || row < rows - 1) indices.push(current + sides, next, next + sides);
		}
	}
	const source = new BufferGeometry();
	source.setAttribute('position', new Float32BufferAttribute(positions, 3));
	source.setIndex(indices);
	const geometry = mergeVertices(source);
	source.dispose();
	geometry.computeVertexNormals();
	return geometry;
}

const bud = pebble(0);
const stone = pebble(1);
const foliage = pebble(2);

function smoothParts(simple) {
	return {
		stone, crown: simple ? foliage : pebble(3), tuft: simple ? stone : foliage,
		peak: formation(simple, false), cliff: formation(simple, true),
	};
}

const smooth = { full: smoothParts(false), simple: smoothParts(true) };
const noise = seed => Math.sin(seed * 43.81 + 1.2) ** 2;
const defaults = { level: 3, depth: 100, canopy: 100, palette: 'jade', style: 'animation',
	azimuth: -24, strength: 100, glow: true };

function courtyard(part, simple) {
	part.box('slate', 0, -0.68, 0, 49.2, 1, 49.2);
	for (let row = 0; row < 12; row++) {
		for (let col = 0; col < 12; col++) {
			const tile = noise(row * 12 + col) > 0.6 ? 'marble' : 'stone';
			part.box(tile, row * 4 - 22, -0.13, col * 4 - 22, 3.97, 0.26, 3.97);
		}
	}
	part.sides(() => {
		part.box('roof', 0, -0.09, 24.47, 49.92, 0.2, 0.94);
		for (const offset of [23.95, 24.87]) part.box('gold', 0, 0.018, offset, offset * 2, 0.024, 0.13);
		for (let index = -5; index <= 5; index++) {
			part.box('gold', index * 4, 0.027, 24.42, 0.46, 0.025, 0.46, [0, Math.PI / 4, 0]);
			if (!simple) part.box('teal', index * 4 + 2, 0.028, 24.42, 2.85, 0.025, 0.15);
		}
	});
	for (const radius of [6.8, 7.1, 8.9]) {
		part.lathe('inlay', [[radius + 0.12, 0.006], [radius, 0.006]], 48);
	}
	for (let index = 0; index < 8; index++) {
		part.yaw.makeRotationY(index * turn / 8);
		for (let line = 0; line < 3; line++) {
			const offset = 7.55 + line * 0.45;
			if (index & (1 << line)) part.box('inlay', 0, 0.004, offset, 2.8, 0.005, 0.2);
			else for (const side of [-1, 1]) part.box('inlay', side * 0.8, 0.004, offset, 1.2, 0.005, 0.2);
		}
	}
	for (const side of [0, 1]) {
		part.yaw.makeRotationY(side * Math.PI);
		part.sheet(side ? 'paper' : 'ink', 1, simple ? 72 : 96, (along, fraction) => {
			const angle = Math.PI * fraction;
			const outer = 6.5 * Math.sin(angle);
			const depth = 6.5 * Math.cos(angle);
			const inner = Math.sign(depth) * Math.sqrt(Math.abs(depth) * (6.5 - Math.abs(depth)));
			return [inner + (outer - inner) * (along + 1) / 2, 0.005, depth];
		});
		part.post(side ? 'ink' : 'paper', 0, 0.007, -3.25, 0.84, 0.003, 0.84, 24);
	}
	return part.finish('Courtyard');
}

function cliffs(part, simple) {
	const { cliff, crown, stone } = smooth[part.detail];
	part.lathe('rock', [[0, -29], [12, -22], [26, -14], [36, -6], [38, -1], [0, -1]], 40);
	for (let index = 0; index < 40; index++) {
		part.yaw.makeRotationY(turn * index / 40);
		const length = 9 + noise(index) * 10;
		const radius = 36 + noise(index + 8) * 1.6;
		const span = length + 4;
		part.put(index % 3 ? 'rock' : 'shale', cliff, [0, -span, radius - 4],
			[4.25, Math.hypot(4, span - 1.55), 4], [Math.atan2(4, span - 1.55), 0, 0]);
		part.put('moss', crown, [0, -1.55, radius], [4.6, 1.57, 4.5]);
		if (!simple || index % 2 === 0) {
			const size = noise(7.3 * index);
			part.put('shale', stone, [1.9 - size * 3, -4.5 - 3 * size, radius + 0.9],
				[1.7 + size, 3.1 + 2.4 * size, 2.65], [0.28, size, 0]);
			part.rod('rock', [0, -21 - 6 * noise(index), 18], [0, -9, 27], 0, 5);
		}
		if (index % 3 === 0 && length < 14) {
			part.curve('pine', [[0, -1, 37], [1, -2.6, 41], [0, -6, 40], [-1, -10, 39]], 0.15);
			for (let leaf = 0; leaf < 6; leaf++) {
				part.jewel('leaf', 1 - leaf * 0.35, -3 - leaf * 0.99, 40.8 - leaf * 0.25, 0.48, 0.88, 0.42);
			}
		}
	}
	part.yaw.identity();
	part.post('moss', 0, -1.19, 0, 39, 1.2, 38, 48);
	part.post('water', 0, -0.61, 0, 35, 0.16, 35, 48);
	for (const [height, radius] of [[-20, 17], [-23, 12], [-26, 8]]) {
		part.post('roof', 0, height, 0, radius - 2, 3, radius + 2, 24);
		part.ring('gold', 0, height + 1.4, 0, radius + 2, 0.32, flat);
	}
	return part.finish('Cliffs');
}

function peaks(part, simple) {
	const { peak, stone } = smooth[part.detail];
	for (const [sector, height, width] of [[8.6, 8, 3.6], [10, 14, 4.7], [11, 9, 3.7],
		[16, 8, 3.4], [17.2, 15, 4.1], [18, 12, 3.8], [19.4, 7, 3]]) {
		part.yaw.makeRotationY(sector * turn / 24);
		for (let ridge = 0; ridge < (simple ? 5 : 6); ridge++) {
			const offset = ridge ? Math.sin(ridge * 4) * width : 0;
			const summit = height * (ridge ? 0.34 + noise(ridge + sector) * 0.45 : 1);
			const radius = 37 - ridge * 0.68;
			const spread = ridge ? width * 0.49 : width;
			const tilt = Math.cos(sector) * summit * 0.13;
			const angle = -Math.atan2(tilt, summit + 1.6);
			part.put(ridge % 2 ? 'shale' : 'ridge', peak, [offset, -1.6, radius],
				[spread, Math.hypot(tilt, summit + 1.6), spread], [0, 0, angle]);
			part.put('mist', stone, [offset + tilt, summit - 0.24, radius], [spread * 0.225, 0.34, spread * 0.225]);
		}
	}
	const peaks = part.finish('InkPeaks');
	for (const mesh of peaks.children) {
		if (mesh.material.name === 'mist') continue;
		const positions = mesh.geometry.attributes.position;
		const colors = [];
		const base = new Color(0xb4c3b8);
		const summit = new Color(0x304549);
		const shade = new Color();
		const normals = mesh.geometry.attributes.normal;
		for (let index = 0; index < positions.count; index++) {
			const fraction = Math.min(1, Math.max(0, positions.getY(index) / 11));
			const angle = Math.atan2(normals.getX(index), normals.getZ(index));
			const ink = 1 - 0.25 * Math.sin(5 * angle + fraction) ** 4;
			shade.copy(base).lerp(summit, Math.sqrt(fraction)).multiplyScalar(ink);
			colors.push(shade.r, shade.g, shade.b);
		}
		mesh.geometry.setAttribute('color', new Float32BufferAttribute(colors, 3));
		mesh.material = mesh.material.clone();
		mesh.material.color.setHex(0xffffff);
		mesh.material.vertexColors = true;
	}
	return peaks;
}

function cloudBanks(part, simple, depth) {
	part.orb = smooth[part.detail].stone;
	for (const [sector, elevation, distance] of [[1, -9, 39], [5.3, -13, 38], [9, -7, 38],
		[13, -16, 32], [17, -11, 38], [22, -6, 39], [10, 3, 36], [17, 4, 36]]) {
		const altitude = elevation < 0 ? elevation * depth / 100 : elevation;
		part.yaw.makeRotationY(sector * turn / 24);
		for (let wisp = 0; wisp < (simple ? 4 : 7); wisp++) {
			const size = noise(wisp + sector);
			part.ball('vapor', Math.sin(wisp * 8) * 5, altitude + size * 1.35, distance + Math.cos(wisp) * 1.7,
				3 + size * 4, 0.32 + size * 1.05, 1.4 + size);
		}
		part.ball('vapor', -2, altitude - 0.76, distance, 10.5, 0.14, 0.65);
	}
	const clouds = part.finish('CloudBanks');
	for (const mesh of clouds.children) mesh.castShadow = mesh.receiveShadow = false;
	return clouds;
}

function grove(part, level, simple, canopy) {
	const { crown, tuft: canopyMesh, stone: boulder } = smooth[part.detail];
	for (let index = 0; index < 24; index++) {
		if ([1, 5].includes(index)) continue;
		part.yaw.makeRotationY(index * turn / 24);
		const radius = index % 6 === 3 ? 37 : 34;
		const size = canopy * (index >= 0 && index <= 6 ? 0.56 : 1) * (0.64 + noise(index * 17) * 0.63);
		part.put('moss', crown, [0, -0.72, radius], [6.7, 1.72, index % 6 === 3 ? 2.2 : 5.3]);
		for (let stone = 0; stone < 4; stone++) {
			const height = 0.6 + noise(index + stone) * 1.55;
			part.put(stone % 2 ? 'leaf' : 'shale', boulder, [stone * 2 - 3, 0.5, radius + 0.7], [1.6, height, 1.6]);
		}
		for (let sprig = 0; sprig < (simple ? 8 : 14); sprig++) {
			const lateral = noise(index * 24 + sprig) * 9 - 4.5;
			const outward = radius + 1.7 * Math.cos(sprig * 12.1);
			part.put(sprig % 4 ? 'needle' : 'leaf', simple ? bud : boulder, [lateral, 0.65, outward], [1.03, 0.81, 0.91]);
			part.put(sprig % 2 ? 'shine' : 'blossom', bud, [lateral, 1.4, outward], [0.18, 0.18, 0.18]);
		}
		if (index % 6 === 3 || index === 2 || index === 4 || index === 9 || [10, 16, 17, 18, 19].includes(index) || (level < 2 && index % 2)) continue;
		const pink = index === 7 || index === 14 || index === 22;
		const position = (lateral, height, depth) => [lateral * size, height * size, radius + depth * size];
		const trunk = [[0, 0, 0], [-1.6, 3, 0], [0.3, 5, 0], [-0.6, 8.4, 0]];
		for (let step = 0; step < 3; step++) {
			part.rod('wood', position(...trunk[step]), position(...trunk[step + 1]), size * (0.69 - step * 0.18), size * (0.53 - step * 0.16));
		}
		for (const [lateral, height, depth] of [[-3.7, 4.5, 0.6], [3.45, 6, -0.6], [-1, 7.3, -1.8], [0, 9, 0]]) {
			part.curve('wood', [position(height < 6 ? -1.5 : 0, height - 2.1, 0),
				position(lateral * 0.82, height - 1.2, depth), position(lateral, height, depth)], size * 0.18, simple ? 6 : 12);
			for (let tuft = 0; tuft < (simple ? 6 : 8); tuft++) {
				const top = tuft % 2;
				const tint = pink ? (top ? 'blossom' : 'rose') : (top ? 'needle' : 'pine');
				const center = position(lateral + Math.sin(tuft * 2.3) * 1.36, height + top * 0.42, depth + Math.cos(tuft * 2.3) * 1.28);
				part.put(tint, canopyMesh, center, [size * (1.48 + noise(tuft)), size * (pink ? 1.05 : 0.46), size * 1.72], [0, tuft, 0]);
			}
		}
	}
	return part.finish('Grove');
}

function railing(part, level, simple) {
	part.sides(() => {
		for (const side of [-1, 1]) {
			for (let index = 0; index < 4; index++) {
				const offset = side * (5 + index * 6);
				part.box('ivory', offset, 0.28, 24.42, 1.2, 0.56, 1.2);
				part.box('roof', offset, 1.32, 24.42, 0.85, 1.65, 0.85);
				part.box('gold', offset, 2.18, 24.42, 1.14, 0.25, 1.14);
				if (index === 0 || (index === 3 && side === 1)) {
					part.box('window', offset, 3.06, 24.42, 1.05, 1.55, 1.05);
					part.box('roof', offset, 3.93, 24.42, 1.96, 0.24, 1.96);
					part.jewel('tile', offset, 4.05, 24.42, 1.35, 0.95);
					part.ball('gold', offset, 4.99, 24.42, 0.23);
					for (const edge of [-0.55, 0.55]) {
						part.box('lacquer', offset + edge, 3.06, 24.42, 0.12, 1.58, 1.19);
					}
				} else part.ball('ivory', offset, 2.55, 24.42, 0.39);
				if (!index) continue;
				for (const height of [0.62, 1.73]) part.box('ivory', offset - side * 3, height, 24.42, 6, 0.28, 0.39);
				if (level >= 3) for (const gap of [1.5, 3, 4.5]) {
					part.box('gold', offset - side * gap, 1.16, 24.42, 0.79, 0.79, 0.22, [0, 0, Math.PI / 4]);
				}
			}
		}
		for (let index = 0; index < 6; index++) {
			part.box('stone', 0, -0.4 - index * 0.044, 25.76 + index * 1.54, 8.5, 0.81, 1.51);
		}
	});
	return part.finish('Balustrade');
}

function shadeLandscape(model) {
	const foliage = new Set(['pine', 'needle', 'leaf', 'moss', 'blossom', 'rose']);
	const shade = new Color();
	for (const group of model.children) {
		if (!['Cliffs', 'Grove'].includes(group.name)) continue;
		for (const mesh of group.children) {
			const key = mesh.material.name;
			const leaves = foliage.has(key);
			if (!leaves && key !== 'shale' && key !== 'rock') continue;
			const { position, normal } = mesh.geometry.attributes;
			const colors = new Float32Array(position.count * 3);
			for (let index = 0; index < position.count; index++) {
				const height = position.getY(index);
				const upward = normal.getY(index) * 0.5 + 0.5;
				const variation = 0.08 * Math.sin(position.getX(index) * 1.4 + position.getZ(index));
				if (leaves) {
					const light = Math.max(0, upward + variation);
					shade.setRGB(0.45 + light * 0.86, 0.56 + light * 0.62, 0.74 + light * 0.26);
				} else {
					const haze = Math.min(1, Math.max(0, -height / 20));
					shade.setRGB(0.76 + haze * 0.68, 0.83 + haze * 0.65, 1 + haze * 0.72);
					shade.multiplyScalar(0.77 + upward * 0.45 + variation);
				}
				shade.toArray(colors, index * 3);
			}
			mesh.geometry.setAttribute('color', new Float32BufferAttribute(colors, 3));
			mesh.material.vertexColors = true;
		}
	}
}

function createIsland(options = {}) {
	const settings = { ...defaults, ...options };
	const { style, level, depth, canopy } = settings;
	const { detail } = STYLES[style];
	const simple = detail === 'simple';
	const materials = paints(settings.palette, style);
	const colors = {
		rock: 0x35454a, shale: 0x637875, ridge: 0x829595, moss: 0x778875, leaf: 0xa8a985,
		pine: 0x1e3837, needle: 0x446455, blossom: 0xe8b8a4, rose: 0xae645d,
		marble: 0xcac8b9, stone: 0xd2cebe, inlay: 0x887852, ink: 0x445753, paper: 0xeae5d3,
		wood: 0x3b3028, gold: 0xb28c51, ivory: 0xded7c0, water: 0x779e98,
	};
	if (settings.palette === 'jade') Object.assign(colors, { roof: 0x2a4446, tile: 0x4c6962, teal: 0x6e9586 });
	if (simple) Object.assign(colors, {
		pine: 0x214750, needle: 0x468472, moss: 0x78987c, leaf: 0xabbb70,
		rock: 0x4d5862, shale: 0x768587, water: 0x68a5a0, rose: 0xd07379, blossom: 0xffc2b0,
		marble: 0xc4c2b9, stone: 0xdad2bf, inlay: 0x946831, gold: 0xe1a34f,
	});
	for (const [key, color] of Object.entries(colors)) materials[key] = paint(key, color, {}, style);
	materials.mist = paint('mist', 0xe3e6dc, { emissive: 0x626d69, roughness: 1 }, style);
	materials.vapor = paint('vapor', 0xd7e5dc, {
		emissive: 0x858e86, transparent: true, depthWrite: false, opacity: 0.14,
	}, style);
	materials.jade = paint('jade', 0x73ac99, { emissive: 0x234842 }, style);
	const makePart = () => {
		const part = new Part(materials, detail);
		part.radial = simple ? 6 : 10;
		if (simple) {
			part.latheSegments = 40;
			part.facets = 16;
		}
		part.ringSegments = simple ? 32 : 56;
		part.ringRadial = simple ? 6 : 8;
		return part;
	};
	const model = new Group();
	model.name = 'SkyIsland';
	model.scale.setScalar(0.25);
	const base = makePart();
	base.facets = simple ? 24 : 48;
	const terrain = cliffs(base, simple);
	const clouds = cloudBanks(makePart(), simple, depth);
	terrain.scale.y = depth / 100;
	const jewel = makePart();
	jewel.jewel('jade', 0, 0, 0, 4.6, 7.5);
	jewel.ring('gold', 0, 0, 0, 6, 0.32, [1.13, 0, 0]);
	jewel.ring('teal', 0, 0, 0, 6.8, 0.21, [2, 0, 0]);
	for (let index = 0; index < 8; index++) {
		jewel.yaw.makeRotationY(index * turn / 8);
		jewel.jewel('light', 0, 0, 6, 0.45, 1.2);
	}
	const core = jewel.finish('JadeCore');
	core.position.y = -31 * depth / 100;
	model.add(terrain, peaks(makePart(), simple), clouds, core, courtyard(makePart(), simple), grove(makePart(), level, simple, canopy / 100),
		railing(makePart(), level, simple));
	if (simple) shadeLandscape(model);
	return model;
}

export const island = {
	id: 'island', name: '神域浮空岛', footprint: [12, 12], shapeLabel: '岛屿形制', defaults,
	ranges: { level: [1, 3], depth: [80, 120], canopy: [75, 120], azimuth: [-180, 180], strength: [40, 160] },
	controls: [{ key: 'depth', label: '悬崖深度' }, { key: 'canopy', label: '松林大小' }],
	create: createIsland,
	dimensions: ({ depth }) => ({ core: -31 * depth / 100 }),
	frame: () => ({ width: 1088, height: 1024, below: 560, scale: 2 }),
	lights: ({ depth }) => [[0, -31 * depth / 100, 0, 5]],
	animation: {
		object: 'JadeCore', clip: 'JadeTurn', times: [0, 4, 8, 12, 16],
		rotation: seconds => new Quaternion().setFromAxisAngle(new Vector3(0, 1, 0), seconds * Math.PI / 8),
	},
	view: { camera: [20, 15, 20], target: [0, -1.5, 0], radius: 12.8, portraitRadius: 12.6 },
};
