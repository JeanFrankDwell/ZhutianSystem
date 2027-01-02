import { chromium } from 'playwright-core';
import { createHash } from 'node:crypto';
import { mkdir, readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
import { pathToFileURL } from 'node:url';
import { resolve } from 'node:path';

const output = resolve('../../artifacts/screenshots/0.9/shenyu-studio');
const files = resolve('dist/check');
const styleFiles = resolve(files, 'styles');
await mkdir(output, { recursive: true });
await mkdir(styleFiles, { recursive: true });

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

	await page.selectOption('#building', 'faith_furnace');
	await page.waitForFunction(() => document.querySelector('#view').dataset.building === 'faith_furnace'
		&& +document.querySelector('#view').dataset.triangles > 0);
	assert.equal(await page.locator('#buildingName').textContent(), '信仰熔炉');
	assert.equal(await page.locator('#footprint').textContent(), '2 × 2 格');
	assert.equal(await page.locator('#badge').textContent(), 'Lv.10');
	assert.equal(await page.locator('#level button').count(), 10);
	assert.equal(await page.locator('#level').getAttribute('class'), 'levels choice many');
	assert.equal(await page.locator('#girth').count(), 1);
	assert.equal(await page.locator('#height').count(), 1);
	assert.equal(await page.locator('#span').count(), 0);
	assert.equal(await page.locator('#shapeTitle').textContent(), '炉体形制');
	assert.equal(await page.locator('#view').getAttribute('data-style'), 'cel');
	await page.click('[data-style=animation][role=radio]');
	await page.waitForSelector('#view[data-style=animation]');
	const triangles = +(await page.locator('#view').getAttribute('data-triangles'));
	assert.equal(triangles, 69528);
	console.log('信仰熔炉默认预览通过，三角面数', triangles);
	await page.screenshot({ path: output + '/faith-furnace-animation-free.png' });

	await page.getByRole('button', { name: '一级', exact: true }).click();
	await page.waitForFunction(count => +document.querySelector('#view').dataset.triangles < count, triangles);
	await page.getByRole('button', { name: '恢复默认参数' }).click();
	await page.waitForSelector('#view[data-style=cel]');
	await page.click('[data-style=animation][role=radio]');
	await page.waitForFunction(count => +document.querySelector('#view').dataset.triangles === count, triangles);
	console.log('1–10 级切换与复位通过');

	async function download(format) {
		await page.click('#export');
		assert.ok(await page.isVisible('[data-format=' + format + ']'), '没有导出选项 ' + format);
		const action = page.waitForEvent('download');
		await page.click('[data-format=' + format + ']');
		const file = await Promise.race([
			action, page.getByRole('status').filter({ hasText: '导出失败' }).waitFor().then(() => null),
		]);
		assert.ok(file, '没有生成文件 ' + format);
		assert.equal(file.suggestedFilename(), 'faith_furnace.' + format);
		return file;
	}

	async function analyzePng(path) {
		const png = await readFile(path);
		const result = await page.evaluate(async data => {
			const photo = await createImageBitmap(await (await fetch(data)).blob());
			const canvas = new OffscreenCanvas(photo.width, photo.height).getContext('2d');
			canvas.drawImage(photo, 0, 0);
			const pixels = canvas.getImageData(0, 0, photo.width, photo.height).data;
			let edge = 0, count = 0, bottom = 0;
			for (let y = 0; y < photo.height; y++) {
				for (let x = 0; x < photo.width; x++) {
					const alpha = pixels[(y * photo.width + x) * 4 + 3];
					if (alpha >= 128) { count++; bottom = y; }
					if (!x || !y || x === photo.width - 1 || y === photo.height - 1) edge = Math.max(edge, alpha);
				}
			}
			return { width: photo.width, height: photo.height, edge, count, pad: photo.height - 1 - bottom };
		}, 'data:image/png;base64,' + png.toString('base64'));
		return { png, result };
	}

	const animationFile = await download('png');
	const animationPath = resolve(files, 'faith_furnace.png');
	await animationFile.saveAs(animationPath);
	await animationFile.saveAs(resolve(styleFiles, 'faith_furnace-animation.png'));
	const animation = await analyzePng(animationPath);
	assert.equal(animation.result.width, 672);
	assert.equal(animation.result.height, 615);
	assert.equal(animation.result.edge, 0, '透明贴图边缘被裁切');
	assert.ok(animation.result.count > 50000, '熔炉贴图内容过少');
	assert.ok(Math.abs(animation.result.pad - 40) <= 2, '2×2 地基锚点偏移 ' + animation.result.pad);
	console.log('动画 PNG 取景与锚点通过', animation.result);
	await page.locator('#toast').waitFor({ state: 'hidden' });

	await page.getByRole('radio', { name: '赛璐璐', exact: true }).click();
	await page.waitForFunction(() => document.querySelector('#view').dataset.style === 'cel');
	const celTriangles = +(await page.locator('#view').getAttribute('data-triangles'));
	assert.equal(celTriangles, 21296);
	assert.ok(celTriangles < triangles * 0.36);
	await page.screenshot({ path: output + '/faith-furnace-cel-free.png' });
	const celFile = await download('png');
	const celPath = resolve(styleFiles, 'faith_furnace-cel.png');
	await celFile.saveAs(celPath);
	const cel = await analyzePng(celPath);
	assert.equal(cel.result.width, 672);
	assert.equal(cel.result.height, 615);
	assert.equal(cel.result.edge, 0);
	assert.notEqual(
		createHash('sha256').update(animation.png).digest('hex'),
		createHash('sha256').update(cel.png).digest('hex'),
	);
	console.log('赛璐璐 PNG 与两种画风差异通过', cel.result);

	await page.getByRole('button', { name: '鎏金', exact: true }).click();
	await page.fill('#girth', '108');
	await page.fill('#height', '112');
	const jsonFile = await download('json');
	const jsonPath = resolve(files, 'faith_furnace.json');
	await jsonFile.saveAs(jsonPath);
	const scheme = JSON.parse((await readFile(jsonPath)).toString('utf8'));
	assert.equal(scheme.building, 'faith_furnace');
	assert.deepEqual(scheme.footprint, [2, 2]);
	assert.equal(scheme.parameters.girth, 108);
	assert.equal(scheme.parameters.height, 112);
	assert.equal(scheme.parameters.palette, 'sun');
	assert.equal(scheme.parameters.style, 'cel');
	assert.equal(scheme.frame.width, 134.4);
	assert.deepEqual(scheme.anchor, [scheme.frame.width / 2, scheme.frame.height - scheme.frame.below]);
	console.log('熔炉 JSON 参数与取景锚点通过', scheme.frame);

	await page.getByRole('button', { name: '恢复默认参数', exact: true }).click();
	await page.waitForSelector('#view[data-style=cel]');
	await page.click('[data-style=animation][role=radio]');
	await page.waitForFunction(() => document.querySelector('#view').dataset.style === 'animation');
	await page.setInputFiles('#file', jsonPath);
	await page.waitForFunction(() => document.querySelector('#view').dataset.style === 'cel'
		&& document.querySelector('#girth').value === '108'
		&& document.querySelector('#height').value === '112');
	assert.equal(await page.locator('#building').inputValue(), 'faith_furnace');
	assert.equal(await page.locator('#buildingName').textContent(), '信仰熔炉');
	assert.equal(await page.locator('#palette [data-value=sun]').getAttribute('aria-pressed'), 'true');
	console.log('熔炉 JSON 跨视图往返通过');

	const glbFile = await download('glb');
	const glbPath = resolve(files, 'faith_furnace.glb');
	await glbFile.saveAs(glbPath);
	const glb = await readFile(glbPath);
	assert.equal(glb.toString('utf8', 0, 4), 'glTF');
	assert.equal(glb.readUInt32LE(4), 2);
	assert.equal(glb.readUInt32LE(8), glb.length);
	const model = JSON.parse(glb.toString('utf8', 20, 20 + glb.readUInt32LE(12)));
	const names = model.nodes.map(node => node.name);
	for (const name of ['FaithFurnace', 'ForgeBase', 'FurnaceBody', 'FurnaceMouth', 'Handles', 'BeastFeet', 'Flames', 'Embers']) {
		assert.ok(names.includes(name), name);
	}
	const glbTriangles = model.meshes.reduce((total, mesh) => total + mesh.primitives.reduce(
		(sum, primitive) => sum + model.accessors[primitive.indices].count / 3, 0), 0);
	assert.equal(glbTriangles, triangles, 'GLB 应始终导出完整的 3D 动画母版');
	assert.equal(model.cameras, undefined);
	assert.equal(model.images, undefined);
	assert.equal(model.animations[0].name, 'FlameTurn');
	console.log('熔炉 GLB 分组与火星动画通过，三角面', glbTriangles);

	await page.locator('#toast').waitFor({ state: 'hidden' });
	await page.getByRole('button', { name: '自动旋转', exact: true }).click();
	await page.waitForTimeout(650);
	await page.screenshot({ path: output + '/faith-furnace-rotated.png' });
	await page.getByRole('button', { name: '自动旋转', exact: true }).click();

	for (const [width, height] of [[1440, 900], [1280, 720], [1024, 768], [900, 720], [768, 1024], [390, 844]]) {
		await page.setViewportSize({ width, height });
		await page.waitForTimeout(140);
		const layout = await page.evaluate(() => {
			const aside = document.querySelector('aside');
			const panel = { scrollHeight: aside.scrollHeight, clientHeight: aside.clientHeight };
			const box = selector => {
				const element = document.querySelector(selector);
				if (!element || element.hidden || getComputedStyle(element).display === 'none') return null;
				const rect = element.getBoundingClientRect();
				return { left: rect.left, top: rect.top, right: rect.right, bottom: rect.bottom };
			};
			const overlap = (a, b) => !!a && !!b
				&& !(a.right <= b.left || b.right <= a.left || a.bottom <= b.top || b.bottom <= a.top);
			const styles = box('#styles');
			return {
				panel,
				overflow: document.body.scrollWidth > innerWidth + 1,
				overlapIdentity: overlap(styles, box('.identity')),
				overlapTools: overlap(styles, box('.view-tools')),
				overlapControls: overlap(styles, box('#controls')),
			};
		});
		assert.equal(layout.overflow, false, width + '×' + height + ' 横向溢出');
		assert.equal(layout.overlapIdentity, false, width + '×' + height + ' 画风栏遮挡标题');
		assert.equal(layout.overlapTools, false, width + '×' + height + ' 画风栏遮挡视角工具');
		assert.equal(layout.overlapControls, false, width + '×' + height + ' 画风栏遮挡底部工具栏');
		if (width >= 861) {
			assert.ok(layout.panel.scrollHeight <= layout.panel.clientHeight + 1,
				width + '×' + height + ' 参数区超出可视高度');
		}
	}

	assert.deepEqual(errors, []);
	console.log('信仰熔炉浏览器验收通过');
} finally {
	await browser.close();
}
