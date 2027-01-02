import { chromium } from 'playwright-core';
import { pathToFileURL } from 'node:url';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { copyFile, mkdir, readFile, writeFile } from 'node:fs/promises';

const output = resolve(fileURLToPath(new URL('../../../artifacts/screenshots/0.9/shenyu-studio', import.meta.url)));
const studio = resolve(fileURLToPath(new URL('../dist/index.html', import.meta.url)));
await mkdir(output, { recursive: true });

const browser = await chromium.launch({ channel: 'chrome', headless: true });
try {
	const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
	await page.goto(pathToFileURL(studio).href);
	await page.locator('#toast').waitFor({ state: 'hidden' });

	async function style(styleId) {
		await page.locator('#styles [data-style=' + styleId + ']').click();
		await page.waitForFunction(value => document.querySelector('#view').dataset.style === value, styleId);
		await page.waitForTimeout(120);
		await page.locator('#toast').waitFor({ state: 'hidden' });
	}

	async function drag(offset) {
		const box = await page.locator('#view').boundingBox();
		const x = box.x + box.width * 0.5;
		const y = box.y + box.height * 0.48;
		await page.mouse.move(x, y);
		await page.mouse.down();
		await page.mouse.move(x + offset, y, { steps: 12 });
		await page.mouse.up();
		await page.waitForTimeout(160);
	}

	for (const styleId of ['animation', 'cel']) {
		await style(styleId);
		await page.screenshot({ path: output + '/style-' + styleId + '-free.png' });
	}

	await page.selectOption('#building', 'faith_furnace');
	await page.waitForFunction(() => document.querySelector('#view').dataset.building === 'faith_furnace');
	for (const styleId of ['animation', 'cel']) {
		await style(styleId);
		await page.getByRole('button', { name: '复位视角' }).click();
		await page.screenshot({ path: output + '/faith-furnace-' + styleId + '-oblique.png' });
		await drag(104);
		await page.screenshot({ path: output + '/faith-furnace-' + styleId + '-front.png' });
		await page.getByRole('button', { name: '复位视角' }).click();
		await drag(260);
		await page.screenshot({ path: output + '/faith-furnace-' + styleId + '-rotated.png' });
	}
} finally {
	await browser.close();
}

const looks = [['animation', '01 东方 3D 动画'], ['cel', '02 国风赛璐璐']];
const sheet = await chromium.launch({ channel: 'chrome', headless: true });
try {
	const page = await sheet.newPage({ viewport: { width: 1600, height: 660 }, deviceScaleFactor: 1 });
	const panels = await Promise.all(looks.map(async ([styleId, label]) => {
		const image = (await readFile(output + '/style-' + styleId + '-free.png')).toString('base64');
		return `<section><h2>${label}</h2><img src="data:image/png;base64,${image}"></section>`;
	}));
	const html = `<!doctype html><html lang="zh-CN"><meta charset="utf-8"><style>
*{box-sizing:border-box}body{margin:0;background:#0b121c;color:#f4eddd;font-family:'Microsoft YaHei',sans-serif;padding:24px 28px 28px}
header{height:90px}h1{margin:0;font:700 30px SimSun;letter-spacing:2px}p{color:#97a6b3;margin:12px 0 0}
main{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:18px}
h2{font-size:16px;font-weight:500;margin:0 0 8px}img{display:block;width:100%;border:1px solid #ffffff17;border-radius:8px}
</style><header><h1>主神殿 · 两种画风</h1><p>同一套程序化 3D 母版 / HTML 实时切换 / 透明贴图与三维母版导出</p></header><main>${panels.join('')}</main></html>`;
	await writeFile(output + '/styles-free-overview.html', html);
	await page.goto(pathToFileURL(output + '/styles-free-overview.html').href);
	await page.screenshot({ path: output + '/styles-free-overview.png', fullPage: true });
	await copyFile(output + '/styles-free-overview.png', output + '/styles-overview.png');

	const views = ['oblique', 'front', 'rotated'];
	const furnacePanels = await Promise.all(looks.map(async ([styleId, label]) => {
		const images = await Promise.all(views.map(async view => {
			const image = (await readFile(output + '/faith-furnace-' + styleId + '-' + view + '.png')).toString('base64');
			return `<figure><img src="data:image/png;base64,${image}"><figcaption>${view}</figcaption></figure>`;
		}));
		return `<section><h2>${label}</h2><div>${images.join('')}</div></section>`;
	}));
	const furnaceHtml = `<!doctype html><html lang="zh-CN"><meta charset="utf-8"><style>
*{box-sizing:border-box}body{margin:0;background:#0b121c;color:#f4eddd;font-family:'Microsoft YaHei',sans-serif;padding:24px 28px 30px}
header{height:90px}h1{margin:0;font:700 30px SimSun;letter-spacing:2px}p{color:#97a6b3;margin:12px 0 0}
main{display:grid;gap:22px}section>h2{font-size:16px;font-weight:500;margin:0 0 8px}section>div{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:12px}
figure{margin:0}img{display:block;width:100%;border:1px solid #ffffff17;border-radius:8px}figcaption{margin-top:5px;color:#8295a7;font-size:12px}
</style><header><h1>信仰熔炉 · 两种画风</h1><p>2×2 青石台 / 兽首鼎足 / 鎏金云纹 / 敞口炉火</p></header><main>${furnacePanels.join('')}</main></html>`;
	await writeFile(output + '/faith-furnace-views-overview.html', furnaceHtml);
	await page.setViewportSize({ width: 1600, height: 920 });
	await page.goto(pathToFileURL(output + '/faith-furnace-views-overview.html').href);
	await page.screenshot({ path: output + '/faith-furnace-views-overview.png', fullPage: true });
} finally {
	await sheet.close();
}


