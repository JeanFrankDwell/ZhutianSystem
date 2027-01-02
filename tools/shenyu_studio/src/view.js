import {
	DirectionalLight, Group, HemisphereLight, NeutralToneMapping, OrthographicCamera,
	PCFSoftShadowMap, Scene, WebGLRenderer,
} from 'three';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { DEFAULT_BUILDING, getBuilding } from './catalog.js';
import { scenery, lights } from './scenery.js';
import { gameCamera, spriteFrame } from './projection.js';
import { STYLES } from './styles.js';

export function release(root) {
	const materials = new Set();
	root.traverse(object => {
		if (object.isMesh) {
			object.geometry.dispose();
			materials.add(object.material);
		}
	});
	for (const m of materials) m.dispose();
	root.removeFromParent();
}

export function trianglesOf(root) {
	let n = 0;
	root.traverse(part => {
		if (part.isMesh) n += (part.geometry.index?.count ?? part.geometry.attributes.position.count) / 3;
	});
	return n;
}

const STAGE_LOOK = {
	animation: { diskColor: 0xffffff, diskOpacity: 1, dustColor: 0xffdc84, dustOpacity: 0.6, dustSize: 5 },
	cel: { diskColor: 0x6d8a91, diskOpacity: 0.58, dustColor: 0xffffff, dustOpacity: 0, dustSize: 1 },
};

export class TempleView {
	constructor(canvas, settings, buildingId = DEFAULT_BUILDING) {
		this.canvas = canvas;
		this.buildingId = buildingId;
		this.config = getBuilding(buildingId);
		this.renderer = new WebGLRenderer({ canvas, antialias: true, alpha: true });
		this.renderer.toneMapping = NeutralToneMapping;
		this.renderer.toneMappingExposure = 1.04;
		this.renderer.shadowMap.enabled = true;
		this.renderer.shadowMap.type = PCFSoftShadowMap;
		this.renderer.shadowMap.autoUpdate = false;
		this.scene = new Scene();
		this.decor = scenery();
		this.scene.add(this.decor.ground);
		this.showCompanions = true;
		this.camera = new OrthographicCamera(-3, 3, 3, -3, 0.01, 100);
		this.controls = new OrbitControls(this.camera, canvas);
		this.controls.minZoom = 0.55;
		this.controls.maxZoom = 3.5;
		this.controls.maxPolarAngle = 1.53;
		this.controls.minPolarAngle = 0.07;
		this.controls.autoRotateSpeed = 0.78;
		this.controls.addEventListener('change', () => this.request());
		this.reset();
		this.sun = new DirectionalLight(0xffe2b0, 3.5);
		this.sun.castShadow = true;
		Object.assign(this.sun.shadow.camera, { left: -3, right: 3, bottom: -3, top: 3, near: 0.1, far: 32 });
		this.sun.shadow.camera.updateProjectionMatrix();
		this.sun.shadow.mapSize.set(2048, 2048);
		this.sun.shadow.bias = -0.00024;
		this.sun.shadow.normalBias = 0.006;
		this.rim = new DirectionalLight(0xa8e5ff, 2.45);
		this.rim.position.set(1, 3, -5);
		this.fill = new HemisphereLight(0xbed9ff, 0xb596a1, 1.56);
		this.scene.add(this.sun, this.rim, this.fill);
		this.update(settings);
		this.resize();
		this.observer = new ResizeObserver(() => this.resize());
		this.observer.observe(canvas);
	}

	update(settings, buildingId = this.buildingId) {
		if (this.model) release(this.model);
		this.buildingId = buildingId;
		this.config = getBuilding(buildingId);
		this.styleId = STYLES[settings.style] ? settings.style : 'animation';
		this.model = this.config.create(settings);
		this.canvas.dataset.study = settings.study ?? '';
		this.temple = this.model;
		this.animated = this.model.getObjectByName(this.config.animation.object);
		this.lamps?.removeFromParent();
		this.lamps = lights(settings, buildingId);
		this.scene.add(this.lamps);
		this.scene.add(this.model);
		if (this.companions) release(this.companions);
		this.companions = null;
		const island = buildingId === 'island';
		this.decor.disk.visible = !island;
		this.decor.grid.position.set(island ? 0.5 : 0, island ? 0.03 : 0, island ? 0.5 : 0);
		const extent = island ? 15 : 3;
		Object.assign(this.sun.shadow.camera, { left: -extent, right: extent, top: extent, bottom: -extent, far: island ? 65 : 32 });
		this.sun.shadow.camera.updateProjectionMatrix();
		if (island) {
			this.companions = new Group();
			this.companions.visible = this.showCompanions;
			for (const [id, east, south] of [
				['main_temple', -3.5, -3.5], ['observatory', -4, 0], ['system_lab', 0.5, -4],
				['projection_gate', 4, -4], ['celestial_treasury', 0, 0], ['divine_barrier', 4, 0],
				['faith_furnace', -4, 4], ['ascension_platform', 0, 4], ['training_arena', 3.5, 3.5],
			]) {
				const building = getBuilding(id).create({ style: this.styleId });
				building.position.set(east, 0.01, south);
				this.companions.add(building);
			}
			this.scene.add(this.companions);
		}
		this.decorate(this.styleId);
		this.lighting(settings);
		this.request();
	}

