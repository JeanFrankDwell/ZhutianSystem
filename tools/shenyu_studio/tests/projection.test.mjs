import test from 'node:test';
import assert from 'node:assert/strict';
import { Vector3 } from 'three';
import { gameCamera, spriteFrame } from '../src/projection.js';
import { createTemple } from '../src/temple.js';
import { defaults } from '../src/settings.js';
import { createFurnace, furnaceDefaults } from '../src/furnace.js';
import config from '../../../data/game_config.json' with { type: 'json' };

test('正交相机把每格投到 Godot 的菱形网格，建筑中心落在指定锚点', () => {
	const { grid_width, grid_height, tile_width, tile_height } = config.map;
	const camera = gameCamera(201.6, 220, 60);
	for (let x = 0; x <= grid_width; x++) {
		for (let z = 0; z <= grid_height; z++) {
			const p = new Vector3(x, 0, z).project(camera);
			const u = p.x * 201.6 / 2;
			const v = (1 - p.y) * 220 / 2 - 160;
			assert.ok(Math.abs(u - (x - z) * tile_width / 2) < 1e-6, '横坐标偏移');
			assert.ok(Math.abs(v - (x + z) * tile_height / 2) < 1e-6, '纵坐标偏移');
		}
	}
});

test('各等级最大飞檐和殿高边界在透明画布内，保留地面锚点', () => {
	const p = new Vector3();
	for (const level of [1, 2, 3, 4, 5]) {
		for (const height of [90, 120]) {
			const settings = { ...defaults, level, height, span: 112, curl: 100 };
			const f = spriteFrame(settings);
			const camera = gameCamera(f.width, f.height, f.below);
			const model = createTemple(settings);
			model.updateMatrixWorld();
			let max = 0;
			model.traverse(node => {
				if (!node.isMesh) return;
				for (let i = 0; i < node.geometry.attributes.position.count; i++) {
					node.getVertexPosition(i, p).applyMatrix4(node.matrixWorld).project(camera);
					max = Math.max(max, Math.abs(p.x), Math.abs(p.y));
				}
			});
			assert.ok(max < 1, '等级 ' + level + ' 殿高 ' + height + '% 越界 ' + max);
			assert.equal(f.below, 60);
		}
	}
});

test('信仰熔炉按 2×2 占地单独取景，极端参数下炉顶与炉基均不裁切', () => {
	const p = new Vector3();
	for (const level of [1, 5, 10]) {
		for (const girth of [88, 112]) {
			for (const height of [90, 118]) {
				const settings = { ...furnaceDefaults, level, girth, height };
				const f = spriteFrame(settings, 'faith_furnace');
				assert.equal(f.width, 134.4, '2×2 占地取景宽度应随占地缩小');
				assert.equal(f.width * f.scale, 672);
				assert.equal(f.below, 40, '保留 8 个地图像素的底部留白');
				assert.equal(f.scale, 5);
				const camera = gameCamera(f.width, f.height, f.below);
				const model = createFurnace(settings);
				model.updateMatrixWorld(true);
				let max = 0;
				model.traverse(node => {
					if (!node.isMesh) return;
					for (let i = 0; i < node.geometry.attributes.position.count; i++) {
						node.getVertexPosition(i, p).applyMatrix4(node.matrixWorld).project(camera);
						max = Math.max(max, Math.abs(p.x), Math.abs(p.y));
					}
				});
				assert.ok(max < 1, `等级 ${level} 围度 ${girth} 高度 ${height} 越界 ${max}`);
			}
		}
	}
});
