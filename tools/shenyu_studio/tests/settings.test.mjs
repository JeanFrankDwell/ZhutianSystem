import test from 'node:test';
import assert from 'node:assert/strict';
import { readSettings, defaults, defaultsFor } from '../src/settings.js';

test('新建与重置三种模型默认赛璐璐', () => {
	for (const id of ['main_temple', 'faith_furnace', 'island']) assert.equal(defaultsFor(id).style, 'cel');
});
import { furnaceDefaults } from '../src/furnace.js';

test('只接受本工具的主神殿参数，越界值和损坏文件不污染当前模型', () => {
	const make = (patch) => JSON.stringify({ version: 1, building: 'main_temple', parameters: { ...defaults, ...patch } });
	assert.deepEqual(readSettings(make({ level: 2 })), { ...defaults, level: 2 });
	for (const candidate of [make({ level: 0 }), make({ curl: 105 }), make({ palette: 'toString' }),
		make({ strength: '100' }), make({ height: null }), make({ glow: 1 }), '{}', 'broken',
		make({}).replace('main_temple', 'unknown_building')]) {
		assert.throws(() => readSettings(candidate));
	}
});

test('画风预设写入方案并可校验，旧版方案默认沿用 3D 动画', () => {
	const make = (patch) => JSON.stringify({ version: 1, building: 'main_temple', parameters: { ...defaults, ...patch } });
	for (const style of ['animation', 'cel']) {
		assert.equal(readSettings(make({ style })).style, style);
	}
	assert.throws(() => readSettings(make({ style: 'oil-painting' })), /画风/);
	assert.equal(readSettings(make({ style: 'pixel' })).style, 'cel', '旧像素方案转赛璐璐');
	assert.equal(readSettings(make({ style: 'hd2d' })).style, 'cel');
	const legacy = JSON.parse(make({}));
	delete legacy.parameters.style;
	assert.equal(readSettings(JSON.stringify(legacy)).style, 'animation');
});

test('信仰熔炉方案按建筑 ID 读取，支持 1–10 级与独立结构参数范围', () => {
	const make = (patch = {}) => JSON.stringify({
		version: 1, building: 'faith_furnace',
		parameters: { ...furnaceDefaults, ...patch },
	});
	assert.deepEqual(readSettings(make({ level: 7, girth: 108 })), {
		...furnaceDefaults, level: 7, girth: 108,
	});
	for (const candidate of [
		make({ level: 0 }), make({ level: 11 }), make({ girth: 87 }), make({ girth: 113 }),
		make({ height: 89 }), make({ height: 119 }), make({ girth: '100' }),
		make({ palette: 'toString' }), make({ glow: 1 }), make({ style: 'oil-painting' }),
	]) {
		assert.throws(() => readSettings(candidate));
	}
});

test('主神殿与信仰熔炉方案互不混淆，旧版主神殿缺省画风仍可载入', () => {
	const legacy = JSON.stringify({
		version: 1, building: 'main_temple',
		parameters: { ...defaults },
	});
	const parsed = JSON.parse(legacy);
	delete parsed.parameters.style;
	assert.equal(readSettings(JSON.stringify(parsed)).style, 'animation');
	assert.throws(() => readSettings(legacy.replace('main_temple', 'faith_furnace')));
	assert.throws(() => readSettings(JSON.stringify({
		version: 1, building: 'faith_furnace', parameters: { ...defaults },
	})));
});
