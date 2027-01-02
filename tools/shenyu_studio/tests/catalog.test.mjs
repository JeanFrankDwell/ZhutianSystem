import test from 'node:test';
import assert from 'node:assert/strict';
import { BUILDINGS, buildingList, DEFAULT_BUILDING, getBuilding } from '../src/catalog.js';
import buildings from '../../../data/buildings.json' with { type: 'json' };

test('工作台建筑注册表用建筑 ID 关联占地、等级、参数、取景与动画', () => {
	assert.equal(DEFAULT_BUILDING, 'main_temple');
	assert.deepEqual(buildingList.map(building => building.id), [...buildings.buildings.map(entry => entry.id), 'island']);
	for (const building of buildingList) {
		assert.equal(BUILDINGS[building.id], building);
		assert.equal(getBuilding(building.id).id, building.id);
		if (building.id === 'island') continue;
		const definition = buildings.buildings.find(candidate => candidate.id === building.id);
		assert.ok(definition, '建筑配置不存在：' + building.id);
		assert.deepEqual(building.footprint, [definition.size.x, definition.size.y]);
		assert.equal(building.ranges.level[1], definition.max_level);
		assert.ok(building.defaults.level >= building.ranges.level[0]
			&& building.defaults.level <= building.ranges.level[1]);
		for (const control of building.controls) assert.ok(building.ranges[control.key], control.key);
		assert.equal(typeof building.create, 'function');
		assert.equal(typeof building.frame, 'function');
		assert.equal(typeof building.lights, 'function');
		assert.ok(building.animation.object && building.animation.clip);
	}
	assert.throws(() => getBuilding('missing_building'), /未知建筑/);
});

test('双画风将顶点集中到建筑曲面，限制空岛重复植被开销', () => {
	const budgets = {
		main_temple: { animation: [134000, 158000], cel: [25000, 30500] },
		faith_furnace: { animation: [51000, 60000], cel: [18000, 21500] },
		island: { animation: [0, 190000], cel: [0, 75000] },
	};
	const failures = [];
	for (const building of buildingList) {
		for (const style of ['animation', 'cel']) {
			let count = 0;
			building.create({ style }).traverse(mesh => {
				if (mesh.isMesh) count += mesh.geometry.attributes.position.count;
			});
			const [min, max] = budgets[building.id]?.[style] ?? [500, style === 'cel' ? 35000 : 145000];
			if (count < min || count > max) failures.push([building.id, style, count]);
		}
	}
	assert.deepEqual(failures, []);
});
