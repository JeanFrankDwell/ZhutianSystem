import { chromium } from 'playwright-core';
import { mkdir, readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
import { pathToFileURL } from 'node:url';
import { resolve } from 'node:path';

const output = resolve('../../artifacts/screenshots/0.9/shenyu-studio');
await mkdir(output, { recursive: true });
const browser = await chromium.launch({
	channel: process.env.STUDIO_BROWSER || 'chrome', headless: true,
	args: ['--use-angle=swiftshader'],
});
try {
	const errors = [];
	const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
	page.on('pageerror', e => errors.push(e.message));
	page.on('console', msg => { if (msg.type() === 'error') errors.push(msg.text()); });
	page.setDefaultTimeout(15000);
	await page.goto(pathToFileURL(resolve('dist/index.html')).href);
	await page.screenshot({ path: output + '/studio.png' });
	assert.deepEqual(errors, []);
	const count = await page.locator('#view').getAttribute('data-triangles');
	assert.ok(Number(count) > 0, '网页尚未渲染主神殿');
	console.log('主神殿预览通过，三角面数', count);
	const tabs = page.getByRole('tab');
	assert.equal(await tabs.count(), 0);
	assert.equal(await page.locator('canvas').count(), 1);
	assert.equal(await page.locator('#sources, #compare, #game, #island').count(), 0);
	await page.getByRole('button', { name: '一级', exact: true }).click();
	await page.waitForFunction(n => +document.querySelector('#view').dataset.triangles < n, +count);
	await page.getByRole('button', { name: '恢复默认参数' }).click();
	await page.waitForFunction(n => +document.querySelector('#view').dataset.triangles === n, +count);
	assert.deepEqual(errors, []);
	console.log('切换等级、复位通过');
	const files = resolve('dist/check');
	await mkdir(files, { recursive: true });
	async function download(format) {
		await page.click('#export');
		assert.ok(await page.isVisible('[data-format=' + format + ']'), '没有导出选项 ' + format);
		const action = page.waitForEvent('download');
		await page.click('[data-format=' + format + ']');
		const file = await Promise.race([
			action, page.getByRole('status').filter({ hasText: '导出失败' }).waitFor().then(() => null),
		]);
		assert.ok(file, '没有生成文件 ' + format);
		assert.equal(file.suggestedFilename(), 'main_temple.' + format);
		const path = resolve(files, file.suggestedFilename());
		await file.saveAs(path);
		return readFile(path);
	}
	const png = await download('png');
	const info = await page.evaluate(async data => {
		const photo = await createImageBitmap(await (await fetch(data)).blob());
		const c = new OffscreenCanvas(photo.width, photo.height).getContext('2d');
		c.drawImage(photo, 0, 0);
		const pixels = c.getImageData(0, 0, photo.width, photo.height).data;
		let edge = 0, count = 0, bottom = 0;
		for (let y = 0; y < photo.height; y++) {
			for (let x = 0; x < photo.width; x++) {
				const a = pixels[(y * photo.width + x) * 4 + 3];
				if (a >= 128) { count++; bottom = y; }
				if (!x || !y || x === photo.width - 1 || y === photo.height - 1) edge = Math.max(edge, a);
			}
		}
		return { width: photo.width, height: photo.height, count, edge, pad: photo.height - 1 - bottom };
	}, 'data:image/png;base64,' + png.toString('base64'));
	assert.equal(info.width, 1008);
	assert.equal(info.edge, 0, '透明贴图边缘被裁切');
	assert.ok(info.count > 120000);
	assert.ok(Math.abs(info.pad - 60) <= 2, '主神殿底边应预留 12 个地图像素');
	console.log('PNG 透明边和地基对齐通过', info);
	const glb = await download('glb');
	assert.equal(glb.toString('utf8', 0, 4), 'glTF');
	assert.equal(glb.readUInt32LE(4), 2);
	assert.equal(glb.readUInt32LE(8), glb.length);
	const model = JSON.parse(glb.toString('utf8', 20, 20 + glb.readUInt32LE(12)));
	const names = model.nodes.map(o => o.name);
	for (const name of ['MainTemple', 'Terrace', 'UpperRoof', 'LowerRoof', 'Crown', 'Halo']) assert.ok(names.includes(name), name);
	assert.equal(model.cameras, undefined);
	assert.equal(model.images, undefined);
	assert.equal(model.animations[0].name, 'HaloTurn');
	console.log('GLB 模型分组与光环动画通过');
	await page.getByRole('button', { name: '鎏金' }).click();
	await page.fill('#height', '116');
	const json = JSON.parse((await download('json')).toString('utf8'));
	assert.equal(json.parameters.height, 116);
	assert.equal(json.parameters.palette, 'sun');
	assert.equal(json.building, 'main_temple');
	await page.getByRole('button', { name: '恢复默认参数' }).click();
	await page.setInputFiles('#file', resolve(files, 'main_temple.json'));
	await page.waitForFunction(() => document.querySelector('#height').value === '116');
	assert.equal(await page.locator('[data-value=sun]').getAttribute('aria-pressed'), 'true');
	assert.deepEqual(errors, []);
	console.log('JSON 参数方案往返通过');
	await page.getByRole('button', { name: '恢复默认参数' }).click();
	await page.getByRole('button', { name: '放大' }).click();
	await page.waitForFunction(() => document.querySelector('#zoom').textContent === '110%');
	await page.getByRole('button', { name: '复位视角' }).click();
	await page.waitForFunction(() => document.querySelector('#zoom').textContent === '100%');
	await page.mouse.move(0, 0);
	await page.locator('#toast').waitFor({ state: 'hidden' });
	for (const [width, height] of [[1280, 720], [1920, 1080]]) {
		await page.setViewportSize({ width, height });
		await page.screenshot({ path: output + '/studio-' + height + '.png' });
		assert.ok(await page.evaluate(() => {
			const panel = document.querySelector('aside');
			return panel.scrollHeight <= panel.clientHeight + 1;
		}), '参数区超出 ' + height + 'p 可视高度');
	}
	assert.deepEqual(errors, []);
	console.log('缩放、720p / 1080p 布局通过');
} finally {
	await browser.close();
}
