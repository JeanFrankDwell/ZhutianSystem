import { chromium } from 'playwright-core';
import { mkdir, readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import assert from 'node:assert/strict';
import { buildingList } from '../src/catalog.js';

const output = resolve('../../artifacts/screenshots/0.9/shenyu-studio');
const check = resolve('dist/check');
await mkdir(output, { recursive: true });
await mkdir(check + '/styles', { recursive: true });
const browser = await chromium.launch({
	channel: process.env.STUDIO_BROWSER || 'chrome', args: ['--use-angle=swiftshader'],
});
try {
	const page = await browser.newPage({ viewport: { width: 1280, height: 800 } });
	const errors = [];
	page.on('pageerror', error => errors.push(error.message));
	page.on('console', message => { if (message.type() === 'error') errors.push(message.text()); });
	await page.goto(pathToFileURL(resolve('dist/index.html')).href);
	const buildings = buildingList.slice(2, -1);
	const views = ['oblique', 'front', 'rotated'];
	async function download(id, format, file) {
		await page.click('#export');
		const pending = page.waitForEvent('download');
		await page.click('[data-format=' + format + ']');
		const result = await pending;
		assert.equal(result.suggestedFilename(), id + '.' + format);
		await result.saveAs(file);
		return result;
	}
	for (const style of ['cel', 'animation']) {
		const panels = [];
		for (const building of buildings) {
			const { id, name } = building;
			await page.selectOption('#building', id);
			await page.waitForSelector('#view[data-building=' + id + '][data-style=cel]');
			assert.equal(await page.locator('#level button').count(), building.ranges.level[1]);
			if (style === 'animation') await page.click('[role=radio][data-style=animation]');
			await page.waitForSelector('#view[data-style=' + style + ']');
			await page.locator('#toast').waitFor({ state: 'hidden' });
			const images = [];
			for (const [index, view] of views.entries()) {
				await page.click('#fit');
				const offset = [0, 59, 294][index];
				if (offset) {
					await page.mouse.move(475, 400);
					await page.mouse.down();
					await page.mouse.move(475 + offset, 400, { steps: 3 });
					await page.mouse.up();
				}
				await page.waitForTimeout(110);
				const shot = await page.screenshot({
					path: output + '/' + id + '-' + style + '-' + view + '.png',
					style: '.identity { visibility: hidden }',
					clip: { x: 112, y: 152, width: 720, height: 564 },
				});
				images.push('<img src="data:image/png;base64,' + shot.toString('base64') + '">');
			}
			panels.push('<section><b>' + name + '</b>' + images.join('') + '</section>');
			if (process.argv.includes('--preview')) continue;
			const path = check + '/' + id;
			const png = await download(id, 'png', check + '/styles/' + id + '-' + style + '.png');
			if (style === 'cel') await png.saveAs(path + '.png');
			if (style === 'cel') {
				await download(id, 'json', path + '.json');
				const scheme = JSON.parse(await readFile(path + '.json', 'utf8'));
				assert.deepEqual(scheme.footprint, building.footprint);
				assert.equal(scheme.parameters.style, style);
				await page.fill('#height', '110');
				await page.setInputFiles('#file', path + '.json');
				await page.waitForFunction(() => document.querySelector('#height').value === '100');
				await download(id, 'glb', path + '.glb');
				const buffer = await readFile(path + '.glb');
				const gltf = JSON.parse(buffer.toString('utf8', 20, 20 + buffer.readUInt32LE(12)));
				assert.equal(gltf.animations[0].name, building.animation.clip);
				assert.equal(gltf.cameras, undefined);
				assert.ok(gltf.nodes.some(node => node.name === building.animation.object));
				let count = 0;
				building.create({ style: 'animation' }).traverse(mesh => {
					if (mesh.isMesh) count += mesh.geometry.index.count;
				});
				assert.equal(gltf.meshes.flatMap(mesh => mesh.primitives).reduce((total, primitive) =>
					total + gltf.accessors[primitive.indices].count, 0), count);
			}
			console.log(name, style, '通过');
		}
		const sheet = await browser.newPage({ viewport: { width: 1050, height: 1974 } });
		await sheet.setContent('<style>body{margin:0;background:#16212b;color:#ffda94}section{display:flex;align-items:center;height:282px}b{width:54px;text-align:center;writing-mode:vertical-rl;letter-spacing:4px}img{width:332px}</style>' + panels.join(''));
		await sheet.screenshot({ path: output + '/landmarks-' + style + '.png' });
		await sheet.close();
	}
	assert.deepEqual(errors, []);
} finally {
	await browser.close();
}
