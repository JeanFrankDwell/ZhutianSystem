import { build } from 'esbuild';
import { mkdir, readFile, writeFile } from 'node:fs/promises';

// 单文件可经 file:// 离线打开。
const { outputFiles } = await build({
	entryPoints: ['src/app.js'], bundle: true, minify: true,
	format: 'iife', target: 'es2022', write: false,
});
let html = await readFile('src/index.template.html', 'utf8');
const css = await readFile('src/style.css', 'utf8');
const license = await readFile('node_modules/three/LICENSE', 'utf8');
html = html.replace('/* styles */', () => css)
	.replace('/* application */', () => '/*! Three.js\n' + license + '*/\n' + outputFiles[0].text);
await mkdir('dist', { recursive: true });
await writeFile('dist/index.html', html);
console.log('已生成离线预览 dist/index.html');

const sky = await build({
	entryPoints: ['src/sky.js'], bundle: true, minify: true,
	format: 'iife', target: 'es2022', write: false,
});
const template = await readFile('src/sky.html', 'utf8');
await writeFile('dist/sky.html', template.replace('/* preview */', () => '/*! Three.js\n' + license + '*/\n' + sky.outputFiles[0].text));
