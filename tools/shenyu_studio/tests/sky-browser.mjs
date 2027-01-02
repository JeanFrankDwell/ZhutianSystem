import { chromium } from 'playwright-core';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import assert from 'node:assert/strict';
import { mkdir } from 'node:fs/promises';

const output = resolve('../../artifacts/screenshots/0.9/shenyu-studio');
await mkdir(output, { recursive: true });
const browser = await chromium.launch({ channel: 'chrome', args: ['--use-angle=swiftshader'] });
try {
	const page = await browser.newPage({ viewport: { width: 1200, height: 760 } });
	const errors = [];
	page.on('pageerror', error => errors.push(error.message));
	page.on('console', message => { if (message.type() === 'error') errors.push(message.text()); });
	await page.goto(pathToFileURL(resolve('dist/sky.html')).href);
	assert.equal(await page.locator('canvas[data-building=island]').count(), 1, '云海预览应展示浮岛');
	assert.equal(await page.locator('[data-hour]').count(), 4);
	assert.equal(await page.getAttribute('#models','aria-pressed'), 'true');
	await page.click('#wind');
	assert.equal(await page.getAttribute('#wind','aria-pressed'), 'false');
	for (const style of ['cel','animation']) {
		await page.click('#' + style);
		for (const [hour, drag] of [[12,0],[18,95],[0,305],[6,0]]) {
			await page.click('#reset');
			await page.click('[data-hour="' + hour + '"]');
			assert.equal(await page.getAttribute('[data-hour="' + hour + '"]','aria-pressed'), 'true');
			assert.equal(await page.getAttribute('canvas','data-style'),style);
			if (drag) {
				await page.mouse.move(600,350);
				await page.mouse.down();
				await page.mouse.move(600+drag,350,{steps:3});
				await page.mouse.up();
			}
			await page.screenshot({path: output + '/sky-' + style + '-' + hour + '.png'});
		}
	}
	await page.click('#cel');
	await page.click('[data-hour="12"]');
	await page.setViewportSize({width:1440,height:640});
	await page.click('#reset');
	await page.mouse.move(700,320);
	await page.mouse.down();
	await page.mouse.move(700,292,{steps:3});
	await page.mouse.up();
	await page.screenshot({path: output + '/sky-low.png'});
	await page.setViewportSize({width:1200,height:760});
	await page.click('#reset');
	await page.mouse.move(600,350);
	await page.mouse.down();
	await page.mouse.move(600,480,{steps:3});
	await page.mouse.up();
	await page.mouse.wheel(0,440);
	await page.waitForTimeout(400);
	await page.screenshot({path: output + '/sky-ring.png'});
	await page.fill('#density','30');
	await page.click('#volume');
	assert.equal(await page.getAttribute('#volume','aria-pressed'),'true');
	await page.click('#models');
	assert.equal(await page.getAttribute('#volume','aria-pressed'),'false');
	await page.click('#clouds');
	assert.ok(await page.isDisabled('#density'));
	assert.equal(await page.getAttribute('#clouds','aria-pressed'), 'false');
	assert.deepEqual(errors, []);
} finally {
	await browser.close();
}
