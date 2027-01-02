import { installIcons } from './icons.js';
import { studies, hasStudy } from './studies.js';
import { TempleView, release } from './view.js';
import { defaultsFor, rangesFor, readScheme } from './settings.js';
import { spriteFrame } from './projection.js';
import { modelBlob } from './model-export.js';
import { BUILDINGS, buildingList, DEFAULT_BUILDING, getBuilding } from './catalog.js';

const $ = selector => document.querySelector(selector);
const all = selector => [...document.querySelectorAll(selector)];
const ROMAN = ['Ⅰ', 'Ⅱ', 'Ⅲ', 'Ⅳ', 'Ⅴ', 'Ⅵ', 'Ⅶ', 'Ⅷ', 'Ⅸ', 'Ⅹ'];
const CHINESE = ['一', '二', '三', '四', '五', '六', '七', '八', '九', '十'];
const requestedBuilding = new URLSearchParams(location.search).get('building');
let buildingId = BUILDINGS[requestedBuilding] ? requestedBuilding : DEFAULT_BUILDING;
let settings = defaultsFor(buildingId);
let sprite;
let scheduled;
let pendingRebuild = false;

installIcons();
let view;
try {
	view = new TempleView($('#view'), settings, buildingId);
} catch (error) {
	const box = $('#fatal');
	box.textContent = '当前浏览器无法启动 WebGL2 渲染。\n请使用最新版 Chrome 或 Edge 打开本页面，并确认浏览器已开启硬件加速。\n\n' + error.message;
	box.hidden = false;
	throw error;
}
view.onDraw = () => {
	$('#zoom').textContent = Math.round(view.camera.zoom * 100) + '%';
};

function bindChoiceButtons(selector, key) {
	for (const button of all(selector)) {
		button.onclick = () => change(key, key === 'level' ? +button.dataset.value : button.dataset.value);
	}
}

function renderLevels() {
	const max = getBuilding(buildingId).ranges.level[1];
	const container = $('#level');
	container.classList.toggle('many', max > 6);
	container.hidden = max === 1;
	$('#tierTitle').hidden = max === 1;
	container.innerHTML = Array.from({ length: max }, (_, index) =>
		'<button aria-label="' + CHINESE[index] + '级" data-value="' + (index + 1) + '">' + ROMAN[index] + '</button>',
	).join('');
	bindChoiceButtons('#level button', 'level');
}

function renderSliders() {
	const building = getBuilding(buildingId);
	const ranges = rangesFor(buildingId);
	$('#shapeSliders').innerHTML = building.controls.map(control =>
		'<div data-slider="' + control.key + '">' + control.label + '</div>',
	).join('');
	for (const row of all('#shapeSliders [data-slider]')) {
		const name = row.dataset.slider;
		const [min, max] = ranges[name];
		row.innerHTML = '<label for="' + name + '">' + row.textContent +
			'<output></output></label><input type="range" id="' + name + '" min="' + min + '" max="' + max + '">';
		row.querySelector('input').oninput = event => change(name, +event.target.value);
	}
}

function renderBuildingPicker() {
	const select = $('#building');
	select.innerHTML = buildingList.map(building =>
		'<option value="' + building.id + '">' + building.name + '</option>',
	).join('');
	select.value = buildingId;
	select.onchange = () => switchBuilding(select.value);
}

function prepareBuildingUI() {
	const building = getBuilding(buildingId);
	document.title = building.name + ' · 神域造物台';
	$('#buildingName').textContent = building.name;
	$('#stage').setAttribute('aria-label', building.name + '预览');
	$('#view').setAttribute('aria-label', building.name + '三维模型，可用鼠标旋转和缩放');
	$('#footprint').textContent = building.footprint[0] + ' × ' + building.footprint[1] + ' 格';
	$('#shapeTitle').textContent = building.shapeLabel;
	const island = buildingId === 'island';
	$('#stage').classList.toggle('ink-landscape', island);
	$('#tierTitle').textContent = island ? '岛屿等级' : '建筑等级';
	$('#companions').hidden = !island;
	const furnace = buildingId === 'faith_furnace';
	$('#palette').previousElementSibling.textContent = furnace ? '炉身配色' : '琉璃配色';
	$('#palette [data-value="jade"]').lastChild.textContent = furnace ? '古铜' : '青碧';
	$('#palette').classList.toggle('bronze', furnace);
	renderBuildingPicker();
	renderLevels();
	renderSliders();
}

