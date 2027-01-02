import { DEFAULT_BUILDING, getBuilding } from './catalog.js';
import { hasStudy, studies } from './studies.js';

const mainTemple = getBuilding(DEFAULT_BUILDING);

export const defaults = mainTemple.defaults;
export const ranges = mainTemple.ranges;

// 兼容主神殿早期导出和调用方；新代码按建筑 ID 读取 catalog。
export function dimensions(settings) {
	return mainTemple.dimensions(settings);
}

export function defaultsFor(buildingId = DEFAULT_BUILDING) {
	return { ...getBuilding(buildingId).defaults, style: 'cel' };
}

export function rangesFor(buildingId = DEFAULT_BUILDING) {
	return getBuilding(buildingId).ranges;
}

export function readScheme(text) {
	const { version, building: buildingId, parameters: p } = JSON.parse(text);
	const building = getBuilding(buildingId);
	if (version !== 1 || !p || typeof p.glow !== 'boolean'
			|| !['jade', 'sun', 'dusk'].includes(p.palette)) throw new Error('方案格式不匹配');
	// 旧版简化画风沿用赛璐璐。
	const requested = p.style ?? building.defaults.style;
	const style = ['pixel', 'hd2d'].includes(requested) ? 'cel' : requested;
	if (!['animation', 'cel'].includes(style)) throw new Error('未知画风');
	for (const [key, [min, max]] of Object.entries(building.ranges)) {
		if (!Number.isInteger(p[key]) || p[key] < min || p[key] > max) throw new Error('参数超出范围');
	}
	// 0.1 版主神殿方案没有 style，按最初建模的 3D 动画画风读取。
	const settings = Object.fromEntries(
		Object.keys(building.defaults).map(key => [key, p[key] ?? building.defaults[key]]),
	);
	settings.style = style;
	if (p.study !== undefined) {
		if (!hasStudy(building.id, p.study) || style !== 'cel' || typeof p.study !== 'string'
				|| !Object.hasOwn(studies, p.study)) throw new Error('未知美术样板');
		settings.study = p.study;
	}
	return { building: building.id, settings };
}

export function readSettings(text) {
	return readScheme(text).settings;
}

export function lobbySettings(id) {
	return { ...defaultsFor(id), ...(hasStudy(id) ? { study: 'garden' } : {}) };
}
