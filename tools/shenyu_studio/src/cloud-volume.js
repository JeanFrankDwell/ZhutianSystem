import {
	BackSide, BoxGeometry, Data3DTexture, DepthTexture, LinearFilter, Mesh,
	RGFormat, ShaderMaterial, Vector2, WebGLRenderTarget,
} from 'three';
import { ImprovedNoise } from 'three/addons/math/ImprovedNoise.js';

function densityTexture() {
	const width = 208, height = 60;
	const data = new Uint8Array(width*height*width*2);
	const noise = new ImprovedNoise();
	const stride = width*height;
	for(let z=0;z<width;z++) for(let x=0;x<width;x++) {
		const east = (x+.5)*36/width-18, south = (z+.5)*36/width-18;
		const radius = Math.hypot(east,south);
		if(radius<7 || radius>17.8) continue;
		const angle = Math.atan2(south,east);
		const ridge = 11.25+.66*Math.sin(5*angle)+.52*Math.cos(9*angle);
		const drift = Math.sin(4*angle+.3)+.6*Math.sin(9*angle);
		const billow = .5+.5*Math.cos(11*angle+.8*Math.sin(angle*6));
		const thickness = 1.2+.85*billow+.46*drift;
		for(let y=1;y<height-1;y++) {
			const up = (y+.5)*10/height-7;
			const vertical = up+2.35-.72*drift-.5*billow;
			const main = 1-Math.hypot((radius-ridge)/(2.55+.7*billow),vertical/thickness);
			const wisp = .62-Math.hypot((radius-9.9-.65*drift)/3.7,(up+3.8+.56*Math.sin(angle*6))/.98);
			const outer = .69-Math.hypot((radius-14-.8*drift)/3.8,(up+3.4-drift)/2.5);
			const base = Math.max(main,wisp,outer);
			if(base<-.85) continue;
			let detail = 0;
			for(let octave=0;octave<4;octave++) {
				const frequency = .53*2**octave;
				detail += noise.noise(east*frequency,up*frequency,south*frequency)*.77*.54**octave;
			}
			const edge = Math.min(1,(17.8-radius)*1.8,(radius-7)*2,(3-up)*1.6);
			const density = Math.max(0,Math.min(1,(base+detail-.08)*1.65))*edge;
			data[2*(z*stride+y*width+x)] = Math.round(255*density);
		}
	}
	for(let z=0;z<width;z++) for(let y=0;y<height;y++) for(let x=0;x<width;x++) {
		const index = z*stride+y*width+x;
		if(!data[2*index]) continue;
		let shade = 0;
		for(let step=1;step<22 && y+step<height && x>=step;step+=2) {
			shade += data[2*(index+step*width-Math.round(step*.67))]/255;
		}
		data[2*index+1] = Math.round(255*Math.exp(-shade*.32));
	}
	const field = new Data3DTexture(data,width,height,width);
	field.format = RGFormat;
	field.minFilter = field.magFilter = LinearFilter;
	field.needsUpdate = true;
	return field;
}

export function volume(uniforms) {
	const material = new ShaderMaterial({
		transparent:true, depthTest:false, depthWrite:false, side:BackSide,
		uniforms: {
			...uniforms, field:{value:densityTexture()}, clock:{value:0}, density:{value:1},
			surface:{value:null}, resolution:{value:new Vector2()},
		},
		vertexShader: `
			varying float depthRange;
			varying vec3 exitPoint;
			void main(){
				depthRange = -2./projectionMatrix[2].z;
				exitPoint = (modelMatrix * vec4(position,1.)).xyz;
				gl_Position = projectionMatrix * viewMatrix * vec4(exitPoint,1.);
			}`,
		fragmentShader: `
			precision highp sampler3D;
			uniform sampler3D field;
			uniform sampler2D surface;
			uniform vec2 resolution;
			uniform vec3 tones[7];
			uniform float clock, density;
			varying float depthRange;
			varying vec3 exitPoint;
			void main(){
				vec3 eye = vec3(viewMatrix[0].z,viewMatrix[1].z,viewMatrix[2].z);
				vec3 size = vec3(36.,10.,36.);
				vec3 origin = exitPoint+vec3(0.,2.,0.);
				vec3 farFace = (size*.5-sign(eye)*origin)/max(abs(eye),vec3(1e-6));
				farFace = mix(vec3(1000.),farFace,step(vec3(1e-5),abs(eye)));
				float span = min(farFace.x,min(farFace.y,farFace.z));
				float depth = texture2D(surface,gl_FragCoord.xy/resolution).x;
				float end = max(0., (gl_FragCoord.z-depth)*depthRange);
				if(span<=end) discard;
				float stepSize = max(.18,(span-end)/94.);
				float jitter = fract(52.982*fract(dot(gl_FragCoord.xy,vec2(.06711,.00584))));
				float phase = clock*.018;
				mat2 turn = mat2(cos(phase),sin(phase),-sin(phase),cos(phase));
				vec4 cloud = vec4(0.);
				for(int i=0;i<96;i++){
					float distanceToExit = span-(float(i)+jitter)*stepSize;
					if(distanceToExit<=end || cloud.a>.99) break;
					vec3 point = origin+eye*distanceToExit;
					point.xz = turn*point.xz;
					float radius = length(point.xz);
					if(radius<7. || radius>17.8) continue;
					point.y += .17*sin(point.x*.73+point.z*.45+clock*.26);
					vec2 sampleData = texture(field,point/size+.5).rg;
					if(sampleData.r<.004) continue;
					float alpha = 1.-exp(-sampleData.r*stepSize*1.52*density);
					float brightness = clamp(sampleData.g*.82+.18+point.y*.085,0.,1.);
					vec3 light = mix(tones[4],tones[5],smoothstep(.14,.69,brightness));
					light = mix(light,tones[6],smoothstep(.63,1.,brightness));
					cloud += (1.-cloud.a)*alpha*vec4(light,1.);
				}
				if(cloud.a<.002) discard;
				gl_FragColor = vec4(cloud.rgb/cloud.a,cloud.a);
				#include <colorspace_fragment>
			}`,
	});
	const clouds = new Mesh(new BoxGeometry(36,10,36),material);
	clouds.position.y = -2;
	clouds.renderOrder = 100;
	return clouds;
}

export function attachClouds(view,clouds) {
	const target = new WebGLRenderTarget(1,1,{depthTexture:new DepthTexture(1,1)});
	const {resolution,surface} = clouds.material.uniforms;
	surface.value = target.depthTexture;
	view.scene.add(clouds);
	let previous = '';
	view.beforeDraw = () => {
		if(!clouds.visible) return;
		const {camera,renderer,scene,canvas} = view;
		camera.updateMatrixWorld();
		const key = [canvas.width,canvas.height,view.styleId,...camera.matrixWorld.elements,...camera.projectionMatrix.elements].join(',');
		if(key===previous) return;
		target.setSize(canvas.width,canvas.height);
		resolution.value.set(canvas.width,canvas.height);
		clouds.visible = false;
		try {
			renderer.setRenderTarget(target);
			renderer.render(scene,camera);
			previous = key;
		} finally {
			renderer.setRenderTarget(null);
			clouds.visible = true;
		}
	};
}
