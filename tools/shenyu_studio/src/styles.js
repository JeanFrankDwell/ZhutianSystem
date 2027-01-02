import {
	Color, DataTexture, MeshStandardMaterial, MeshToonMaterial,
	NearestFilter, NoColorSpace, RedFormat, SRGBColorSpace, UnsignedByteType,
} from 'three';

export const STYLES = {
	animation: {
		label: '3D 动画', fullName: '东方 3D 动画', tag: 'VOLUMETRIC',
		blurb: '体积光影', detail: 'full', post: 'direct',
	},
	cel: {
		label: '赛璐璐', fullName: '国风赛璐璐', tag: 'TOON',
		blurb: '国风动画', detail: 'simple', post: 'direct', lineScale: 1.15, clearEntry: true,
		ramp: [24, 88, 171, 255],
	},
};

export const styleIds = Object.keys(STYLES);

export function styleOf(style) {
	return STYLES[style] ?? STYLES.animation;
}

const ramps = new Map();
function gradientMap(style) {
	if (ramps.has(style)) return ramps.get(style);
	const look = styleOf(style);
	const values = look.ramp;
	const texture = new DataTexture(new Uint8Array(values), values.length, 1, RedFormat, UnsignedByteType);
	texture.name = style + '-toon-ramp';
	texture.colorSpace = NoColorSpace;
	texture.minFilter = texture.magFilter = NearestFilter;
	texture.generateMipmaps = false;
	texture.needsUpdate = true;
	ramps.set(style, texture);
	return texture;
}

function clamp01(value) {
	return Math.max(0, Math.min(1, value));
}

function grade(style, key, hex) {
	const color = new Color(hex);
	const dark = ['rim', 'wood', 'slate'].includes(key);
	const roof = ['roof', 'tile', 'teal'].includes(key);
	const hsl = {};
	color.getHSL(hsl, SRGBColorSpace);
	if (style === 'cel') {
		if (!dark) {
			hsl.s = clamp01(hsl.s + (roof ? 0.04 : 0.02));
			hsl.l = clamp01(hsl.l + 0.025);
		} else {
			hsl.l *= 0.98;
		}
	}
	color.setHSL(hsl.h, hsl.s, hsl.l, SRGBColorSpace);
	return color;
}

const glowIntensity = {
	cel: { window: 0.5, silk: 0.34, light: 0.95 },
};

export function styledMaterial(style, key, color, options = {}) {
	const look = styleOf(style);
	if (!look.ramp) {
		return new MeshStandardMaterial({ name: key, color, roughness: 0.64, ...options });
	}
	const { metalness, roughness, emissive, emissiveIntensity, ...rest } = options;
	const material = new MeshToonMaterial({
		name: key,
		color: grade(style, key, color),
		gradientMap: gradientMap(style),
		...rest,
	});
	if (!rest.transparent && emissive === undefined) {
		material.onBeforeCompile = shader => {
			shader.fragmentShader = shader.fragmentShader.replace('#include <opaque_fragment>', `
				float facing = clamp(dot(normal, geometryViewDir), 0.0, 1.0);
				float edgeLight = smoothstep(0.64, 0.94, 1.0 - facing);
				float sunlit = smoothstep(0.08, 0.28, dot(reflectedLight.directDiffuse, vec3(0.3333)));
				outgoingLight *= mix(vec3(0.84, 0.96, 1.12), vec3(1.06, 1.01, 0.94), sunlit);
				outgoingLight += edgeLight * (0.16 * diffuseColor.rgb + vec3(0.027, 0.045, 0.051));
				#include <opaque_fragment>
			`);
		};
	}
	if (emissive !== undefined) {
		material.emissive.set(emissive);
		material.emissiveIntensity = Math.max(emissiveIntensity ?? 0, glowIntensity[style]?.[key] ?? 0.4);
	}
	return material;
}
