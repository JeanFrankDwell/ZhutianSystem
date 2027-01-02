import test from 'node:test';
import assert from 'node:assert/strict';
import { Box3 } from 'three';
import { createTemple } from '../src/temple.js';
import { STYLES, styleIds } from '../src/styles.js';

function inspect(style) {
	const model = createTemple({ style });
	model.updateMatrixWorld(true);
	let triangles = 0, meshes = 0, toon = 0, outlined = 0;
	const names = new Set();
	model.traverse(node => {
		if (!node.isMesh) return;
		meshes++;
		names.add(node.name);
		triangles += node.geometry.index.count / 3;
		if (node.material.isMeshToonMaterial) toon++;
		if (node.material.userData.outlineParameters?.visible) outlined++;
	});
	return { model, triangles, meshes, toon, outlined, names, bounds: new Box3().setFromObject(model, true) };
}

test('赛璐璐保留色阶并关闭所有描边', () => {
	assert.equal(STYLES.cel.post, 'direct');
	assert.equal(inspect('cel').outlined, 0);
});

test('赛璐璐正门和背门中轴均无挡路的柱身或柱础', () => {
	const { model } = inspect('cel');
	for (const key of ['lacquer', 'stone']) {
		const pos = model.getObjectByName('MainHall_' + key).geometry.attributes.position;
		for (let i = 0; i < pos.count; i++) {
			assert.ok(Math.abs(pos.getX(i)) > 0.7 || Math.abs(pos.getZ(i)) < 2.59 || pos.getY(i) > 4, key);
		}
	}
});

test('赛璐璐瓦垄保持加粗比例', () => {
	const width = style => {
		const pos = inspect(style).model.getObjectByName('LowerRoof_tile').geometry.attributes.position;
		return Math.hypot(...[0,1,2].map(k => pos.getComponent(0,k) - pos.getComponent(2,k)));
	};
	const ratio = width('cel') / (2 * 0.095);
	assert.ok(ratio > 1.05 && ratio < 1.25);
});

test('两套画风共用一座主神殿母版和台基锚点', () => {
	assert.deepEqual(styleIds, ['animation', 'cel']);
	const base = inspect('animation');
	for (const style of styleIds) {
		const current = inspect(style);
		for (const name of ['Terrace', 'MainHall', 'LowerRoof', 'UpperRoof', 'Crown', 'Halo']) {
			assert.ok(current.model.getObjectByName(name), style + ' 缺少 ' + name);
		}
		assert.deepEqual(current.bounds.min.toArray(), [-1.5, 0, -1.5], style + ' 底面');
		assert.equal(current.bounds.max.x, 1.5);
		assert.equal(current.bounds.max.z, 1.5);
		assert.ok(Math.abs(current.bounds.max.y - base.bounds.max.y) < 0.2, style + ' 殿高轮廓');
	}
});

test('赛璐璐使用简化模型，避免游戏尺寸下挤成模糊噪点', () => {
	const base = inspect('animation');
	assert.equal(base.toon, 0);
	assert.equal(base.outlined, 0);
	const cel = inspect('cel');
	assert.ok(cel.triangles < base.triangles * 0.32, '赛璐璐应使用简化模型');
	assert.equal(cel.triangles, 30432);
	assert.equal(cel.toon, cel.meshes);
	assert.equal(cel.outlined, 0);
	const rampLength = (style) => {
		const nodes = inspect(style).model;
		let map;
		nodes.traverse(node => {
			if (node.isMesh && node.material.name === 'roof') map ??= node.material.gradientMap;
		});
		return map.image.data.length;
	};
	assert.equal(rampLength('cel'), STYLES.cel.ramp.length);
});

test('两种画风的屋瓦分别采用分阶材质和标准材质', () => {
	const animation = inspect('animation');
	const cel = inspect('cel');
	assert.equal(animation.outlined, 0);
	const celTint = cel.model.getObjectByName('LowerRoof_tile').material;
	const baseTint = animation.model.getObjectByName('LowerRoof_tile').material;
	assert.notEqual(celTint.color.getHex(), baseTint.color.getHex(), '赛璐璐 的冷暖调色应改变材质色');
	assert.ok(celTint.emissiveIntensity >= 0);
	assert.equal(baseTint.isMeshStandardMaterial, true);
	assert.equal(celTint.isMeshToonMaterial, true);
});
