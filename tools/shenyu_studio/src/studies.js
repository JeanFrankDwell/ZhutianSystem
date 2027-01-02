import { Color } from 'three';
import { Part, paint } from './parts.js';

export const studies = { painted: '手绘赛璐璐', ink: '水墨淡彩', garden: '微缩庭院', relic: '神话遗迹' };
const samples = ['main_temple', 'faith_furnace', 'observatory'];
export const hasStudy = (id, study = 'garden') => samples.includes(id) || (study === 'garden' && [
	'projection_gate', 'system_lab', 'ascension_platform', 'celestial_treasury', 'training_arena', 'divine_barrier',
].includes(id));

// 屋面、瓦垄、朱漆、木构、铜、边光、石板、阴面、星球、灵光。
const tones = {
	painted: [0x285659, 0x528886, 0x934a39, 0x523537, 0xb38348, 0xefca84, 0xc3bca9, 0x525568, 0x384268, 0x86decd],
	ink: [0x34454b, 0x536462, 0xa85842, 0x46464a, 0x958367, 0xd6b886, 0xdedac9, 0x747d7c, 0x344b55, 0xb7d7cb],
	garden: [0x386652, 0x609277, 0xa04c30, 0x593821, 0xc18b4c, 0xffd98b, 0xc5ae8d, 0x726d60, 0x255564, 0x8be5c6],
	relic: [0x25474a, 0x53736a, 0x63483b, 0x39373a, 0x507f70, 0xbc9b5a, 0x93968b, 0x434e54, 0x122e38, 0x61ffdf],
};
const groups = [
	'roof rim', 'tile teal banner', 'lacquer red', 'wood recess ink', 'gold copper brass', 'shine',
	'stone marble paving ivory edge', 'slate night blueStone', 'indigo', 'ice arc star',
];

// 在构件自身坐标中采样，镜头移动时笔触跟着模型。水墨压低对比，铜锈沿表面成片聚集。
function surface(material, study, group) {
	const ink = study === 'ink';
	const patina = study === 'relic' && group === 4;
	const grain = group === 3 ? 'vec3(13., 1.4, 13.)' : ink ? 'vec3(2., 8., 2.)' : 'vec3(4., 4., 4.)';
	const finish = patina ? 'mix(outgoingLight, vec3(.23,.126,.048), smoothstep(.48,.69, wash))'
		: ink ? 'mix(vec3(.76,.72,.61), outgoingLight, .76 + .27 * wash)'
			: 'outgoingLight * (.82 + .36 * wash)';
	material.customProgramCacheKey = () => study + grain + finish;
	material.onBeforeCompile = shader => {
		shader.vertexShader = 'varying vec3 brushPos;\n' + shader.vertexShader.replace('#include <begin_vertex>',
			'#include <begin_vertex>\n brushPos = position;');
		shader.fragmentShader = `
			varying vec3 brushPos;
			float fleck(vec2 p) {
				vec3 h = fract(vec3(p.xyx) * .1031);
				h += dot(h, h.yzx + 33.33);
				return fract((h.x + h.y)*h.z);
			}
			float pigment(vec2 p) {
				vec2 a = floor(p), b = smoothstep(vec2(0.), vec2(1.), fract(p));
				return mix(mix(fleck(a), fleck(a+vec2(1,0)), b.x),
					mix(fleck(a+vec2(0,1)), fleck(a+vec2(1)), b.x), b.y);
			}
		` + shader.fragmentShader.replace('#include <opaque_fragment>', `
			vec3 v = brushPos * ${grain};
			vec2 uvBrush = v.xy + v.z * vec2(.61,.82);
			float wash = .68 * pigment(uvBrush) + .32 * pigment(uvBrush * 4.);
			outgoingLight = ${finish};
			#include <opaque_fragment>
		`);
	};
}

