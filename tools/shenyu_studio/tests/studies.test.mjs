import test from 'node:test';
import assert from 'node:assert/strict';
import { Box3 } from 'three';
import { getBuilding } from '../src/catalog.js';
import { readScheme, defaultsFor } from '../src/settings.js';

const samples = ['main_temple', 'faith_furnace', 'observatory'];
test('其余六座建筑可选择庭院并保留原版、动画与占地', () => {
	for (const id of ['projection_gate', 'system_lab', 'ascension_platform', 'celestial_treasury', 'training_arena', 'divine_barrier']) {
		const config = getBuilding(id);
		const options = { ...defaultsFor(id), study: 'garden' };
		const model = config.create(options);
		assert.ok(model.getObjectByName('garden')?.children.length, id);
		assert.ok(model.getObjectByName(config.animation.object));
		assert.equal(config.create(defaultsFor(id)).getObjectByName('garden'), undefined);
		assert.deepEqual(readScheme(JSON.stringify({ version: 1, building: id, parameters: options })).settings, options);
		model.updateMatrixWorld();
		const box = new Box3().setFromObject(model.getObjectByName('garden'), true);
		assert.ok(box.min.y >= -0.00001, id + ' 庭院不得沉入地面');
		for (const edge of [box.min, box.max]) {
			assert.ok(Math.abs(edge.x) <= config.footprint[0]/2 && Math.abs(edge.z) <= config.footprint[1]/2, id);
		}
	}
});
test('样板补齐檐铃悬线并收减炉腹纹样与星盘装饰', () => {
	const count = (id, name, study) => getBuilding(id).create({ ...defaultsFor(id), study })
		.getObjectByName(name).geometry.index.count;
	assert.ok(count('main_temple', 'LowerRoof_gold', 'painted') > count('main_temple', 'LowerRoof_gold'));
	assert.ok(count('faith_furnace', 'FurnaceBody_gold', 'ink') < count('faith_furnace', 'FurnaceBody_gold'));
	assert.ok(count('observatory', 'StarTower_gold', 'garden') < count('observatory', 'StarTower_gold'));
});
for (const id of samples) test(id + ' 四种样板保留占地、动画与原版母版', () => {
	const config = getBuilding(id);
	const options = defaultsFor(id);
	const signature = model => {
		const colors = [];
		model.traverse(node => { if (node.isMesh) colors.push(node.material.color.getHex()); });
		return colors.join();
	};
	const colors = new Set([signature(config.create(options))]);
	const master = signature(config.create({ style: 'animation' }));
	for (const study of ['painted', 'ink', 'garden', 'relic']) {
		const model = config.create({ ...options, study });
		assert.ok(!colors.has(signature(model)), study + ' 应有独立配色');
		colors.add(signature(model));
		assert.equal(signature(config.create({ style: 'animation', study })), master);
		assert.ok(model.getObjectByName(config.animation.object));
		if (['garden', 'relic'].includes(study)) assert.ok(model.getObjectByName(study));
		for (const level of config.ranges.level) {
			const bounds = new Box3().setFromObject(config.create({ ...options, study, level }), true);
			assert.ok(Math.abs(bounds.min.y) < 0.00001);
			for (const edge of [bounds.min, bounds.max]) {
				assert.ok(Math.abs(edge.x) <= config.footprint[0] / 2 + 0.00001);
				assert.ok(Math.abs(edge.z) <= config.footprint[1] / 2 + 0.00001);
			}
		}
	}
});
test('样板 JSON 往返并拒绝不支持的组合', () => {
	const read = (building, study) => readScheme(JSON.stringify({
		version: 1, building, parameters: { ...defaultsFor(building), study },
	}));
	assert.equal(read('main_temple', 'ink').settings.study, 'ink');
	assert.throws(() => read('system_lab', 'ink'));
	assert.throws(() => read('observatory', 'unknown'));
});
