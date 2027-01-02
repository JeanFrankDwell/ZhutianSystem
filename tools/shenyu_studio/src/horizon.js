import { BufferGeometry, Color, Float32BufferAttribute, Group, Mesh, PlaneGeometry, ShaderMaterial } from 'three';
import { volume } from './cloud-volume.js';
import { createCloudModels } from './cloud-models.js';

const palettes = {
	6: ['6588b7','ffdfbf','fff2bc','57799a','849ec2','ded8e5','fff3dc'],
	12: ['2879af','d4edf3','fff7bd','346e84','659dc3','b4d7ed','fffdf1'],
	18: ['575486','ffb379','ffe09b','504977','807baa','f2aa9d','ffe3b3'],
	0: ['09132f','5184aa','eaffff','122648','254678','4576a4','9fcbe1'],
};

function material(uniforms, body) {
	return new ShaderMaterial({
		uniforms,
		vertexShader: `
			varying vec3 facing;
			varying vec3 local;
			void main(){
				local = position;
				facing = normalize(normalMatrix * normal);
				gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.);
			}`,
		fragmentShader: `
			uniform vec3 tones[7];
			uniform float night, cel, depth;
			varying vec3 facing;
			varying vec3 local;
			void main(){
				${body}
				gl_FragColor = vec4(rgb,1.);
				#include <colorspace_fragment>
			}`,
	});
}

const skyShader = `
	float t = smoothstep(-1.,14.,local.y);
	vec3 rgb = mix(tones[1],tones[0],t);
	float radius = length(local.xy - vec2(-9.8,7.5));
	rgb = mix(rgb, tones[2], (.49-.28*night)*exp(-radius*.39));
	rgb = mix(rgb, tones[2], 1.-smoothstep(1.43,1.48,radius));
	rgb += tones[2]*.095*(1.-smoothstep(.01,.045,abs(radius-1.75)));
	vec2 cell = local.xy*1.6;
	float seed = fract(sin(dot(floor(cell),vec2(13.81,76.37)))*4278.34);
	float star = length(fract(cell)-.18-.62*fract(vec2(seed*58.,seed*17.)));
	rgb += night*step(.81,seed)*smoothstep(1.9,3.,radius)*(.3+.7*seed)*(1.-smoothstep(.0,.055,star));`;

const peakShader = `
	float side = dot(normalize(facing),vec3(-.76,.35,.45));
	float veil = smoothstep(-6.,5.,local.y);
	vec3 rock = mix(tones[3],tones[1],.055+.14*smoothstep(.25,.29,side)+.09*max(side,0.));
	vec3 rgb = mix(tones[1],rock,depth*(.27+.73*veil)*smoothstep(-9.,-3.,local.y));`;

function peaks(random, layer) {
	const vertices = [];
	for (let base = -44; base < 44; base += 1.2 + random()*3) {
		const top = 2 + random()*5 + 1.4*Math.sin(base*.45+layer) - layer*.7;
		const width = 1.2 + random()*3;
		const lean = (random()-.5)*2;
		const ridge = Array.from({length:14}, () => .6 + random()*.5);
		const rings = [];
		for (let level=0; level<=18; level++) {
			const fraction = level/18;
			const row = [];
			for (let side=0; side<14; side++) {
				const angle = side*Math.PI/7;
				const radius = width*ridge[side]*(.07+Math.pow(fraction,.43))*(.86+random()*.28);
				row.push([base+lean*fraction+radius*Math.cos(angle),top-(top+15)*fraction,radius*Math.sin(angle)]);
			}
			rings.push(row);
			if (!level) continue;
			const last = rings[level-1];
			for (let side=0; side<14; side++) {
				const next = (side+1)%14;
				vertices.push(...last[side],...last[next],...row[side],...row[side],...last[next],...row[next]);
			}
		}
	}
	const geometry = new BufferGeometry();
	geometry.setAttribute('position', new Float32BufferAttribute(vertices,3));
	geometry.computeVertexNormals();
	return geometry;
}

export function createHorizon(camera) {
	let seed = 941;
	const random = () => (seed = seed*16807%2147483647)/2147483647;
	const root = new Group();
	camera.add(root);
	const tones = {value: palettes[12].map(hex=>new Color('#'+hex))};
	const night = {value:0}, cel = {value:1};
	const uniforms = {tones,night,cel};
	const sky = new Mesh(new PlaneGeometry(200,100),material(uniforms,skyShader));
	sky.position.z = -91;
	root.add(sky);
	for(let layer=0;layer<3;layer++){
		const range = new Mesh(peaks(random,layer),material({...uniforms,depth:{value:.32+layer*.29}},peakShader));
		range.position.z = -80+layer*10;
		root.add(range);
	}
	const clouds = volume(uniforms);
	const field = createCloudModels(uniforms);
	return {
		clouds, cel, models:field.models,
		setHour(hour) {
			tones.value.forEach((color,index)=>color.set('#'+palettes[hour][index]));
			night.value = Number(hour===0);
		},
		update(time) {
			const scale = Math.max(camera.top/12.8,camera.right/36)/camera.zoom;
			root.scale.set(scale,scale,1);
			clouds.material.uniforms.clock.value = time;
			if(field.models.visible) field.update(time,clouds.material.uniforms.density.value);
		},
	};
}
