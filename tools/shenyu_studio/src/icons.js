const paths = {
	cube: 'M12 2 3 7v10l9 5 9-5V7zM3 7l9 5 9-5M12 12v10M7.5 4.5l9 5',
	grid: 'M12 2 1 9l11 7 11-7zM1 13l11 7 11-7M6.5 5.5l11 7m0-7-11 7',
	down: 'm6 9 6 6 6-6',
	plus: 'M5 12h14M12 5v14',
	minus: 'M5 12h14',
	folder: 'M3 9V5h6l2 2h9v3M3 19l-1-9h20l-3 9z',
	save: 'M12 2v13m-5-5 5 5 5-5M4 14v6h16v-6',
	image: 'M3 4h18v16H3zM3 17l5-5 4 4 4-5 5 5M9 8a1 1 0 1 0 .01 0',
	full: 'M9 4H4v5m11-5h5v5M4 15v5h5m11-5v5h-5',
	focus: 'M9 4H4v5m11-5h5v5M4 15v5h5m11-5v5h-5M12 8a4 4 0 1 0 .001 0',
	orbit: 'M12 6a6 6 0 1 0 0 12 6 6 0 1 0 0-12M4 10c-7 5 3 7 13 4 7-2 6-5 2-5m2-2-2 2 2 2',
	mouse: 'M12 2a7 7 0 0 0-7 7v6a7 7 0 0 0 14 0V9a7 7 0 0 0-7-7zM12 6v4',
	sliders: 'M3 6h3m5 0h10M3 12h10m5 0h3M3 18h3m5 0h10M8.5 3.7a2.3 2.3 0 1 0 .01 0m7 6a2.3 2.3 0 1 0 .01 0m-7 6a2.3 2.3 0 1 0 .01 0',
	reset: 'M4 10a8 8 0 1 1 2 8M4 4v6h6',
	roof: 'M2 9q6 0 10-6 4 6 10 6l-4 2H6zM6 12v6m12-6v6m-9 0v-5h6v5M4 19h16M2 22h20',
	sun: 'M12 7a5 5 0 1 0 .001 0M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1.4 1.4M19 5l-1.4 1.4M5 19l1.4-1.4M19 19l-1.4-1.4',
	mesh: 'M12 3 2 20h20zM7 11.5h10L12 20z',
};

export function installIcons() {
	for (const icon of document.querySelectorAll('[data-icon]')) {
		icon.innerHTML = '<svg width="100%" height="100%" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.65" stroke-linejoin="round" stroke-linecap="round"><path d="' + paths[icon.dataset.icon] + '"/></svg>';
	}
}
