import test from 'node:test';
import assert from 'node:assert/strict';
import { OrthographicCamera, Matrix4, Vector3 } from 'three';
import { createHorizon } from '../src/horizon.js';

test('五种实体云使用独立网格，分层铺满岛外并错速移动', () => {
	const sky = createHorizon(new OrthographicCamera());
	assert.ok(sky.models?.isGroup,'应提供独立的模型云层');
	const meshes = sky.models.children;
	assert.equal(meshes.length,5);
	assert.equal(new Set(meshes.map(mesh=>mesh.geometry.uuid)).size,5);
	const matrix = new Matrix4();
	const sample = time => {
		sky.update(time);
		return meshes.map(mesh=>{
			assert.ok(mesh.isInstancedMesh && mesh.count>1);
			mesh.geometry.computeBoundingBox();
			assert.ok(mesh.geometry.boundingBox.max.y>0 && mesh.geometry.boundingBox.min.y<0);
			mesh.getMatrixAt(0,matrix);
			return matrix.elements[12];
		});
	};
	const initial = sample(0);
	const speeds = sample(2).map((x,index)=>Math.round((x-initial[index])*100));
	assert.ok(speeds.every(speed=>speed!==0));
	assert.ok(new Set(speeds).size>=2);
});

test('云层横穿岛心，所有实例在各档云量下保持厚实', () => {
	const sky = createHorizon(new OrthographicCamera());
	const matrix = new Matrix4();
	for (const density of [.1,1,2.2]) {
		sky.clouds.material.uniforms.density.value = density;
		const crossings = new Set();
		for (const time of [0,12,30,60,90,120,150,180]) {
			sky.update(time);
			for (const mesh of sky.models.children) {
				mesh.geometry.computeBoundingBox();
				const size = mesh.geometry.boundingBox.getSize(new Vector3());
				for(let index=0;index<mesh.count;index++) {
					mesh.getMatrixAt(index,matrix);
					const scale = new Vector3().setFromMatrixScale(matrix);
					assert.ok(size.y*scale.y>=4 && size.x*scale.x>=10,mesh.name+'过薄或过小');
					if(Math.hypot(matrix.elements[12],matrix.elements[14])<7) crossings.add(mesh.name);
				}
			}
		}
		assert.equal(crossings.size,5);
	}
});
