import {
	BoxGeometry, BufferGeometry, CatmullRomCurve3, CylinderGeometry, Euler,
	Float32BufferAttribute, Group, Matrix3, Matrix4, Mesh,
	LatheGeometry, OctahedronGeometry, Quaternion, SphereGeometry, TorusGeometry, TubeGeometry,
	Vector2, Vector3,
} from 'three';
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js';
import { mergeVertices } from 'three/addons/utils/BufferGeometryUtils.js';
import { styledMaterial } from './styles.js';

const cube = new BoxGeometry();
const orb = new SphereGeometry(1, 12, 8);
const orbSimple = new SphereGeometry(1, 6, 4);
const gem = new OctahedronGeometry();
const point = new Vector3();
const normal = new Vector3();
const q = new Quaternion();
const transform = new Matrix4();
const normalTransform = new Matrix3();
const axis = new Vector3(0, 1, 0);

// 每个结构按材质合批。旋转、缩放烘进顶点，避免一片瓦一个绘制调用。
export class Part {
	constructor(materials, detail = 'full') {
		this.materials = materials;
		this.yaw = new Matrix4();
		this.batches = new Map();
		this.detail = detail;
		const simple = detail === 'simple';
		this.radial = simple ? 4 : 6;
		this.facets = simple ? 6 : Infinity;
		this.orb = simple ? orbSimple : orb;
		this.ringRadial = simple ? 4 : 6;
		this.largeRingSegments = 0;
		this.ringSegments = simple ? 14 : 48;
		this.curveSegments = simple ? 8 : Infinity;
	}

	sides(make) {
		for (let i = 0; i < 4; i++) {
			this.yaw.makeRotationY(i * Math.PI / 2);
			make(i, i % 2 === 0);
		}
		this.yaw.identity();
	}

	put(key, geometry, pos = [0, 0, 0], scale = [1, 1, 1], rotation = [0, 0, 0]) {
		if (!this.batches.has(key)) this.batches.set(key, { positions: [], normals: [], indices: [] });
		const { positions, normals, indices } = this.batches.get(key);
		const offset = positions.length / 3;
		if (rotation.isQuaternion) q.copy(rotation);
		else q.setFromEuler(new Euler(...rotation));
		transform.compose(point.set(...pos), q, normal.set(...scale)).premultiply(this.yaw);
		normalTransform.getNormalMatrix(transform);
		const a = geometry.attributes;
		for (let i = 0; i < a.position.count; i++) {
			point.fromBufferAttribute(a.position, i).applyMatrix4(transform);
			normal.fromBufferAttribute(a.normal, i).applyNormalMatrix(normalTransform);
			positions.push(point.x, point.y, point.z);
			normals.push(normal.x, normal.y, normal.z);
		}
		const ix = geometry.index;
		for (let i = 0; i < (ix ? ix.count : a.position.count); i++) {
			indices.push(offset + (ix ? ix.getX(i) : i));
		}
	}

	box(key, x, y, z, w, h, d, rotation) {
		this.put(key, cube, [x, y, z], [w, h, d], rotation);
	}

	// 在构件实际尺寸下倒角，避免非等比缩放拉长阶沿的圆角。
	slab(key, x, y, z, w, h, d, rotation) {
		if (this.detail !== 'simple') return this.box(key, x, y, z, w, h, d, rotation);
		const radius = Math.min(0.085, Math.min(w, h, d) * 0.26);
		// 与 Float32 顶点的半高一致，避免落地层减去半高后残留微小偏移。
		const centerY = y === h / 2 ? Math.fround(y) : y;
		this.putWelded(key, new RoundedBoxGeometry(w, h, d, 1, radius), [x, centerY, z], rotation);
	}

	// 合批不使用 UV。合并同位置、同法线的顶点，保留台阶转角和柱帽的法线分界。
	putWelded(key, raw, pos, rotation) {
		raw.deleteAttribute('uv');
		const geometry = mergeVertices(raw);
		this.put(key, geometry, pos, undefined, rotation);
		geometry.dispose();
		raw.dispose();
	}

	post(key, x, y, z, r, h, top = r, facets = 12) {
		const sides = Math.min(facets, this.facets);
		const geometry = new CylinderGeometry(top, r, h, sides);
		if (this.detail === 'simple' && this.facets === 12) return this.putWelded(key, geometry, [x, y, z]);
		this.put(key, geometry, [x, y, z]);
		geometry.dispose();
	}

