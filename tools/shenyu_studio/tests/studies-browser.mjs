import { chromium } from 'playwright-core';
import { mkdir, readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import { studies } from '../src/studies.js';

const output = fileURLToPath(new URL('../../../artifacts/screenshots/0.9/shenyu-studio/studies/', import.meta.url));
await mkdir(output, { recursive: true });
const browser = await chromium.launch({ channel: 'chrome', headless: true });
try {
	const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
	const errors = [];
	page.on('pageerror', error => errors.push(error.message));
	page.on('console', msg => { if (msg.type() === 'error') errors.push(msg.text()); });
	await page.goto(new URL('../dist/index.html', import.meta.url).href);
	const rows = [];
	const ids = ['main_temple', 'faith_furnace', 'observatory'];
	async function download(type) {
		await page.click('#export');
		const file = page.waitForEvent('download');
		await page.click('[data-format=' + type + ']');
		return readFile(await (await file).path());
	}
	for (const [study, label] of Object.entries({ '': '原版对照', ...studies })) {
		const images = [];
		for (const id of ids) {
			await page.selectOption('#building', id);
			if (id === ids[0]) await page.selectOption('#study', study);
			await page.waitForFunction(([id, study]) => {
				const { dataset } = document.querySelector('#view');
				return dataset.building === id && dataset.study === study;
			}, [id, study]);
			const png = await download('png');
			assert.equal(png.subarray(1, 4).toString(), 'PNG');
			images.push('data:image/png;base64,' + png.toString('base64'));
			if (study === 'garden') {
				await page.locator('#toast').waitFor({ state: 'hidden' });
				await page.screenshot({ path: output + id + '.png' });
				const scheme = await download('json');
				assert.equal(JSON.parse(scheme).parameters.study, study);
				await page.selectOption('#study', '');
				await page.setInputFiles('#file', { name: 'garden.json', mimeType: 'application/json', buffer: scheme });
				await page.waitForFunction(() => document.querySelector('#study').value === 'garden');
			}
		}
		rows.push({ label, images });
	}
	await page.selectOption('#building', 'system_lab');
	assert.ok(await page.locator('#studyRow').isVisible());
	assert.equal(await page.locator('#study option[value=ink]').evaluate(option => option.hidden), true);
	await page.selectOption('#building', 'island');
	assert.ok(await page.locator('#studyRow').isHidden());
	assert.deepEqual(errors, []);
	const sheet = await browser.newPage({ viewport: { width: 1170, height: 1480 } });
	await sheet.setContent(`<style>
	body{background:#192632;margin:0;color:#eee6cf;font:18px Microsoft YaHei}
	section{display:grid;grid-template-columns:150px repeat(3,340px);align-items:center;text-align:center}
	section+section{border-top:1px solid #334453;height:282px}
	header{padding:20px;color:#d8b778;letter-spacing:3px}
	img{width:320px;height:264px;object-fit:contain;margin:auto}
	</style><section><header>神域</header>主神殿<span>信仰熔炉</span><span>诸天观测台</span></section>` +
		rows.map(({ label, images }) => '<section><header>' + label + '</header>' +
			images.map(src => '<img src="' + src + '">').join('') + '</section>').join(''));
	await sheet.evaluate(() => Promise.all([...document.images].map(img => img.decode())));
	await sheet.screenshot({ path: output + 'compare.png', fullPage: true });
	console.log('15 个样板 PNG 与庭院方案导入导出通过');
} finally {
	await browser.close();
}
