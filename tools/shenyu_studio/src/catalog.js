import {
	createTemple, haloRotation, templeDefaults, templeDimensions,
	templeFrame, templeLights, templeRanges,
} from './temple.js';
import {
	createFurnace, flameRotation, furnaceDefaults, furnaceDimensions,
	furnaceFrame, furnaceLights, furnaceRanges,
} from './furnace.js';

import { observatory, gate, barrier } from './arcane.js';
import { laboratory, treasury } from './pavilions.js';
import { ascension, arena } from './courts.js';
import { island } from './island.js';
import { withStudies } from './studies.js';

export const DEFAULT_BUILDING = 'main_temple';

export const BUILDINGS = {
	main_temple: {
		id: 'main_temple',
		name: '主神殿',
		footprint: [3, 3],
		shapeLabel: '殿宇形制',
		defaults: templeDefaults,
		ranges: templeRanges,
		controls: [
			{ key: 'curl', label: '飞檐起翘' },
			{ key: 'span', label: '屋檐宽度' },
			{ key: 'height', label: '殿身高度' },
		],
		create: createTemple,
		dimensions: templeDimensions,
		frame: templeFrame,
		lights: templeLights,
		animation: {
			object: 'Halo', clip: 'HaloTurn', times: [0, 6, 12, 18, 24], rotation: haloRotation,
		},
		view: {
			camera: [5, 5.35, 9], target: [0, 1.24, 0], radius: 2.52, portraitRadius: 2.65,
		},
	},
	faith_furnace: {
		id: 'faith_furnace',
		name: '信仰熔炉',
		footprint: [2, 2],
		shapeLabel: '炉体形制',
		defaults: furnaceDefaults,
		ranges: furnaceRanges,
		controls: [
			{ key: 'girth', label: '炉腹围度' },
			{ key: 'height', label: '炉身高度' },
		],
		create: createFurnace,
		dimensions: furnaceDimensions,
		frame: furnaceFrame,
		lights: furnaceLights,
		animation: {
			object: 'Embers', clip: 'FlameTurn', times: [0, 4, 8, 12, 16, 20, 24], rotation: flameRotation,
		},
		view: {
			camera: [6, 5.35, 6], target: [0, 0.49, 0], radius: 1.65, portraitRadius: 1.76,
		},
	},
	observatory,
	projection_gate: gate,
	system_lab: laboratory,
	ascension_platform: ascension,
	celestial_treasury: treasury,
	training_arena: arena,
	divine_barrier: barrier,
	island,
};

for (const [id, entry] of Object.entries(BUILDINGS)) {
	if (id !== 'island') BUILDINGS[id] = { ...entry, create: withStudies(id, entry.create) };
}
export const buildingList = Object.values(BUILDINGS);

export function getBuilding(buildingId = DEFAULT_BUILDING) {
	const building = BUILDINGS[buildingId];
	if (!building) throw new Error('未知建筑：' + buildingId);
	return building;
}
