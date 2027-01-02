import test from 'node:test';
import assert from 'node:assert/strict';
import { Box3, Vector3 } from 'three';
import { createTemple } from '../src/temple.js';
import buildings from '../../../data/buildings.json' with { type: 'json' };

test('主神殿台基与 3×3 占地重合，地面为零，中心为原点', () => {
	const model = createTemple();
	const { size } = buildings.buildings.find(b => b.id === 'main_temple');
	const bounds = new Box3().setFromObject(model, true);
	assert.deepEqual(bounds.min.toArray(), [-size.x / 2, 0, -size.y / 2]);
	assert.deepEqual([bounds.max.x, bounds.max.z], [size.x / 2, size.y / 2]);
	assert.ok(bounds.max.y > 0);
});

test('提升飞檐起翘幅度时，双层屋顶外角升高，屋脊位置保持不变', () => {
	function roofEdges(curl) {
		const model = createTemple({ curl });
		model.updateMatrixWorld();
		return ['LowerRoof', 'UpperRoof'].map(name => {
			const roof = model.getObjectByName(name);
			assert.ok(roof, '缺少独立的曲面屋顶 ' + name);
			const bounds = new Box3().setFromObject(roof, true);
			let corner = 0;
			roof.traverse(o => {
				if (!o.isMesh) return;
				const p = new Vector3();
				for (let i = 0; i < o.geometry.attributes.position.count; i++) {
					o.getVertexPosition(i, p).applyMatrix4(o.matrixWorld);
					if (p.x > bounds.max.x * 0.93 && p.z > bounds.max.z * 0.93) corner = Math.max(corner, p.y);
				}
			});
			return { corner, ridge: bounds.max.y };
		});
	}
	const low = roofEdges(20);
	const high = roofEdges(85);
	for (const [i, roof] of high.entries()) {
		assert.ok(roof.corner - low[i].corner > 0.06);
		assert.equal(roof.ridge, low[i].ridge);
	}
});

test('主神殿五个等级逐层增加构件，均保持在同一占地内', () => {
	const def = buildings.buildings.find(b => b.id === 'main_temple');
	let previous = 0;
	for (let level = 1; level <= def.max_level; level++) {
		const temple = createTemple({ level });
		const bounds = new Box3().setFromObject(temple, true);
		assert.deepEqual(bounds.min.toArray(), [-1.5, 0, -1.5]);
		assert.deepEqual([bounds.max.x, bounds.max.z], [1.5, 1.5]);
		let triangles = 0;
		temple.traverse(part => {
			if (part.isMesh) triangles += part.geometry.index.count / 3;
		});
		assert.ok(triangles > previous, '等级 ' + level + ' 没有新的结构');
		previous = triangles;
	}
});

test('调整檐宽、殿高与配色后，保持台基尺寸并改变实际网格和材质', () => {
	const original = createTemple();
	const custom = createTemple({ palette: 'sun', span: 110, height: 110 });
	const bounds = (model, name) => {
		model.updateMatrixWorld();
		return new Box3().setFromObject(model.getObjectByName(name), true);
	};
	assert.ok(bounds(custom, 'LowerRoof').max.x > bounds(original, 'LowerRoof').max.x);
	assert.ok(bounds(custom, 'MainHall').max.y > bounds(original, 'MainHall').max.y);
	assert.notEqual(custom.getObjectByName('UpperRoof_tile').material.color.getHex(),
		original.getObjectByName('UpperRoof_tile').material.color.getHex());
	assert.ok(bounds(custom, 'Terrace').equals(bounds(original, 'Terrace')));
});
