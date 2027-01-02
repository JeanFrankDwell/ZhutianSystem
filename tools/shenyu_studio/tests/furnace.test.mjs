import test from 'node:test';
import assert from 'node:assert/strict';
import { Box3, Raycaster, Vector3 } from 'three';
import { createFurnace, furnaceDefaults } from '../src/furnace.js';
import buildings from '../../../data/buildings.json' with { type: 'json' };

function trianglesOf(model) {
	let triangles = 0;
	model.traverse(node => {
		if (node.isMesh) triangles += node.geometry.index.count / 3;
	});
	return triangles;
}

test('信仰熔炉石台严格贴合 2×2 占地，地面为零且中心为原点', () => {
	const model = createFurnace();
	const { size } = buildings.buildings.find(building => building.id === 'faith_furnace');
	const bounds = new Box3().setFromObject(model, true);
	assert.deepEqual(bounds.min.toArray(), [-size.x / 2, 0, -size.y / 2]);
	assert.deepEqual([bounds.max.x, bounds.max.z], [size.x / 2, size.y / 2]);
	assert.ok(bounds.max.y > 1.2);
	for (const name of ['ForgeBase', 'FurnaceBody', 'FurnaceMouth', 'BeastFeet', 'Handles', 'Flames', 'Embers']) {
		assert.ok(model.getObjectByName(name), '缺少结构分组 ' + name);
	}
	const boundsFor = name => new Box3().setFromObject(model.getObjectByName(name), true);
	assert.ok(boundsFor('Handles').max.y > boundsFor('FurnaceMouth').max.y);
	assert.ok(boundsFor('Flames').max.y > boundsFor('FurnaceMouth').max.y + 0.5);
	assert.ok(boundsFor('BeastFeet').min.y <= boundsFor('ForgeBase').max.y);
	const stone = model.getObjectByName('ForgeBase_tile').material.color;
	assert.ok(stone.b > stone.r);
});

test('信仰熔炉从 1 级到 10 级逐级增加构件且不越出占地', () => {
	const { max_level } = buildings.buildings.find(building => building.id === 'faith_furnace');
	assert.equal(max_level, 10);
	let previous = 0;
	for (let level = 1; level <= max_level; level++) {
		const model = createFurnace({ level });
		const bounds = new Box3().setFromObject(model, true);
		assert.deepEqual(bounds.min.toArray(), [-1, 0, -1], '等级 ' + level + ' 底面');
		assert.deepEqual([bounds.max.x, bounds.max.z], [1, 1], '等级 ' + level + ' 外沿');
		const triangles = trianglesOf(model);
		assert.ok(triangles > previous, '等级 ' + level + ' 没有新增结构');
		previous = triangles;
	}
});

test('炉腹围度、炉身高度与配色改变主体但石台占地保持不变', () => {
	const base = createFurnace();
	const custom = createFurnace({ palette: 'sun', girth: 112, height: 118 });
	base.updateMatrixWorld(true);
	custom.updateMatrixWorld(true);
	const bounds = (model, name) => new Box3().setFromObject(model.getObjectByName(name), true);
	assert.ok(bounds(custom, 'FurnaceBody_bronze').max.x > bounds(base, 'FurnaceBody_bronze').max.x,
		'围度未改变');
	assert.ok(bounds(custom, 'Flames').max.y > bounds(base, 'Flames').max.y, '高度未改变');
	assert.ok(bounds(custom, 'ForgeBase').equals(bounds(base, 'ForgeBase')), '石台不应随主体参数变化');
	const baseBody = base.getObjectByName('FurnaceBody_bronze');
	const customBody = custom.getObjectByName('FurnaceBody_bronze');
	assert.ok(baseBody && customBody, '缺少炉体主材质');
	assert.notEqual(customBody.material.color.getHex(), baseBody.material.color.getHex());
});

test('炉口火光在顶部中轴可见，赛璐璐炉口仍未被实体构件遮挡', () => {
	for (const style of ['animation', 'cel']) {
		const model = createFurnace({ ...furnaceDefaults, style });
		model.updateMatrixWorld(true);
		const light = model.getObjectByName('Flames_light');
		assert.ok(light, style + ' 缺少炉口火光');
		const center = new Box3().setFromObject(light, true).getCenter(new Vector3());
		const hits = new Raycaster(
			new Vector3(center.x, 3, center.z),
			new Vector3(0, -1, 0),
		).intersectObject(model, true);
		assert.ok(hits.length > 0, style + ' 炉口射线未命中');
		assert.ok(hits[0].object.name.startsWith('Flames_'), style + ' 炉口被外部构件遮挡：' + hits[0].object.name);
		assert.ok(['light', 'window', 'silk'].includes(hits[0].object.material.name), style + ' 最先命中的不是炉火');
	}
});

test('赛璐璐熔炉使用简化模型、色阶材质且保留同一轮廓', () => {
	const full = createFurnace({ style: 'animation' });
	const cel = createFurnace({ style: 'cel' });
	let meshes = 0, toon = 0, outlined = 0;
	cel.traverse(node => {
		if (!node.isMesh) return;
		meshes++;
		if (node.material.isMeshToonMaterial) toon++;
		if (node.material.userData.outlineParameters?.visible) outlined++;
	});
	assert.ok(trianglesOf(cel) < trianglesOf(full) * 0.36, '赛璐璐应显著简化');
	assert.equal(toon, meshes);
	assert.equal(outlined, 0);
	const a = new Box3().setFromObject(full, true);
	const b = new Box3().setFromObject(cel, true);
	assert.ok(Math.abs(a.max.y - b.max.y) < 0.2, '两种画风炉顶轮廓应一致');
	assert.deepEqual(b.min.toArray(), [-1, 0, -1]);
	assert.deepEqual([b.max.x, b.max.z], [1, 1]);
});