function pine(p, x, y, z, s) {
	const knot = [x - .2*s, y + .95*s, z];
	p.rod('bark', [x, y, z], knot, .18*s, .12*s);
	for (const [dx, dy, dz, width] of [[-.67,1.27,.05,.78],[.42,1.54,-.19,.72],[-.1,2.1,0,.65]]) {
		const top = [x+dx*s, y+dy*s, z+dz*s];
		p.rod('bark', knot, top, .11*s, .055*s);
		p.ball('pine', ...top, width*s, .31*s, width*s*.84);
		p.ball('moss', top[0]-.08*s, top[1]+.15*s, top[2], width*s*.79, .24*s, width*s*.64);
	}
}

function stoneLamp(p, x, z, s = 1) {
	p.post('stone', x,.5+.36*s,z,.25*s,.72*s,.16*s);
	p.post('iron', x,.5+.77*s,z,.36*s,.13*s,.31*s);
	p.post('lantern', x,.5+1.05*s,z,.22*s,.44*s);
	p.post('pine', x,.5+1.4*s,z,.49*s,.29*s,.09*s);
	p.ball('brass', x,.5+1.59*s,z,.1*s);
}

function garden(p, id) {
	if (id === 'main_temple') {
		pine(p, -4.38, .8, 3.88, 1.06);
		pine(p, 4.36, .8, 3.96, .71);
		pine(p, 4.8, .8, -3.63, .86);
	} else if (id === 'faith_furnace') {
		// 炉旁的煤筐、余炭和火钳。
		p.post('bark', -2.2, 1.22, 2.13, .43, .61, .54, 10);
		for (const h of [1.08, 1.43]) p.post('iron', -2.2, h, 2.13, h === 1.08 ? .48 : .55, .07);
		for (let i = 0; i < 12; i++) {
			const a = i * 2.4, r = Math.sqrt(i)*.115;
			p.jewel(i % 4 ? 'iron' : 'ember', -2.2+r*Math.cos(a), 1.68-r*.44, 2.13+r*Math.sin(a), .2, .17);
		}
		for (const x of [1.68, 2.02]) p.rod('iron', [x, .98, 2.55], [2.52, .98, 1.55], .058);
	} else if (id === 'observatory') {
		pine(p, -2.88, .5, 2.32, .72);
		// 石座日晷与斜晷针。
		p.post('stone', 2.43, .89, 2.35, .46, .78, .32);
		p.post('brass', 2.43, 1.32, 2.35, .68, .11);
		p.rod('iron', [2.43,1.36,2.35], [2.43,2.06,2.03], .09, .01);
		for (let i = 0; i < 12; i++) {
			const a = i*Math.PI/6;
			p.box('stone', 2.43+.48*Math.sin(a), 1.39, 2.35+.48*Math.cos(a), .05,.04,.18,[0,a,0]);
		}
	} else if (id === 'projection_gate') {
		// 门前引路灯，留出中央通道。
		for (const sign of [-1, 1]) stoneLamp(p, sign*2.25, 2.68);
		pine(p, -2.65,.5,-2.05,.84);
	} else if (id === 'system_lab') {
		pine(p, -4.45,.6,1.56,.98);
		// 案上摊开的卷宗和墨砚。
		for (const x of [3.72,5.04]) p.box('bark', x,.82,2.69,.16,.64,.62);
		p.slab('bark',4.38,1.17,2.69,1.89,.15,.89);
		p.box('paper',4.13,1.26,2.69,1.05,.04,.62);
		for (const x of [3.61,4.65]) p.rod('brass',[x,1.32,2.31],[x,1.32,3.07],.08);
		p.ball('iron',4.99,1.3,2.64,.19,.08,.14);
	} else if (id === 'ascension_platform') {
		for (const side of [-1,1]) {
			stoneLamp(p,side*2.82,2.87,.81);
			pine(p,side*2.8,.5,-2.68,.73);
		}
	} else if (id === 'celestial_treasury') {
		// 角落的铜包边木箱。
		for (const [x,z] of [[2.89,2.44],[-2.89,-2.44]]) {
			p.slab('bark',x,.91,z,1.04,.8,.65);
			for (const dx of [-.36,.36]) p.box('brass',x+dx,.91,z,.09,.84,.69);
			p.box('iron',x,.99,z+.34,.24,.29,.05);
			p.ball('brass',x,1,z+.39,.07);
		}
	} else if (id === 'training_arena') {
		// 两侧战鼓放在围栏外。
		for (const sign of [-1,1]) {
			const x = sign*3.52, z = 5.29*sign;
			for (const dx of [-.35,.35]) p.box('bark',x+dx,.93,z,.13,.86,.53);
			p.rod('drum',[x,1.65,z-.34],[x,1.65,z+.34],.63);
			for (const dz of [-.35,.35]) p.ball('paper',x,1.65,z+dz,.57,.57,.042);
		}
	} else if (id === 'divine_barrier') {
		for (const sign of [-1,1]) {
			pine(p,sign*2.8,.5,-2.76,.76);
			for (let i = 0; i < 3; i++) {
				p.jewel(i === 1 ? 'jade' : 'pine',sign*(2.48+.31*i),i === 1 ? .85 : .68,2.92-.12*i,.24,i === 1 ? .85 : .63);
			}
		}
	}
}

