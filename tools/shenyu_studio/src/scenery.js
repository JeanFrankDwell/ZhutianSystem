import {
	AdditiveBlending, BufferGeometry, CanvasTexture, Float32BufferAttribute, GridHelper,
	Group, Mesh, MeshBasicMaterial, PlaneGeometry, Points, PointsMaterial, Sprite, SpriteMaterial, SRGBColorSpace,
} from 'three';
import { DEFAULT_BUILDING, getBuilding } from './catalog.js';

function map(size, paint) {
	const canvas = document.createElement('canvas');
	canvas.width = canvas.height = size;
	const c = canvas.getContext('2d');
	c.translate(size / 2, size / 2);
	paint(c, size / 2);
	const texture = new CanvasTexture(canvas);
	texture.colorSpace = SRGBColorSpace;
	return texture;
}

// 自由视角专用的地面星盘与悬尘，不放入模型或导出贴图。
function compass(c, r) {
	const tau = Math.PI * 2;
	c.lineWidth = 1.7;
	c.strokeStyle = '#d6b57777';
	for (const radius of [683, 700, 742, 752, 859]) {
		c.beginPath();
		c.arc(0, 0, radius, 0, tau);
		c.globalAlpha = radius === 859 ? 0.21 : 0.73;
		c.stroke();
	}
	for (let i = 0; i < 120; i++) {
		c.rotate(tau / 120);
		c.fillStyle = '#f4cb80';
		c.globalAlpha = i % 5 ? 0.17 : 0.46;
		const h = i % 5 ? 9 : 24;
		c.fillRect(-1, 721 - h / 2, 2, h);
		if (!(i % 15)) {
			c.beginPath();
			c.moveTo(0, 782); c.lineTo(11, 750); c.lineTo(0, 731); c.lineTo(-11, 750);
			c.closePath(); c.fill();
			c.beginPath(); c.arc(0, 805, 4, 0, tau); c.fill();
		}
	}
	c.globalAlpha = 1;
	const shadow = c.createRadialGradient(0, 0, r * 0.33, 0, 0, r * 0.77);
	shadow.addColorStop(0, '#020712f0');
	shadow.addColorStop(0.72, '#02071266');
	shadow.addColorStop(1, '#02071200');
	c.fillStyle = shadow;
	c.fillRect(-r, -r, 2 * r, 2 * r);
}

const glowMap = map(128, (c, r) => {
	const gradient = c.createRadialGradient(0, 0, 0, 0, 0, r);
	for (const [i, color] of [[0, '#fff'], [0.21, '#ffdc93ad'], [0.53, '#ffae4344'], [1, '#ff911100']]) {
		gradient.addColorStop(i, color);
	}
	c.fillStyle = gradient;
	c.fillRect(-r, -r, 2 * r, 2 * r);
});

export function scenery() {
	const ground = new Group();
	const disk = new Mesh(new PlaneGeometry(6.85, 6.85), new MeshBasicMaterial({
		map: map(2048, compass), transparent: true, depthWrite: false, toneMapped: false,
	}));
	disk.rotation.x = -Math.PI / 2;
	disk.position.y = -0.015;
	ground.add(disk);
	const grid = new GridHelper(15, 15, 0x85b6bd, 0x87acbf);
	grid.material.transparent = true;
	grid.material.opacity = 0.21;
	grid.visible = false;
	grid.position.y = -0.01;
	ground.add(grid);

	const stars = [];
	for (let i = 1; i < 174; i++) {
		const radius = 2.4 + Math.cos(i * 424.89) ** 2 * 3.8;
		stars.push(Math.cos(i * 43) * radius, Math.sin(i * 9.71) * 2 + 1.5, Math.sin(i * 43) * radius);
	}
	const geometry = new BufferGeometry();
	geometry.setAttribute('position', new Float32BufferAttribute(stars, 3));
	const dust = new Points(geometry, new PointsMaterial({
		color: 0xffdc84, size: 5, map: glowMap, transparent: true, opacity: 0.6,
		blending: AdditiveBlending, depthWrite: false, sizeAttenuation: false,
	}));
	ground.add(dust);
	return { ground, grid, dust, disk };
}

const light = new SpriteMaterial({
	map: glowMap, blending: AdditiveBlending, transparent: true, depthWrite: false, toneMapped: false,
});

export function lights(settings, buildingId = DEFAULT_BUILDING) {
	const group = new Group();
	// 光晕是渲染层的加法 Sprite；赛璐璐只保留少量光点，避免软边糊住硬轮廓。
	const bloomScale = { animation: 1, cel: 0.42 }[settings.style] ?? 1;
	function add(x, y, z, size) {
		const spot = new Sprite(light);
		spot.position.set(x, y, z).multiplyScalar(0.25);
		spot.scale.setScalar(size * bloomScale);
		group.add(spot);
	}
	for (const [x, y, z, size] of getBuilding(buildingId).lights(settings)) add(x, y, z, size);
	return group;
}
