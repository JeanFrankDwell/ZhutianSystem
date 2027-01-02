import { BufferGeometry, Group, Mesh, MeshBasicMaterial, Uint8BufferAttribute, Vector3 } from 'three';
import { GLTFExporter } from 'three/addons/exporters/GLTFExporter.js';
import { mergeGeometries, mergeVertices } from 'three/addons/utils/BufferGeometryUtils.js';
import { writeFile } from 'node:fs/promises';
import { buildingList } from './src/catalog.js';
import { lobbySettings } from './src/settings.js';
import { createCloudModels } from './src/cloud-models.js';

globalThis.FileReader = class {
	async readAsArrayBuffer(blob) {
		this.result = await blob.arrayBuffer();
		this.onloadend();
	}
};

const library = new Group();
const paint = new MeshBasicMaterial({ vertexColors:true });
for (const entry of buildingList) {
	const root = entry.create(lobbySettings(entry.id));
	root.updateMatrixWorld();
	const motion = entry.id === 'island' ? null : root.getObjectByName(entry.animation.object);
	const pivot = new Vector3();
	const dynamic = new Set();
	const moving = [];
	if (entry.id !== 'island') {
		motion.getWorldPosition(pivot);
		motion.traverse(node => dynamic.add(node));
		// 炉焰与火星共用炉口轴心，游戏中一起起伏。
		if (entry.id === 'faith_furnace') root.getObjectByName('Flames').traverse(node => dynamic.add(node));
	}
	const parts = [];
	root.traverse(part=>{
		if(!part.isMesh || part.material.opacity<.35) return;
		const mesh = part.geometry.clone().applyMatrix4(part.matrixWorld);
		if (dynamic.has(part)) mesh.translate(-pivot.x, -pivot.y, -pivot.z);
		const geometry = new BufferGeometry();
		for (const name of ['position','normal']) geometry.setAttribute(name,mesh.attributes[name]);
		const colors = [];
		const base = part.material.color.clone();
		if(part.material.emissive) base.add(part.material.emissive.clone().multiplyScalar(part.material.emissiveIntensity));
		for(let index=0;index<mesh.attributes.position.count;index++){
			const color = base.clone();
			if(mesh.attributes.color) color.multiply(base.clone().fromBufferAttribute(mesh.attributes.color,index));
			for(const value of color.toArray()) colors.push(Math.round(255*Math.min(1,Math.sqrt(value))));
		}
		geometry.setAttribute('color',new Uint8BufferAttribute(colors,3,true));
		geometry.index = mesh.index;
		const batch = dynamic.has(part) ? moving : parts;
		batch.push(mesh.index ? geometry.toNonIndexed() : geometry);
	});
	const model = new Mesh(mergeVertices(mergeGeometries(parts)),paint);
	model.name = entry.id;
	library.add(model);
	if (motion) {
		const rotor = new Mesh(mergeVertices(mergeGeometries(moving)), paint);
		rotor.name = entry.id + '_motion';
		rotor.position.copy(pivot);
		library.add(rotor);
	}
}
const {models} = createCloudModels({});
models.children.forEach((cloud,index)=>{
	const model = new Mesh(cloud.geometry,paint);
	model.name = 'cloud_'+index;
	library.add(model);
});
const data = await new GLTFExporter().parseAsync(library,{binary:true});
await writeFile(new URL('../../assets/buildings/lobby_orbit.glb',import.meta.url),Buffer.from(data));
console.log(data.byteLength);
