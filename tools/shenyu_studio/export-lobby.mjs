import { writeFile } from 'node:fs/promises';
import { build } from 'esbuild';
import { chromium } from 'playwright-core';

const bundle = await build({
	stdin: { resolveDir: import.meta.dirname, contents: `
		import { TempleView } from './src/view.js';
		import { defaultsFor, lobbySettings } from './src/settings.js';
		import { buildingList } from './src/catalog.js';

		const canvas = document.body.appendChild(document.createElement('canvas'));
		canvas.style.cssText = 'width:320px;height:320px';
		const view = new TempleView(canvas, defaultsFor());
		window.ids = buildingList.map(entry => entry.id);
		window.renderSprite = id => {
			const settings = lobbySettings(id);
			view.update(settings, id);
			return view.sprite(settings).toDataURL().split(',')[1];
		};
	` },
	bundle: true, write: false,
});
const browser = await chromium.launch({ channel: 'chrome', args: ['--use-angle=swiftshader'] });
try {
	const page = await browser.newPage();
	await page.addScriptTag({ content: bundle.outputFiles[0].text });
	for (const id of await page.evaluate(() => window.ids)) {
		if (id === 'island') continue;
		const data = await page.evaluate(key => window.renderSprite(key), id);
		const path = 'buildings/' + id;
		await writeFile(new URL('../../assets/' + path + '.png', import.meta.url), Buffer.from(data, 'base64'));
		console.log(path);
	}
} finally {
	await browser.close();
}
