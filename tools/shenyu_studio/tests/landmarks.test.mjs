import test from 'node:test';
import assert from 'node:assert/strict';
import { Box3, Vector3 } from 'three';
import { getBuilding } from '../src/catalog.js';
import { defaultsFor, readScheme } from '../src/settings.js';
import { gameCamera } from '../src/projection.js';
import data from '../../../data/buildings.json' with { type: 'json' };

for (const entry of data.buildings.slice(2)) {
	test(entry.name + ' 双画风、占地、等级、动作与极限参数', () => {
		const building = getBuilding(entry.id);
		assert.equal(building.name, entry.name);
		assert.equal(defaultsFor(entry.id).style, 'cel');
		const { x: width, y: depth } = entry.size;
		for (const style of ['cel', 'animation']) {
			let previous = 0;
			for (let level = 1; level <= entry.max_level; level++) {
				for (const height of building.ranges.height) {
					const parameters = { ...building.defaults, height, style, level };
					const scheme = JSON.stringify({ version: 1, building: entry.id, parameters });
					assert.deepEqual(readScheme(scheme).settings, parameters);
					const root = building.create(parameters);
					assert.ok(root.getObjectByName(building.animation.object));
					const bounds = new Box3().setFromObject(root, true);
					assert.deepEqual(bounds.min.toArray(), [-width / 2, 0, -depth / 2]);
					assert.deepEqual([bounds.max.x, bounds.max.z], [width / 2, depth / 2]);
					const frame = building.frame(parameters);
					const camera = gameCamera(frame.width, frame.height, frame.below);
					const point = new Vector3();
					let count = 0;
					root.traverse(mesh => {
						if (!mesh.isMesh) return;
						assert.ok(style === 'cel' ? mesh.material.isMeshToonMaterial : mesh.material.isMeshStandardMaterial);
						const size = mesh.geometry.attributes.position.count;
						count += size;
						for (let index = 0; index < size; index++) {
							mesh.getVertexPosition(index, point).applyMatrix4(mesh.matrixWorld).project(camera);
							assert.ok(Math.max(Math.abs(point.x), Math.abs(point.y)) < 1, mesh.name);
						}
					});
					if (height === building.ranges.height[1]) {
						assert.ok(count > previous);
						previous = count;
					}
				}
			}
		}
	});
}
