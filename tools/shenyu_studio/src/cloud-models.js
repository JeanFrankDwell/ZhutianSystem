import {
	BufferGeometry, Float32BufferAttribute, Group, InstancedMesh, Object3D, ShaderMaterial,
} from 'three';
import { MarchingCubes } from 'three/addons/objects/MarchingCubes.js';
import { mergeVertices } from 'three/addons/utils/BufferGeometryUtils.js';

const profiles = [
	['层海', [14,5.4,12], [
		[0,-.14,0,.82,.46,.8],[-.36,.12,.16,.39,.38,.47],
		[.18,.18,-.24,.47,.53,.44],[.49,.06,.2,.29,.32,.38],[0,.1,.42,.32,.39,.34],
	]],
	['双峰', [10.8,5.1,9.5], [
		[0,-.23,0,.83,.3,.63],[-.38,.02,-.1,.34,.64,.49],
		[.25,.11,0,.38,.68,.52],[.56,-.05,.1,.23,.35,.4],[-.14,-.09,.34,.32,.38,.39],
	]],
	['积云', [9.6,5.3,9.3], [
		[-.05,.09,0,.48,.71,.48],[-.44,-.11,-.04,.35,.42,.46],
		[.41,-.19,-.15,.38,.4,.47],[.2,-.14,.34,.36,.42,.39],[-.27,-.23,.4,.36,.29,.33],
	]],
	['弦月', [11.2,6,10.8], [
		[-.64,-.21,.3,.16,.19,.3],[-.47,-.12,0,.26,.35,.37],
		[-.25,.07,-.32,.32,.51,.37],[.11,.02,-.44,.31,.54,.32],
		[.44,-.1,-.29,.3,.37,.32],[.64,-.18,.01,.16,.25,.35],
	]],
	['云丘', [11,5.25,9.7], [
		[0,-.16,0,.8,.49,.67],[-.41,.02,.13,.38,.48,.48],
		[-.08,.14,-.19,.39,.54,.48],[.36,.07,-.16,.42,.51,.45],
		[.21,.02,.35,.36,.4,.42],[-.32,-.13,-.4,.36,.36,.39],
	]],
];

function sculpt(size, lobes, material) {
	const steps = 26;
	const caps = lobes.flatMap(([cx,cy,cz,rx,ry,rz],index)=>{
		const radius = Math.min(rx,ry,rz);
		return Array.from({length:3},(_,part)=>{
			const angle = part*2.4+index;
			const arc = .62+part*.4;
			const width = radius*(.42+.09*Math.sin(angle));
			return [cx+rx*Math.sin(arc)*Math.cos(angle)*.76,
				cy+ry*Math.cos(arc)*.8,cz+rz*Math.sin(arc)*Math.sin(angle)*.8,
				width*1.13,width,width];
		});
	});
	lobes = [...lobes,...caps];
	const mold = new MarchingCubes(steps,material,false,false,12000);
	mold.isolation = 0;
	let index = 0;
	for(let z=0;z<steps;z++) for(let y=0;y<steps;y++) for(let x=0;x<steps;x++) {
		let field = -10;
		for(const [cx,cy,cz,rx,ry,rz] of lobes) {
			const value = 1-Math.hypot((2*x/steps-1-cx)/rx,(2*y/steps-1-cy)/ry,(2*z/steps-1-cz)/rz);
			const blend = Math.max(0,.19-Math.abs(field-value));
			field = Math.max(field,value)+blend*blend/.76;
		}
		mold.field[index++] = field;
	}
	mold.update();
	const shape = new BufferGeometry();
	shape.setAttribute('position',new Float32BufferAttribute(mold.positionArray.slice(0,mold.count*3),3));
	shape.setAttribute('normal',new Float32BufferAttribute(mold.normalArray.slice(0,mold.count*3),3));
	shape.scale(...size);
	mold.geometry.dispose();
	return mergeVertices(shape);
}

function cloudMaterial(uniforms) {
	return new ShaderMaterial({
		uniforms,
		vertexShader: `
			varying vec3 surface;
			varying vec3 facing;
			void main(){
				vec4 world = modelMatrix * instanceMatrix * vec4(position,1.);
				surface = world.xyz;
				facing = normalize(mat3(instanceMatrix)*normal);
				gl_Position = projectionMatrix*viewMatrix*world;
			}`,
		fragmentShader: `
			uniform vec3 tones[7];
			uniform float cel;
			varying vec3 surface;
			varying vec3 facing;
			void main(){
				float radius = length(surface.xz);
				float height = smoothstep(-5.,-.25,surface.y);
				float light = dot(normalize(facing),normalize(vec3(-.51,1.,-.21)));
				float smoothLight = clamp(.16+.37*light+.43*height,0.,1.);
				float steps = .17+.27*smoothstep(.28,.35,smoothLight)
					+.26*smoothstep(.53,.61,smoothLight)+.3*smoothstep(.8,.85,smoothLight);
				float value = mix(smoothLight,steps,cel*.53);
				vec3 cloud = mix(tones[4],tones[5],smoothstep(.1,.72,value));
				cloud = mix(cloud,tones[6],smoothstep(.52,.96,value));
				cloud *= .89+.11*height;
				float mist = smoothstep(11.,30.,radius)*.87;
				gl_FragColor = vec4(mix(cloud,tones[1],mist),1.);
				#include <colorspace_fragment>
			}`,
	});
}

export function createCloudModels(uniforms) {
	const models = new Group();
	const material = cloudMaterial(uniforms);
	const transform = new Object3D();
	const groups = profiles.map(([name,size,lobes])=>{
		const mesh = new InstancedMesh(sculpt(size,lobes,material),material,170);
		mesh.name = name;
		mesh.frustumCulled = false;
		models.add(mesh);
		return mesh;
	});
	let seed = 4231;
	const random = ()=>(seed=seed*16807%2147483647)/2147483647;
	const placements = [];
	for(let layer=0;layer<3;layer++) {
		const count = [9,9,6][layer];
		const step = 84/count;
		for(let row=0;row<count;row++) for(let column=0;column<count;column++) {
			const shape = layer===0 ? 0 : layer===1 ? 1+(column+row)%3 : 4;
			placements.push({
				shape, layer, x: (column+.5*(row%2)+random()*.32)*step,
				z:(row+.22+random()*.48)*step-42,
				y:[-7.1,-5.5,-4.7][layer]+(random()-.5)*1.1,
				yaw:(random()-.5)*Math.PI*2,
				size:.94+random()*.14, phase:random()*6.28,
			});
		}
	}
	function update(time,density) {
		for(const mesh of groups) mesh.count=0;
		for(const {shape,layer,x,y,z,yaw,size,phase} of placements) {
			const mesh = groups[shape];
			const east = (x+time*[.29,.51,.78][layer])%84-42;
			const south = (z+42+time*[.08,.12,.19][layer])%84-42+Math.sin(time*.16+phase)*.62;
			const spread = size*(layer===0 ? 1.08 : .83+.17*density);
			transform.position.set(east,y+.24*Math.sin(time*.32+phase)+.48*(density-1),south);
			transform.rotation.y = yaw;
			transform.scale.set(spread,size,spread);
			transform.updateMatrix();
			mesh.setMatrixAt(mesh.count++,transform.matrix);
		}
		for(const mesh of groups) mesh.instanceMatrix.needsUpdate = true;
	}
	return {models,update};
}
