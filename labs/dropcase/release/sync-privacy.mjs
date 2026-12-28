// The two native apps bundle this plain-text version for offline reading.
import {readFileSync, writeFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const html = readFileSync(new URL('privacy.html',import.meta.url),'utf8');
const sections = [...html.matchAll(/<(h1|h2|small|p|li)>(.*?)<\/\1>/gs)].map(([,tag,body])=>{
  const text = body.replace(/<a href="(https:[^"]+)">([^<]+)<\/a>/g,'$2 ($1)')
    .replace(/<\/?(?:strong|time|a)\b[^>]*>/g,'').replaceAll('&amp;', '&').trim();
  assert(!/[<>]/.test(text), 'Review new markup in privacy.html');
  return tag==='li' ? '• '+text : text;
});
const policy=sections.join('\n\n')+'\n';
for(const term of ['hello@steale.co','Steale LLC','Delete scores','Supabase','Your privacy choices']) assert(policy.includes(term));
const target=new URL('../ios/Resources/dropcase-privacy.txt',import.meta.url);
if(process.argv.includes('--check')) assert.equal(readFileSync(target,'utf8'),policy);
else writeFileSync(target,policy);
