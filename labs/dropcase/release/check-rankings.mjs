// Local smoke test for the Edge Function. Run node supabase/prepare.mjs first.
// Node 24+ strips TS annotations. The mock role key and database stay offline.
import assert from 'node:assert/strict';
import config from '../assets/ranking.json' with {type:'json'};
import {randomUUID} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {gunzipSync} from 'node:zlib';
import legacyWords from '../supabase/functions/rankings/words.mjs';
import restrictedWords from '../supabase/functions/rankings/restricted-words.mjs';

const replayWords = new Set(gunzipSync(Buffer.from(legacyWords, 'base64')).toString().trim().split(/\s+/));
for (const word of restrictedWords) assert(replayWords.delete(word), 'Restricted word absent from legacy replay');
const clientWords = new Set(readFileSync(new URL('../assets/words.txt', import.meta.url), 'utf8').trim().split(/\s+/));
assert.deepEqual(replayWords, clientWords);
for (const word of ['COCAINE', 'SUICIDE']) assert(!clientWords.has(word));
let handler;
globalThis.Deno = { serve: fn => {handler=fn}, env: {get: () => 'mock'} };
let calls=[];
globalThis.fetch = async (url, init) => {
  assert(url.startsWith('mock/rest/v1/rpc/'));
  const args = JSON.parse(init.body);
  calls.push({url,args});
  if(url.endsWith('_delete_scores')) return Response.json([]);
  return Response.json([{tag:args.p_tag || 'CUSTOM',score:args.p_score || 10,mine:true,rank:1,words:1,daily:false}]);
};
await import('../supabase/functions/rankings/index.ts');
const request = body => handler(new Request('https://example.invalid/', {
  method:'POST',headers:{apikey:config.key},body:JSON.stringify(body)
}));
const guest = randomUUID(), day = Math.floor(Date.now()/86400000);
const valid={guest,day,tag:'CUSTOM',round:randomUUID(),moves:'0C1A2T!'+'0X'.repeat(10),
  score:config.words[day%config.words.length]==='CAT'?5200:5100};
assert.equal((await request({deleteScores:true})).status,401);
assert.equal((await request({...valid,deleteScores:true})).status,400);
assert.equal((await request({...valid,score:1})).status,422);
assert.equal(calls.length,0);
const post=await request(valid);
assert.equal(post.status,200);
const [row]=await post.json();
assert.match(row.tag,/^[A-Z]{5,9}[0-9]{3}$/);
assert.deepEqual(Object.keys(row).sort(),['mine','rank','score','tag']);
const [retry]=await (await request({...valid,tag:'OTHER'})).json();
assert.deepEqual(row,retry);
assert.equal((await request({...valid,wordSet:2})).status,200);
assert.equal((await (await request({guest})).json())[0].tag,'PLAYER');
const id=calls[0].args.p_player;
const deletion=await request({guest,deleteScores:true,player:'someone else'});
assert.equal(deletion.headers.get('X-Dropcase-Deleted'),'1');
assert.deepEqual(await deletion.json(),[]);
assert.deepEqual(calls.at(-1),{url:'mock/rest/v1/rpc/lettrix_delete_scores',args:{p_player:id}});
console.log('Passed replay, aliases, legacy filtering, response fields and identity-scoped deletion.');
