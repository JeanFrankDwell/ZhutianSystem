import { chromium } from 'playwright-core';
import { createHash } from 'node:crypto';
import { mkdir, readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
import { pathToFileURL } from 'node:url';
import { resolve } from 'node:path';

const output = resolve('../../artifacts/screenshots/0.9/shenyu-studio');
const files = resolve('dist/check/styles');
await mkdir(output, { recursive: true });
await mkdir(files, { recursive: true });
const looks = {
	animation: { label: '3D 动画', triangles: 148740 },
	cel: { label: '赛璐璐', triangles: 30432 },
};
const browser = await chromium.launch({
	channel: process.env.STUDIO_BROWSER || 'chrome', headless: true,
	args: ['--use-angle=swiftshader'],
});

try {
	const errors = [];
	const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
	page.on('pageerror', error => errors.push(error.message));
	page.on('console', message => { if (message.type() === 'error') errors.push(message.text()); });
	page.setDefaultTimeout(15000);
	await page.goto(pathToFileURL(resolve('dist/index.html')).href);
	await page.waitForFunction(() => document.querySelector('#view').dataset.triangles === '30432');
	assert.equal(await page.getByRole('radio').count(), 2, '应提供两种画风管线');
	assert.equal(await page.locator('#stage').getAttribute('data-style'), 'cel');
	assert.equal(await page.getByRole('radio', { name: '赛璐璐', exact: true }).getAttribute('aria-checked'), 'true');

	async function download(format) {
		await page.click('#export');
		assert.ok(await page.isVisible('[data-format=' + format + ']'), '没有导出选项 ' + format);
		const waiting = page.waitForEvent('download');
		await page.click('[data-format=' + format + ']');
		const download = await waiting;
		assert.equal(download.suggestedFilename(), 'main_temple.' + format);
		return download;
	}

	async function analyzePng(png) {
		return page.evaluate(async data => {
			const photo = await createImageBitmap(await (await fetch(data)).blob());
			const canvas = new OffscreenCanvas(photo.width, photo.height).getContext('2d');
			canvas.drawImage(photo, 0, 0);
			const pixels = canvas.getImageData(0, 0, photo.width, photo.height).data;
			let edge = 0, count = 0, bottom = 0;
			const sampled = new Set();
			for (let y = 0; y < photo.height; y++) {
				for (let x = 0; x < photo.width; x++) {
					const i = (y * photo.width + x) * 4;
					const a = pixels[i + 3];
					if (a >= 128) { count++; bottom = y; }
					if (!x || !y || x === photo.width - 1 || y === photo.height - 1) edge = Math.max(edge, a);
					if (x % 4 === 0 && y % 4 === 0 && a > 250) {
						sampled.add((pixels[i] << 16) | (pixels[i + 1] << 8) | pixels[i + 2]);
					}
				}
			}
			return {
				width: photo.width, height: photo.height, count, edge, pad: photo.height - 1 - bottom,
				sampledColors: sampled.size,
			};
		}, 'data:image/png;base64,' + png.toString('base64'));
	}

	const report = {};
	const hashes = new Set();
	for (const [style, look] of Object.entries(looks)) {
		await page.getByRole('radio', { name: look.label, exact: true }).click();
		await page.waitForFunction(expected => document.querySelector('#view').dataset.style === expected, style);
		await page.waitForTimeout(100);
		const state = await page.evaluate(() => ({
			stage: document.querySelector('#stage').dataset.style,
			canvas: document.querySelector('#view').dataset.style,
			triangles: +document.querySelector('#view').dataset.triangles,
			checked: [...document.querySelectorAll('#styles [aria-checked=true]')].map(button => button.dataset.style),
		}));
		assert.equal(state.stage, style);
		assert.equal(state.canvas, style);
		assert.deepEqual(state.checked, [style]);
		assert.equal(state.triangles, look.triangles, style + ' 三角面应随材质/密度管线变化');
		await page.screenshot({ path: output + '/style-' + style + '-free.png' });

		const pngDownload = await download('png');
		const pngPath = resolve(files, 'main_temple-' + style + '.png');
		await pngDownload.saveAs(pngPath);
		const png = await readFile(pngPath);
		hashes.add(createHash('sha256').update(png).digest('hex'));
		const info = await analyzePng(png);
		assert.equal(info.width, 1008);
		assert.equal(info.height, 980);
		assert.equal(info.edge, 0, style + ' 透明贴图边缘被裁切');
		assert.ok(info.count > 200000, style + ' 贴图内容过少');
		assert.ok(info.pad >= 48 && info.pad <= 62, style + ' 地基锚点偏移 ' + info.pad);
		if (style === 'cel') assert.ok(info.sampledColors > 2500, '赛璐璐应有清晰的分阶色块');
		if (style === 'animation') assert.ok(info.sampledColors > 6000, '3D 动画应保留丰富体积色阶');
		await page.locator('#toast').waitFor({ state: 'hidden' });
		report[style] = { ...state, ...info };
		console.log(style, JSON.stringify(report[style]));
	}
	assert.equal(hashes.size, 2, '两种画风导出的透明贴图必须真实不同');

	// 方向键遵循单选组语义，可循环切换并立即重建管线。
	await page.getByRole('radio', { name: '赛璐璐', exact: true }).focus();
	await page.keyboard.press('ArrowRight');
	await page.waitForFunction(() => document.querySelector('#view').dataset.style === 'animation');
	assert.equal(await page.getByRole('radio', { name: '3D 动画', exact: true }).getAttribute('aria-checked'), 'true');
	await page.keyboard.press('ArrowLeft');
	await page.waitForFunction(() => document.querySelector('#view').dataset.style === 'cel');
	assert.equal(await page.getByRole('radio', { name: '赛璐璐', exact: true }).getAttribute('aria-checked'), 'true');

	// 画风存在于方案的读写里，调参重建后仍保持。
	await page.getByRole('radio', { name: '赛璐璐', exact: true }).click();
	await page.waitForFunction(() => document.querySelector('#view').dataset.style === 'cel');
	const celTriangles = looks.cel.triangles;
	await page.getByRole('button', { name: '一级', exact: true }).click();
	await page.waitForFunction(count => +document.querySelector('#view').dataset.triangles < count, celTriangles);
	assert.equal(await page.locator('#view').getAttribute('data-style'), 'cel');
	await page.getByRole('button', { name: '五级', exact: true }).click();
	await page.waitForFunction(count => +document.querySelector('#view').dataset.triangles === count, celTriangles);
	await page.getByRole('button', { name: '鎏金', exact: true }).click();
	await page.fill('#height', '116');
	const jsonDownload = await download('json');
	const jsonPath = resolve(files, 'main_temple-cel.json');
	await jsonDownload.saveAs(jsonPath);
	const json = JSON.parse((await readFile(jsonPath)).toString('utf8'));
	assert.equal(json.parameters.style, 'cel');
	assert.equal(json.parameters.palette, 'sun');
	assert.equal(json.parameters.height, 116);
	await page.getByRole('button', { name: '恢复默认参数', exact: true }).click();
	await page.waitForFunction(() => document.querySelector('#view').dataset.style === 'cel');
	await page.click('[data-style=animation][role=radio]');
	await page.waitForFunction(() => document.querySelector('#view').dataset.style === 'animation');
	await page.setInputFiles('#file', jsonPath);
	await page.waitForFunction(() => document.querySelector('#view').dataset.style === 'cel'
		&& document.querySelector('#height').value === '116');
	assert.equal(await page.getByRole('radio', { name: '赛璐璐', exact: true }).getAttribute('aria-checked'), 'true');
	assert.equal(await page.locator('#palette [data-value=sun]').getAttribute('aria-pressed'), 'true');
	console.log('画风 JSON 方案往返通过');

	// 非动画画风下导出 GLB，仍应得到完整的三维动画母版，而非降密度的简化预览网格。
	await page.getByRole('radio', { name: '赛璐璐', exact: true }).click();
	await page.waitForFunction(() => document.querySelector('#view').dataset.style === 'cel');
	const glbDownload = await download('glb');
	const glbPath = resolve(files, 'main_temple-cel-master.glb');
	await glbDownload.saveAs(glbPath);
	const glb = await readFile(glbPath);
	assert.equal(glb.toString('utf8', 0, 4), 'glTF');
	assert.equal(glb.readUInt32LE(4), 2);
	assert.equal(glb.readUInt32LE(8), glb.length);
	const model = JSON.parse(glb.toString('utf8', 20, 20 + glb.readUInt32LE(12)));
	const names = model.nodes.map(node => node.name);
	for (const name of ['MainTemple', 'Terrace', 'UpperRoof', 'LowerRoof', 'Crown', 'Halo']) {
		assert.ok(names.includes(name), name);
	}
	const glbTriangles = model.meshes.reduce((total, mesh) => total + mesh.primitives.reduce(
		(sum, primitive) => sum + model.accessors[primitive.indices].count / 3, 0), 0);
	assert.equal(glbTriangles, 148740, 'GLB 应始终导出完整的 3D 动画母版');
	assert.equal(model.cameras, undefined);
	assert.equal(model.images, undefined);
	assert.equal(model.animations[0].name, 'HaloTurn');
	console.log('非动画模式导出完整 GLB 母版通过，三角面', glbTriangles);

	// 浮层不得挡住标题、视角工具、底部工具栏，且页面不能横向溢出。
	for (const [width, height] of [[1440, 900], [1280, 720], [1024, 768], [900, 720], [768, 1024], [390, 844]]) {
		await page.setViewportSize({ width, height });
		await page.waitForTimeout(160);
		const layout = await page.evaluate(() => {
			const box = selector => {
				const element = document.querySelector(selector);
				if (!element || element.hidden || getComputedStyle(element).display === 'none') return null;
				const rect = element.getBoundingClientRect();
				return { left: rect.left, top: rect.top, right: rect.right, bottom: rect.bottom };
			};
			const overlap = (a, b) => !!a && !!b && !(a.right <= b.left || b.right <= a.left || a.bottom <= b.top || b.bottom <= a.top);
			const styles = box('#styles');
			const stage = box('#stage');
			return {
				styles, stage, overlapIdentity: overlap(styles, box('.identity')),
				overlapTools: overlap(styles, box('.view-tools')), overlapControls: overlap(styles, box('#controls')),
				overflow: document.body.scrollWidth > innerWidth + 1,
			};
		});
		assert.equal(layout.overlapIdentity, false, width + '×' + height + ' 画风栏遮挡标题');
		assert.equal(layout.overlapTools, false, width + '×' + height + ' 画风栏遮挡视角工具');
		assert.equal(layout.overlapControls, false, width + '×' + height + ' 画风栏遮挡底部工具栏');
		assert.equal(layout.overflow, false, width + '×' + height + ' 横向溢出');
		assert.ok(layout.styles.left >= layout.stage.left - 1 && layout.styles.right <= layout.stage.right + 1);
	}
	await page.setViewportSize({ width: 1440, height: 900 });
	await page.waitForTimeout(120);
	await page.screenshot({ path: output + '/styles-responsive-final.png' });

	assert.deepEqual(errors, []);
} finally {
	await browser.close();
}