	decorate(style) {
		const look = STAGE_LOOK[style] ?? STAGE_LOOK.animation;
		const disk = this.decor.disk.material;
		disk.color.setHex(look.diskColor);
		disk.opacity = look.diskOpacity;
		const dust = this.decor.dust.material;
		dust.color.setHex(look.dustColor);
		dust.size = look.dustSize;
		this.renderer.toneMapping = NeutralToneMapping;
		this.renderer.toneMappingExposure = style === 'animation' ? 1.04 : 1;
	}

	lighting({ azimuth, strength, glow }) {
		const style = this.styleId;
		const look = STAGE_LOOK[style] ?? STAGE_LOOK.animation;
		const dust = this.decor.dust.material;
		this.decor.dust.visible = !this.companions && glow && look.dustOpacity > 0;
		dust.opacity = look.dustOpacity;
		this.lamps.visible = glow;
		const k = strength / 100;
		if (style === 'animation') {
			this.sun.color.setHex(0xffe2b0);
			this.sun.intensity = strength / 28;
			this.rim.color.setHex(0xa8e5ff);
			this.rim.intensity = 2.45;
			this.fill.color.setHex(0xbed9ff);
			this.fill.groundColor.setHex(0xb596a1);
			this.fill.intensity = 1.56;
		} else {
			this.sun.color.setHex(0xffefd4);
			this.sun.intensity = 2.65 * k;
			this.rim.color.setHex(0x9ee0eb);
			this.rim.intensity = 1.05;
			this.fill.color.setHex(0xdcf0ef);
			this.fill.groundColor.setHex(0x8e9dbd);
			this.fill.intensity = 1.38;
		}
		const phi = azimuth * Math.PI / 180;
		this.sun.position.set(8 * Math.sin(phi), 9, 8 * Math.cos(phi));
		if (this.companions) this.sun.position.multiplyScalar(2.5);
		this.renderer.shadowMap.needsUpdate = true;
		this.request();
	}

	reset() {
		const { camera, target } = this.config.view;
		this.camera.position.set(...camera);
		this.controls.target.set(...target);
		this.camera.zoom = 1;
		this.camera.updateProjectionMatrix();
		this.controls.update();
		if (this.model) this.resize();
	}

	resize() {
		const { clientWidth: w, clientHeight: h } = this.canvas;
		if (!w || !h) return;
		this.renderer.setPixelRatio(Math.min(2, window.devicePixelRatio));
		this.renderer.setSize(w, h, false);
		const aspect = w / h;
		const { radius: baseRadius, portraitRadius } = this.config.view;
		const radius = Math.max(baseRadius, portraitRadius / aspect);
		Object.assign(this.camera, { left: -radius * aspect, right: radius * aspect, top: radius, bottom: -radius });
		this.camera.updateProjectionMatrix();
		this.draw();
	}

	request() {
		if (this.frame) return;
		this.frame = requestAnimationFrame(() => {
			this.frame = null;
			this.draw();
		});
	}

	draw() {
		if (!this.model || !this.canvas.clientWidth) return;
		if (this.controls.autoRotate) {
			const now = performance.now() / 1000;
			this.controls.update(Math.min(0.1, now - (this.lastFrame ?? now - 1 / 60)));
			this.lastFrame = now;
			if (this.animated) this.animated.quaternion.copy(this.config.animation.rotation(now));
		}
		this.beforeDraw?.();
		this.renderer.render(this.scene, this.camera);
		this.canvas.dataset.triangles = String(trianglesOf(this.model));
		this.canvas.dataset.style = this.styleId;
		this.canvas.dataset.building = this.buildingId;
		this.onDraw?.();
	}

	sprite(settings) {
		const { width, height, below, scale } = spriteFrame(settings, this.buildingId);
		const output = document.createElement('canvas');
		output.width = Math.round(width * scale);
		output.height = height * scale;
		const camera = gameCamera(width, height, below);
		const rotation = this.animated?.quaternion.clone();
		if (this.animated) this.animated.quaternion.copy(this.config.animation.rotation(0));
		this.decor.ground.visible = false;
		if (this.companions) {
			this.companions.visible = false;
			this.renderer.shadowMap.needsUpdate = true;
		}
		const oldRatio = this.renderer.getPixelRatio();
		const oldSize = [this.canvas.width / oldRatio, this.canvas.height / oldRatio];
		try {
			this.renderer.setPixelRatio(1);
			this.renderer.setSize(output.width, output.height, false);
			this.renderer.render(this.scene, camera);
			output.getContext('2d').drawImage(this.canvas, 0, 0);
			return output;
		} finally {
			if (this.animated) this.animated.quaternion.copy(rotation);
			this.decor.ground.visible = true;
			if (this.companions) {
				this.companions.visible = this.showCompanions;
				this.renderer.shadowMap.needsUpdate = true;
			}
			this.renderer.setPixelRatio(oldRatio);
			this.renderer.setSize(...oldSize, false);
			this.draw();
		}
	}
}
