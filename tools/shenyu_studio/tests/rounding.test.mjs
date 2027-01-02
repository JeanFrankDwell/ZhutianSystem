import test from 'node:test';
import assert from 'node:assert/strict';
import { Vector3 } from 'three';
import { buildingList } from '../src/catalog.js';
import { defaultsFor } from '../src/settings.js';

const buildings = buildingList.filter(b => b.id !== 'island');

test('九座建筑的台基底边具有平滑过渡的倒角，保留落地平面', () => {
	for (const building of buildings) {
		const root = building.create(defaultsFor(building.id));
		root.updateMatrixWorld(true);
		let curved = 0, flat = 0;
		const p = new Vector3(), n = new Vector3();
		root.traverse(mesh => {
			if (!mesh.isMesh) return;
			const { position, normal } = mesh.geometry.attributes;
			for (let i = 0; i < position.count; i++) {
				p.fromBufferAttribute(position, i).applyMatrix4(mesh.matrixWorld);
				if (p.y > 0.03) continue;
				n.fromBufferAttribute(normal, i);
				if (p.y < 1e-6 && n.y < -0.999) flat++;
				if (n.y < -0.1 && n.y > -0.99) curved++;
			}
		});
		assert.ok(flat >= 4 && curved >= 8, building.id + ' 台基应保留平底和圆角');
	}
});

function faceCount(id, material) {
	let count = 0;
	const model = buildings.find(b => b.id === id).create(defaultsFor(id));
	model.traverse(mesh => {
		if (mesh.isMesh && mesh.material.name === material) count += mesh.geometry.index.count / 3;
	});
	return count;
}

test('观测台星球至少采用 32 经线和 18 纬段', () => {
	assert.ok(faceCount('observatory', 'indigo') >= 32 * 17 * 2);
});

test('投射门主环具有至少 48 段外轮廓和 10 段管壁', () => {
	assert.ok(faceCount('projection_gate', 'night') >= 48 * 10 * 2);
});

function surface(id, name) {
	const model = buildings.find(b => b.id === id).create(defaultsFor(id));
	return model.getObjectByName(name).geometry;
}

test('炉身和炉口使用一致的高精度圆周', () => {
	for (const [name, rows] of [['FurnaceBody_bronze', 8], ['FurnaceMouth_gold', 4]]) {
		assert.ok(surface('faith_furnace', name).index.count / (6 * rows) >= 52);
	}
});

test('双层屋顶对飞檐和瓦面加密采样', () => {
	for (const [id, names] of [
		['main_temple', ['LowerRoof', 'UpperRoof']],
		['system_lab', ['FirstEaves', 'UpperEaves']],
		['celestial_treasury', ['FirstEaves', 'UpperEaves']],
	]) {
		for (const name of names) assert.ok(surface(id, name + '_roof').index.count >= 4 * 26 * 10 * 6, id);
	}
});

test('殿柱与金箍增加径向分段，保留硬边接缝', () => {
	for (const [id, name] of [['main_temple','MainHall'], ['system_lab','Archive'], ['celestial_treasury','Vault']]) {
		const {position, normal} = surface(id, name + '_lacquer').attributes;
		const angles = new Set();
		for (let i = 0; i < position.count; ++i) {
			if (Math.abs(normal.getY(i)) < 0.1) angles.add(Math.round(Math.atan2(normal.getX(i),normal.getZ(i)) * 100));
		}
		for (let i = 0; i < 6; i++) assert.ok(angles.has(Math.round(i * Math.PI / 6 * 100)), id);
	}
});


test('神域结界穹顶曲面加密且维持无投影设置', () => {
	const model = buildings.find(b => b.id === 'divine_barrier').create(defaultsFor('divine_barrier'));
	const dome = model.getObjectByName('LightDome_veil');
	assert.ok(dome.geometry.index.count >= 48 * 16 * 6);
	assert.equal(dome.castShadow, false);
});

test('游戏导出保留的六条结界弧肋也采用加密曲线', () => {
	const ribs = surface('divine_barrier','GuardianPillars_ice');
	assert.ok(ribs.index.count / 3 >= 2520 + 6 * (24 - 16) * 8);
});
