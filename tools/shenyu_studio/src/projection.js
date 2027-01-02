import { OrthographicCamera } from 'three';
import { DEFAULT_BUILDING, getBuilding } from './catalog.js';

// 模型中一单位是一格，Godot 中沿 X、Z 每走一格分别向右、左移动 32 像素。
export const pixelsPerUnit = 32 * Math.SQRT2;

export function gameCamera(width, height, below) {
	const half = width / (2 * pixelsPerUnit);
	const camera = new OrthographicCamera(-half, half,
		(height - below) / pixelsPerUnit, -below / pixelsPerUnit, 0.1, 100);
	camera.position.set(20, 20 * Math.sqrt(2 / 3), 20);
	camera.lookAt(0, 0, 0);
	camera.updateMatrixWorld();
	return camera;
}

// 匹配 BuildingView 主神殿的 1.05 倍宽度和底部 12 像素留白。
// 为宝珠保留接近图片高度 10% 的位置，兼容现有特效。
export function spriteFrame(settings, buildingId = DEFAULT_BUILDING) {
	return getBuilding(buildingId).frame(settings);
}