function relic(p, id) {
	const [x,y,z,h] = id === 'main_temple' ? [3.36,.8,4.91,2.64]
		: id === 'faith_furnace' ? [2.39,.92,2.24,1.18] : [2.65,.5,2.48,2.2];
	for (const [sign, height] of [[-1,h], [1,h*.39]]) {
		const a = x * sign;
		p.slab('stone', a,y+.12,z,1.08,.24,.91);
		p.slab('iron', a,y+height/2,z,.72,height,.52);
		p.box('stone', a,y+height,z,.73,.25,.53,[0,0,.22*sign]);
		p.jewel('jade', a,y+height*.68,z+.268,.115,height*.22,.048);
		for (let i = 0; i < 7; i++) {
			const u = a + Math.sin(i*2.4)*.48, v = z + Math.cos(i*2.4)*.46;
			p.ball(i%3 ? 'moss' : 'stone', u,y+.13,v,.24,.14+i*.018,.21);
		}
	}
}

export function withStudies(id, create) {
	return options => {
		const study = options?.study;
		if (options?.style !== 'cel' || !Object.hasOwn(studies, study) || !hasStudy(id, study)) return create(options);
		const model = create({ ...options, studyDetail: true });
		const seen = new Set();
		model.traverse(({ material: m }) => {
			if (!m || seen.has(m)) return;
			seen.add(m);
			const paving = id === 'faith_furnace' && m.name === 'tile';
			const group = paving ? 6 : groups.findIndex(keys => keys.split(' ').includes(m.name));
			if (group >= 0) {
				const preserve = ['roof','tile','teal','banner'].includes(m.name) && id !== 'faith_furnace';
				m.color.lerp(new Color(tones[study][group]), preserve ? .76 : .97);
				if (paving) m.color.multiplyScalar(.79);
				if (group === 9) m.emissive.copy(m.color);
			}
			if (m.name === 'bronze') m.color.lerp(new Color(tones[study][4]), .58);
			if (m.emissiveIntensity && m.emissive.getHex()) {
				const fire = { silk: 0xb34029, window: 0xe59154, light: 0xffedbd };
				if (study === 'ink' && fire[m.name]) {
					m.color.setHex(fire[m.name]);
					m.emissive.copy(m.color);
				}
				m.emissiveIntensity *= study === 'ink' ? .22 : .62;
			} else surface(m, study, group);
		});
		if (study === 'garden' || study === 'relic') {
			const palette = { stone: tones[study][6], iron: 0x374543, moss: study === 'relic' ? 0x607143 : 0x6b914b,
				pine: 0x245245, bark: 0x603e2c, brass: 0xcf9c59, jade: 0x56ffde, ember: 0xff6124,
				paper: 0xecd9ac, drum: 0xa84429, lantern: 0xffcd77 };
			const materials = Object.fromEntries(Object.entries(palette).map(([key, hex]) => [
				key, paint(key, hex, ['jade','ember','lantern'].includes(key) ? { emissive: hex } : {}, 'cel'),
			]));
			const p = new Part(materials, 'simple');
			(study === 'garden' ? garden : relic)(p, id);
			model.add(p.finish(study));
		}
		return model;
	};
}
