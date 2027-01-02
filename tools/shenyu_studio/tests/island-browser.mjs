import { chromium } from 'playwright-core';
import { pathToFileURL } from 'node:url';
import { resolve } from 'node:path';
import { mkdir, readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';

const output = resolve('../../artifacts/screenshots/0.9/shenyu-studio');
await mkdir(output, { recursive: true });
await mkdir('dist/check/styles', { recursive: true });
const browser = await chromium.launch({ channel: 'chrome', args: ['--use-angle=swiftshader'] });
try {
	const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
	const errors = [];
	page.on('pageerror', error => errors.push(error.message));
	await page.goto(pathToFileURL(resolve('dist/index.html')).href + '?building=island');
	await page.waitForSelector('#view[data-building=island][data-style=cel]');
	async function save(format, path) {
		await page.click('#export');
		const pending = page.waitForEvent('download');
		await page.click('[data-format=' + format + ']');
		const file = await pending;
		assert.equal(file.suggestedFilename(), 'island.' + format);
		await file.saveAs(path);
		return file;
	}
	for (const style of ['animation', 'cel']) {
		await page.click('[data-style="' + style + '"][role=radio]');
		await page.waitForSelector('#view[data-style=' + style + ']');
		for (const [name, offset] of [['oblique', 0], ['front', 104], ['rotated', 310]]) {
			await page.click('#fit');
			if (offset) {
				await page.mouse.move(550, 420);
				await page.mouse.down();
				await page.mouse.move(550 + offset, 420, { steps: 6 });
				await page.mouse.up();
			}
			await page.waitForTimeout(220);
			await page.screenshot({ path: output + '/island-' + style + '-' + name + '.png' });
		}
		const image = await save('png', 'dist/check/styles/island-' + style + '.png');
		if (style === 'animation') await image.saveAs('dist/check/island.png');
		await page.locator('#toast').waitFor({ state: 'hidden' });
	}
	await page.click('#fit');
	await page.uncheck('#companions input');
	await page.screenshot({ path: output + '/island-empty.png' });
	await save('glb', 'dist/check/island.glb');
	const bytes = await readFile('dist/check/island.glb');
	const gltf = JSON.parse(bytes.toString('utf8', 20, 20 + bytes.readUInt32LE(12)));
	assert.ok(!gltf.nodes.some(node => ['MainTemple', 'FaithFurnace'].includes(node.name)));
	assert.equal(gltf.animations[0].name, 'JadeTurn');
	await page.fill('#depth', '118');
	await save('json', 'dist/check/island.json');
	await page.selectOption('#building', 'main_temple');
	await page.setInputFiles('#file', 'dist/check/island.json');
	await page.waitForSelector('#view[data-building=island]');
	assert.equal(await page.inputValue('#depth'), '118');
	assert.deepEqual(errors, []);
	console.log('浮空岛双画风、空岛导出、玉核动画与方案往返通过');
} finally {
	await browser.close();
}
