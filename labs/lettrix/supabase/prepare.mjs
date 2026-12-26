import { copyFileSync, readFileSync, writeFileSync } from 'node:fs';
import { gzipSync } from 'node:zlib';

const game = new URL('../', import.meta.url);
const dest = new URL('./functions/rankings/', import.meta.url);
for (const file of ['rules.mjs','replay.mjs','assets/ranking.json']) {
  copyFileSync(new URL(file,game), new URL(file.split('/').pop(),dest));
}
const packed = gzipSync(readFileSync(new URL('assets/words.txt',game))).toString('base64');
writeFileSync(new URL('words.mjs',dest), "export default '" + packed + "';\n");
