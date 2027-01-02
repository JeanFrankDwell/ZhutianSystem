// 周期性圆丘高度场的中心差分，边界也使用相邻瓦片的采样。
export function cloudNormal(size=512) {
	let seed = 947;
	const random = () => (seed = seed*16807%2147483647)/2147483647;
	const heights = new Float32Array(size*size);
	for(const [count,weight] of [[6,1],[13,.34],[27,.102],[57,.028]]) {
		const centers = Array.from({length:count*count},()=>[random(),random(),random()*.25]);
		for(let row=0;row<size;row++) for(let column=0;column<size;column++) {
			const x = column*count/size;
			const y = row*count/size;
			let sum = 0;
			for(let iy=Math.floor(y)-1;iy<=Math.floor(y)+1;iy++){
				for(let ix=Math.floor(x)-1;ix<=Math.floor(x)+1;ix++){
					const [cx,cy,bias] = centers[((iy+count)%count)*count+(ix+count)%count];
					const distance = (x-ix-cx)**2+(y-iy-cy)**2;
					sum += Math.exp(-6*(distance+bias));
				}
			}
			heights[row*size+column] += weight*Math.log(sum+.002)/6;
		}
	}
	const data = new Uint8ClampedArray(size*size*4);
	const sample = (x,y)=>heights[((y+size)%size)*size+(x+size)%size];
	for(let y=0;y<size;y++) for(let x=0;x<size;x++){
		const dx = (sample(x-1,y)-sample(x+1,y))*size/20;
		const dy = (sample(x,y-1)-sample(x,y+1))*size/20;
		const scale = 127/Math.hypot(dx,dy,1);
		data.set([128+scale*dx,128+scale*dy,128+scale,255],4*(y*size+x));
	}
	return data;
}