	ball(key, x, y, z, r, h = r, d = r) {
		this.put(key, this.orb, [x, y, z], [r, h, d]);
	}

	jewel(key, x, y, z, r, h, d = r) {
		this.put(key, gem, [x, y, z], [r, h, d]);
	}

	ring(key, x, y, z, r, wire, rotation) {
		// 大环细分外轮廓，粗环额外增加管壁分段，细小门钹沿用原预算。
		const large = this.detail === 'simple' && r >= 1 && this.largeRingSegments > 0;
		const segments = large ? this.largeRingSegments : this.ringSegments;
		const radial = large ? (wire >= 0.2 ? 12 : 6) : this.ringRadial;
		const geometry = new TorusGeometry(r, wire, radial, segments);
		this.put(key, geometry, [x, y, z], undefined, rotation);
		geometry.dispose();
	}

	rod(key, start, end, radius, tip = radius, facets = 6) {
		const direction = new Vector3(...end).sub(new Vector3(...start));
		const length = direction.length();
		const mid = direction.clone().multiplyScalar(0.5).add(new Vector3(...start));
		const rot = new Quaternion().setFromUnitVectors(axis, direction.normalize());
		const geometry = new CylinderGeometry(tip, radius, length, Math.min(facets, this.facets));
		this.put(key, geometry, mid.toArray(), undefined, rot);
		geometry.dispose();
	}

	curve(key, points, radius, segments = 10, keepControls = false) {
		// 简化构件先把控制点从二十余个降到五个，再按每跨两段采样。
		// 若保留全部控制点却只采八段，Catmull-Rom 会跨过多个控制点取点，
		// 瓦脊与檐口旋转后会拉成长弦穿进屋面。
		let controls = points;
		const simplified = this.detail === 'simple' && points.length > 5 && !keepControls;
		if (simplified) {
			const last = points.length - 1;
			controls = Array.from({ length: 5 }, (_, i) => points[Math.round(i * last / 4)]);
		}
		const path = new CatmullRomCurve3(controls.map(p => new Vector3(...p)));
		let steps = Math.min(segments, this.curveSegments);
		if (simplified) steps = Math.max(steps, Math.min(this.curveSegments, (controls.length - 1) * 2));
		const geometry = new TubeGeometry(path, steps, radius, this.radial);
		this.put(key, geometry);
		geometry.dispose();
	}

	lathe(key, profile, segments = 36) {
		const radial = this.latheSegments ?? (this.detail === 'simple' ? 10 : this.detail === 'low' ? 24 : 48);
		const geometry = new LatheGeometry(
			profile.map(([radius, y]) => new Vector2(radius, y)),
			Math.min(segments, radial),
		);
		this.put(key, geometry);
		geometry.dispose();
	}

	sheet(key, cols, rows, sample) {
		const vertices = [], faces = [];
		for (let j = 0; j <= rows; j++) {
			for (let i = 0; i <= cols; i++) {
				vertices.push(...sample(i / cols * 2 - 1, j / rows));
				if (j === rows || i === cols) continue;
				const a = j * (cols + 1) + i, b = a + cols + 1;
				faces.push(a, a + 1, b, b, a + 1, b + 1);
			}
		}
		const g = new BufferGeometry();
		g.setAttribute('position', new Float32BufferAttribute(vertices, 3));
		g.setIndex(faces);
		g.computeVertexNormals();
		this.put(key, g);
		g.dispose();
	}

	finish(name) {
		const group = new Group();
		group.name = name;
		for (const [key, { positions, normals, indices }] of this.batches) {
			const geometry = new BufferGeometry();
			geometry.setAttribute('position', new Float32BufferAttribute(positions, 3));
			geometry.setAttribute('normal', new Float32BufferAttribute(normals, 3));
			geometry.setIndex(indices);
			const mesh = new Mesh(geometry, this.materials[key]);
			mesh.name = name + '_' + key;
			mesh.castShadow = mesh.receiveShadow = true;
			group.add(mesh);
		}
		return group;
	}
}

export function paint(key, color, options = {}, style = 'animation') {
	return styledMaterial(style, key, color, options);
}
