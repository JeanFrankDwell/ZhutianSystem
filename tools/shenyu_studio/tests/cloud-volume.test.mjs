import assert from 'node:assert/strict';
import test from 'node:test';
import { OrthographicCamera } from 'three';
import { createHorizon } from '../src/horizon.js';

test('环岛云使用世界空间体积密度，四周有云，岛心与台面留空', () => {
	const camera = new OrthographicCamera();
	const {clouds} = createHorizon(camera);
	assert.ok(!camera.getObjectById(clouds.id),'近岛云不能挂在相机上');
	const field = clouds.material.uniforms.field.value;
	assert.ok(field.isData3DTexture);
	const {width,height,depth,data} = field.image;
	const density = (x,y,z) => data[2*((z*height+y)*width+x)];
	const sectors = new Set();
	for(let z=0;z<depth;z+=2) for(let x=0;x<width;x+=2) {
		const dx = x-width/2, dz = z-depth/2;
		for(let y=0;y<height;y+=2) {
			if(density(x,y,z)<40) continue;
			assert.ok(Math.hypot(dx,dz)>width*.18);
			sectors.add(Math.floor((Math.atan2(dz,dx)+Math.PI)*12/(2*Math.PI))%12);
		}
	}
	assert.equal(sectors.size,12);
});