function sync() {
	$('#studyRow').hidden = !hasStudy(buildingId) || settings.style !== 'cel';
	for (const option of $('#study').options) option.hidden = !!option.value && !hasStudy(buildingId, option.value);
	$('#study').value = settings.study ?? '';
	$('#badge').textContent = 'Lv.' + settings.level;
	for (const button of all('#level button')) {
		button.setAttribute('aria-pressed', button.dataset.value === String(settings.level));
	}
	for (const button of all('#palette button')) {
		button.setAttribute('aria-pressed', button.dataset.value === settings.palette);
	}
	$('#building').value = buildingId;
	for (const row of all('#shapeSliders [data-slider]')) {
		const name = row.dataset.slider;
		const input = row.querySelector('input');
		const value = settings[name];
		input.value = value;
		input.style.setProperty('--value', (value - input.min) / (input.max - input.min) * 100 + '%');
		row.querySelector('output').textContent = value + (name === 'azimuth' ? '°' : '%');
	}
	$('#glow').checked = settings.glow;
	$('#stage').dataset.style = settings.style;
	for (const button of all('#styles [data-style]')) {
		button.setAttribute('aria-checked', button.dataset.style === settings.style);
	}
}

function countFaces() {
	let n = 0;
	view.model.traverse(part => {
		if (part.isMesh) n += part.geometry.index.count / 3;
	});
	$('#triangles').textContent = n.toLocaleString('zh-CN');
}

function flush() {
	if (!scheduled) return;
	cancelAnimationFrame(scheduled);
	scheduled = null;
	if (pendingRebuild) {
		view.update(settings, buildingId);
		countFaces();
	} else view.lighting(settings);
	pendingRebuild = false;
	sprite = null;
}

function update(rebuild) {
	sync();
	pendingRebuild ||= rebuild;
	scheduled ??= requestAnimationFrame(flush);
}

function change(key, value) {
	settings[key] = value;
	update(!['azimuth', 'strength', 'glow'].includes(key));
}

function switchBuilding(nextBuilding) {
	if (nextBuilding === buildingId) return;
	buildingId = nextBuilding;
	const study = settings.study;
	settings = defaultsFor(buildingId);
	if (study && hasStudy(buildingId, study)) settings.study = study;
	prepareBuildingUI();
	view.update(settings, buildingId);
	view.reset();
	countFaces();
	sprite = null;
	sync();
}

function rotate(on) {
	view.controls.autoRotate = on;
	$('#spin').setAttribute('aria-pressed', on);
	view.request();
}

for (const button of all('#palette button')) {
	button.onclick = () => change('palette', button.dataset.value);
}
for (const [value, label] of Object.entries(studies)) $('#study').add(new Option(label, value));
$('#study').onchange = event => {
	if (event.target.value) settings.study = event.target.value;
	else delete settings.study;
	update(true);
};
const styleButtons = all('#styles [data-style]');
for (const button of styleButtons) button.onclick = () => {
	if (settings.style === button.dataset.style) return;
	settings.style = button.dataset.style;
	delete settings.study;
	update(true);
};
$('#styles').addEventListener('keydown', event => {
	const forward = event.key === 'ArrowRight' || event.key === 'ArrowDown';
	const back = event.key === 'ArrowLeft' || event.key === 'ArrowUp';
	if (!forward && !back) return;
	event.preventDefault();
	const now = styleButtons.indexOf(document.activeElement);
	const next = (Math.max(0, now) + (forward ? 1 : -1) + styleButtons.length) % styleButtons.length;
	styleButtons[next].focus();
	styleButtons[next].click();
});
$('#companions input').onchange = event => {
	view.showCompanions = event.target.checked;
	view.companions.visible = event.target.checked;
	view.renderer.shadowMap.needsUpdate = true;
	view.request();
};
$('#glow').onchange = event => change('glow', event.target.checked);
$('#reset').onclick = () => {
	settings = defaultsFor(buildingId);
	update(true);
};
$('#spin').onclick = () => rotate(!view.controls.autoRotate);
$('#fit').onclick = () => {
	rotate(false);
	view.reset();
	view.request();
};
for (const [id, delta] of [['#less', -0.1], ['#more', 0.1]]) {
	$(id).onclick = () => {
		view.camera.zoom = Math.max(view.controls.minZoom, Math.min(view.controls.maxZoom, view.camera.zoom + delta));
		view.camera.updateProjectionMatrix();
		view.request();
	};
}
$('#grid').onclick = () => {
	const grid = view.decor.grid;
	grid.visible = !grid.visible;
	$('#grid').setAttribute('aria-pressed', grid.visible);
	view.request();
};
$('#full').onclick = async () => {
	if (document.fullscreenElement) await document.exitFullscreen();
	else await $('#stage').requestFullscreen();
};

