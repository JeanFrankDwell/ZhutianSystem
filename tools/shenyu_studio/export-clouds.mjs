import { writeFile } from 'node:fs/promises';
import { build } from 'esbuild';
import { chromium } from 'playwright-core';

const bundle = await build({
	stdin:{resolveDir:import.meta.dirname, contents:`
		import { Scene, WebGLRenderer, OrthographicCamera } from 'three';
		import { createHorizon } from './src/horizon.js';
		import { cloudNormal } from './src/cloud-normal.js';

		const renderer = new WebGLRenderer({preserveDrawingBuffer:true});
		const scene = new Scene();
		const backdrop = new OrthographicCamera(-42,42,12.8,-12.8,.01,100);
		const sky = createHorizon(backdrop);
		sky.update(0);
		function capture(width,height,view) {
			renderer.setSize(width,height);
			renderer.render(scene,view);
			return renderer.domElement.toDataURL().split(',')[1];
		}
		window.bake = name=>{
			if(name==='cloud_normal'){
				const canvas = document.createElement('canvas');
				canvas.width = canvas.height = 512;
				canvas.getContext('2d').putImageData(new ImageData(cloudNormal(),512,512),0,0);
				return canvas.toDataURL().split(',')[1];
			}
			if(name==='mountains'){
				const root = backdrop.children[0];
				root.scale.setScalar(1);
				root.children[0].visible = false;
				for(const peak of root.children.slice(1)){
					peak.material.uniforms.tones.value[1].set(0);
					peak.material.uniforms.tones.value[3].set(0xffffff);
				}
				scene.add(backdrop);
				return capture(1024,320,backdrop);
			}
		};
	`}, bundle:true,write:false,
});
const browser = await chromium.launch({channel:'chrome',args:['--use-angle=swiftshader']});
try {
	const page = await browser.newPage();
	page.on('console',msg=>{if(msg.type()==='error') console.error(msg.text());});
	await page.addScriptTag({content:bundle.outputFiles[0].text});
	for(const name of ['cloud_normal','mountains']){
		const bytes = await page.evaluate(key=>window.bake(key),name);
		await writeFile(new URL('../../assets/ui/'+name+'.png',import.meta.url),Buffer.from(bytes,'base64'));
		console.log(name);
	}
} finally {
	await browser.close();
}
