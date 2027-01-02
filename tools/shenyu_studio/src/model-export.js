import { AnimationClip, QuaternionKeyframeTrack } from 'three';
import { GLTFExporter } from 'three/addons/exporters/GLTFExporter.js';
import { DEFAULT_BUILDING, getBuilding } from './catalog.js';

export { haloRotation } from './temple.js';

export async function modelBlob(model, buildingId = DEFAULT_BUILDING) {
	const root = model.clone();
	const building = getBuilding(buildingId);
	const pivot = root.getObjectByName(building.animation.object);
	const animations = [];
	if (pivot) {
		const { object, clip, times, rotation } = building.animation;
		pivot.quaternion.copy(rotation(0));
		const rotations = times.flatMap(time => rotation(time).toArray());
		const track = new QuaternionKeyframeTrack(object + '.quaternion', times, rotations);
		animations.push(new AnimationClip(clip, times.at(-1), [track]));
	}
	// 仅导出建筑树，灯光、地面星盘、网格和预览相机都属于工作室。
	const glb = await new GLTFExporter().parseAsync(root, { binary: true, animations });
	return new Blob([glb], { type: 'model/gltf-binary' });
}
