// Original mechanical game effects. No sampled recordings or external dependencies.
// Each impact combines a damped spring, a second resonance and seeded contact noise.
import {writeFileSync,readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const rate = 44100;
const cues = {
  // duration (ms), peak, [delay ms, gain, initial Hz, resting Hz, decay ms, noise]
  move: [90, .15, [[0, 1, 720, 370, 8, .22], [14, .15, 310, 220, 9, .1]]],
  flip: [108, .23, [[0, .65, 500, 285, 10, .15], [28, 1, 410, 940, 11, .06]]],
  land: [152, .29, [[0, 1, 390, 123, 20, .11], [54, .29, 164, 318, 14, .03]]],
  pop: [66, .24, [[0, 1, 410, 1200, 10, .085]]],
  score: [112, .39, [[0, 1, 2300, 1340, 7, .43], [2, .57, 890, 1050, 18, .02]]],
};
for(const [name,[ms,peak,impacts]] of Object.entries(cues)){
  const samples=new Float64Array(Math.round(rate*ms/1000));
  let seed=18971;
  for(const [delay,gain,initial,rest,decay,noise] of impacts){
    let phase=0;
    for(let i=Math.ceil(delay*rate/1000);i<samples.length;i++){
      const t=i*1000/rate-delay;
      phase+=2*Math.PI*(rest+(initial-rest)*Math.exp(-2*t/decay))/rate;
      seed=(Math.imul(seed,1664525)+1013904223)>>>0;
      const tap=(seed/2147483648-1)*noise*Math.exp(-t/2);
      const env=Math.min(1,t/.65,(samples.length-i-1)/100)*Math.exp(-t/decay);
      samples[i]+=gain*env*(Math.sin(phase)+.21*Math.sin(phase*2.19)+tap);
    }
  }
  const scale=32767*peak/Math.max(...samples.map(Math.abs));
  const wav=Buffer.alloc(44+2*samples.length);
  wav.write('RIFF'); wav.writeUInt32LE(wav.length-8,4); wav.write('WAVEfmt ',8);
  wav.writeUInt32LE(16,16); wav.writeUInt16LE(1,20); wav.writeUInt16LE(1,22);
  wav.writeUInt32LE(rate,24); wav.writeUInt32LE(rate*2,28);
  wav.writeUInt16LE(2,32); wav.writeUInt16LE(16,34); wav.write('data',36);
  wav.writeUInt32LE(wav.length-44,40);
  samples.forEach((v,i)=>wav.writeInt16LE(Math.round(v*scale),44+2*i));
  const file=new URL('../assets/cues/'+name+'.wav', import.meta.url);
  if(process.argv.includes('--check')) assert(readFileSync(file).equals(wav),name);
  else writeFileSync(file,wav);
}
