import test from 'node:test';
import assert from 'node:assert/strict';
import { Box3, Raycaster, Vector3 } from 'three';
import { getBuilding } from '../src/catalog.js';
import { gameCamera } from '../src/projection.js';
import config from '../../../data/game_config.json' with { type: 'json' };

test('浮空岛保留完整建造区，所有格子中心落在零高平台', () => {
	const island = getBuilding('island');
	assert.deepEqual(island.footprint, [config.map.grid_width, config.map.grid_height]);
	const model = island.create();
	model.updateMatrixWorld();
	assert.ok(!model.getObjectByName('MainTemple'));
	for (let row = -5.5; row < 6; row++) {
		for (let col = -5.5; col < 6; col++) {
			const ray = new Raycaster(new Vector3(row, 10, col), new Vector3(0, -1, 0));
			const hit = ray.intersectObject(model)[0];
			assert.ok(hit && Math.abs(hit.point.y) < 0.01, [row, col].join(','));
		}
	}
});

test('岛底玉核、崖壁与山峰在双画风极限参数下均在画框内', () => {
	const island = getBuilding('island');
	for (const style of ['animation', 'cel']) {
		let previous = 0;
		for (const level of [1, 2, 3]) {
			const settings = { ...island.defaults, style, level, depth: 120, canopy: 120 };
			const model = island.create(settings);
			const frame = island.frame(settings);
			const camera = gameCamera(frame.width, frame.height, frame.below);
			assert.ok(new Box3().setFromObject(model).min.y < -6);
			assert.ok(!model.getObjectByName('Cascade'), '浮岛仍包含瀑布');
			assert.equal(model.getObjectByName('Cliffs_water').material.emissive.getHex(), 0);
			for (const name of ['Cliffs', 'InkPeaks', 'JadeCore']) assert.ok(model.getObjectByName(name));
			let faces = 0;
			const vertex = new Vector3();
			model.traverse(mesh => {
				if (!mesh.isMesh) return;
				assert.ok(style === 'cel' ? mesh.material.isMeshToonMaterial : mesh.material.isMeshStandardMaterial);
				faces += mesh.geometry.index.count / 3;
				for (let index = 0; index < mesh.geometry.attributes.position.count; index++) {
					mesh.getVertexPosition(index, vertex).applyMatrix4(mesh.matrixWorld).project(camera);
					assert.ok(Math.max(Math.abs(vertex.x), Math.abs(vertex.y)) < 1);
				}
			});
			assert.ok(faces > previous);
			previous = faces;
		}
	}
});

test('赛璐璐保留岛沿花丛、崖石和树冠明暗', () => {
	const model = getBuilding('island').create({ style: 'cel' });
	assert.ok(model.getObjectByName('Grove_shine'), '缺少岛沿花丛');
	for (const name of ['Grove_pine', 'Cliffs_rock', 'Grove_moss']) {
		const mesh = model.getObjectByName(name);
		assert.ok(mesh.material.vertexColors && mesh.geometry.attributes.color, name);
	}
});

test('浮岛山峰、松冠与苔岸使用细分曲面和连续法线', () => {
	const island = getBuilding('island');
	for (const style of ['animation', 'cel']) {
		const model = island.create({ style });
		for (const name of ['InkPeaks_ridge', 'Grove_pine', 'Cliffs_moss']) {
			const geometry = model.getObjectByName(name).geometry;
			const { normal, position } = geometry.attributes;
			const first = new Vector3().fromBufferAttribute(normal, geometry.index.getX(0));
			const next = new Vector3().fromBufferAttribute(normal, geometry.index.getX(1));
			assert.ok(first.dot(next) < 0.999999 && first.dot(next) > 0.5, name + ' 曲面法线应平滑变化');
			assert.ok(geometry.index.count > position.count * 3, name + ' 应在相邻三角面之间共享顶点');
		}
	}
});
