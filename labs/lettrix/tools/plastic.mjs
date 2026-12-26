// Bake a clear-coat layer for the native and web buttons. A short cylinder
// with hemispherical caps can be stretched along its middle without changing
// either end. The white/black alpha layer preserves each control's base color.
import { crc32, deflateSync } from 'node:zlib';
import { writeFileSync } from 'node:fs';

const radius = 96;
const height = radius * 2;
const width = height + 8;
const pixels = Buffer.alloc((1 + width * 4) * height);
const gauss = (v) => Math.exp(-v * v);
for (let y = 0; y < height; y++) {
  for (let x = 0; x < width; x++) {
    const u = x + 0.5;
    const dx = (u - Math.max(radius, Math.min(width - radius, u))) / radius;
    const dy = (y + 0.5 - radius) / radius;
    const r = Math.hypot(dx, dy);
    if (r > 1) continue;
    const z = Math.sqrt(1 - r * r);
    const light = -0.46 * dx - 0.86 * dy;
    // Rounded rim, lower bounce light and broad softbox above the face.
    let value = light * (0.18 + 0.27 * r ** 4) - 0.15 * r ** 6;
    value += 0.29 * gauss((r - 0.955) / 0.034) * Math.max(0, light);
    value += 0.27 * gauss((r - 0.83) / 0.09) * Math.max(0, dy + 0.32 * dx);
    value += 0.12 * gauss((dy + 0.72) / 0.16) * z;
    // Curved specular reflections taper before reaching the stretchable seam.
    const angle = Math.atan2(-dy, -dx);
    value += 0.87 * gauss((r - 0.78) / 0.066) * gauss((angle - 0.94) / 0.39) * Math.min(1, Math.abs(dx) * 9);
    value += 0.74 * gauss((dx + 0.76) / 0.07) * gauss((dy + 0.19) / 0.106);
    value += 0.54 * gauss((r - 0.88) / 0.048) * gauss((angle - 2.67) / 0.26);
    const i = y * (1 + width * 4) + 1 + 4 * x;
    pixels.fill(value > 0 ? 255 : 0, i, i + 3);
    pixels[i + 3] = Math.round(Math.min(1, Math.abs(value)) * 255);
  }
}
function int(n) {
  const data = Buffer.alloc(4);
  data.writeUInt32BE(n);
  return data;
}
function chunk(type, bytes) {
  const block = Buffer.concat([Buffer.from(type), bytes]);
  return Buffer.concat([int(bytes.length), block, int(crc32(block))]);
}
writeFileSync(
  new URL('../assets/plastic.png', import.meta.url),
  Buffer.concat([
    Buffer.from('89504e470d0a1a0a', 'hex'),
    chunk('IHDR', Buffer.concat([int(width), int(height), Buffer.from([8, 6, 0, 0, 0])])),
    chunk('IDAT', deflateSync(pixels)),
    chunk('IEND', Buffer.alloc(0)),
  ]),
);