prepareBuildingUI();
sync();
countFaces();

let messageTimeout;
function notify(text) {
	clearTimeout(messageTimeout);
	$('#toast').textContent = text;
	$('#toast').hidden = false;
	messageTimeout = setTimeout(() => $('#toast').hidden = true, 2600);
}

function toggleMenu(open) {
	$('#menu').hidden = !open;
	$('#export').setAttribute('aria-expanded', open);
}

function saveFile(blob, format) {
	const anchor = document.createElement('a');
	anchor.href = URL.createObjectURL(blob);
	anchor.download = buildingId + '.' + format;
	anchor.click();
	setTimeout(() => URL.revokeObjectURL(anchor.href), 30000);
}

$('#export').onclick = () => toggleMenu($('#menu').hidden);
$('#load').onclick = () => $('#file').click();
$('#file').onchange = async event => {
	const file = event.target.files[0];
	if (!file) return;
	try {
		if (file.size > 65536) throw new Error('文件过大');
		const scheme = readScheme(await file.text());
		buildingId = scheme.building;
		settings = scheme.settings;
		prepareBuildingUI();
		view.update(settings, buildingId);
		view.reset();
		countFaces();
		sprite = null;
		sync();
		notify('已载入' + getBuilding(buildingId).name + '方案');
	} catch {
		notify('无法载入，请选择本工具导出的建筑 JSON 文件');
	} finally {
		event.target.value = '';
	}
};
document.addEventListener('click', event => {
	if (!event.target.closest('#export, #menu')) toggleMenu(false);
});
document.addEventListener('keydown', event => {
	if (event.key === 'Escape') toggleMenu(false);
});

for (const button of all('[data-format]')) {
	button.onclick = async () => {
		const { format } = button.dataset;
		const building = getBuilding(buildingId);
		toggleMenu(false);
		flush();
		try {
			let blob;
			if (format === 'png') {
				sprite ??= view.sprite(settings);
				blob = await new Promise(resolve => sprite.toBlob(resolve));
			} else if (format === 'glb') {
				// GLB 始终导出完整的三维动画母版；赛璐璐色阶由实时管线呈现。
				const master = settings.style === 'animation' ? view.model
					: building.create({ ...settings, style: 'animation' });
				try {
					blob = await modelBlob(master, buildingId);
				} finally {
					if (master !== view.model) release(master);
				}
			} else if (format === 'json') {
				const frame = spriteFrame(settings, buildingId);
				const document = {
					version: 1, building: buildingId, parameters: settings,
					footprint: building.footprint, frame,
					anchor: [frame.width / 2, frame.height - frame.below],
				};
				blob = new Blob([JSON.stringify(document, null, 2)], { type: 'application/json' });
			}
			if (!blob) throw new Error('未生成文件');
			saveFile(blob, format);
			notify('已生成' + building.name + ' ' + format.toUpperCase());
		} catch (error) {
			console.error(error);
			notify('导出失败，请检查浏览器下载设置');
		}
	};
}
