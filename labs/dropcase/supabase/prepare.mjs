import { copyFileSync } from 'node:fs';

const game = new URL('../', import.meta.url);
const dest = new URL('./functions/rankings/', import.meta.url);
for (const file of ['rules.mjs','replay.mjs','assets/ranking.json']) {
  copyFileSync(new URL(file,game), new URL(file.split('/').pop(),dest));
}
// The original packed dictionary is retained for replaying already released clients.
// Word set 2 derives from it using restricted-words.mjs. Do not overwrite words.mjs.
