import { TempleView } from './view.js';
import { defaultsFor } from './settings.js';
import { createHorizon } from './horizon.js';
import { attachClouds } from './cloud-volume.js';

const settings = defaultsFor('island');
const view = new TempleView(document.querySelector('canvas'), settings, 'island');
view.decor.ground.visible = false;
view.scene.add(view.camera);
const horizon = createHorizon(view.camera);
attachClouds(view,horizon.clouds);
horizon.clouds.visible = false;
view.scene.add(horizon.models);
const lights = {
	6: [0xffd39b,2.3,0xffe8df,1.26],
	12: [0xffefd4,2.65,0xdcf0ef,1.38],
	18: [0xffa361,2.55,0xffb3ac,1.13],
	0: [0x97caff,1.42,0x91adfc,.82],
};
let hour = 12;
let time = 0;
const buttons = document.querySelectorAll('[data-hour]');
function illuminate(value) {
	hour = value;
	horizon.setHour(hour);
	const [sun,power,sky,fill] = lights[hour];
	view.sun.color.setHex(sun);
	view.sun.intensity = power;
	view.fill.color.setHex(sky);
	view.fill.intensity = fill;
	view.rim.intensity = hour === 0 ? 1.55 : 1.05;
	view.fill.groundColor.setHex(hour === 0 ? 0x404386 : 0x8e9dbd);
	for (const button of buttons) button.setAttribute('aria-pressed', Number(button.dataset.hour)===hour);
	view.draw();
}
for (const button of buttons) button.onclick = () => illuminate(Number(button.dataset.hour));
const byId = id => document.getElementById(id);
byId('density').oninput = event => {
	horizon.clouds.material.uniforms.density.value = event.target.valueAsNumber/100;
	horizon.update(time);
	view.draw();
};
function style(id) {
	for(const key of ['cel','animation']) byId(key).setAttribute('aria-pressed', key===id);
	if (view.styleId!==id) view.update({...settings,style:id});
	horizon.cel.value = Number(id==='cel');
	illuminate(hour);
}
for (const id of ['cel','animation']) byId(id).onclick = () => style(id);
byId('reset').onclick = () => view.reset();
byId('full').onclick = () => document.fullscreenElement ? document.exitFullscreen() : document.documentElement.requestFullscreen();
let wind = true;
byId('wind').onclick = () => byId('wind').setAttribute('aria-pressed',wind = !wind);
let enabled = true;
let mode = 'models';
function showClouds() {
	horizon.clouds.visible = enabled && mode==='volume';
	horizon.models.visible = enabled && mode==='models';
	byId('density').disabled = !enabled;
	byId('clouds').setAttribute('aria-pressed',enabled);
	for(const key of ['models','volume']) byId(key).setAttribute('aria-pressed',mode===key);
	horizon.update(time);
	view.draw();
}
byId('clouds').onclick = () => {
	enabled = !enabled;
	showClouds();
};
for(const key of ['models','volume']) byId(key).onclick = () => {
	mode = key;
	enabled = true;
	showClouds();
};
view.controls.addEventListener('change',()=>horizon.update(time));
view.observer.disconnect();
new ResizeObserver(()=>{ view.resize(); horizon.update(time); view.draw(); }).observe(view.canvas);
let last = performance.now();
function frame(now) {
	if (now-last>=32) {
		if (wind && enabled) {
			time += Math.min(.1,(now-last)/1000);
			horizon.update(time);
			view.draw();
		}
		last = now;
	}
	requestAnimationFrame(frame);
}
horizon.update(time);
style('cel');
requestAnimationFrame(frame);
