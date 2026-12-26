// iOS bundles these same PCM samples from assets/cues.
const cues = {
  move: ['move', 0.68],
  flip: ['flip', 0.85],
  land: ['land', 1],
  pop: ['pop', 1],
  settle: ['land', 0.57],
  score: ['score', 1],
};

export class Sound {
  constructor(muted, haptics = true) {
    this.muted = muted;
    this.haptics = haptics;
    this.buffers = new Map();
    this.bytes = new Map(
      [...new Set(Object.values(cues).map(([file]) => file))].map((file) => [
        file,
        fetch(new URL('./assets/cues/' + file + '.wav', import.meta.url))
          .then((r) => (r.ok ? r.arrayBuffer() : null))
          .catch(() => null),
      ]),
    );
  }

  unlock() {
    const Context = window.AudioContext || window.webkitAudioContext;
    if (this.muted || !Context) return;
    if (!this.ctx) {
      try {
        this.ctx = new Context({ latencyHint: 'interactive' });
        for (const [file, bytes] of this.bytes) {
          bytes
            .then((data) => data && this.ctx.decodeAudioData(data))
            .then((buffer) => {
              if (buffer) this.buffers.set(file, buffer);
            })
            .catch(() => {});
        }
      } catch {
        return;
      }
    }
    if (this.ctx.state === 'suspended') this.ctx.resume().catch(() => {});
  }

  play(name, rate = 1, gain = 1) {
    if (this.muted || this.ctx?.state !== 'running') return;
    const [file, volume] = cues[name];
    const buffer = this.buffers.get(file);
    if (!buffer) return;
    const source = this.ctx.createBufferSource();
    const level = this.ctx.createGain();
    source.buffer = buffer;
    source.playbackRate.value = rate;
    level.gain.value = volume * gain;
    source.connect(level);
    level.connect(this.ctx.destination);
    source.start();
  }

  scoreHit() {
    this.play('score');
    // Browser haptics are optional. The cue still works without vibration.
    if (this.haptics) navigator.vibrate?.(12);
  }
}
