import { replay } from './replay.mjs';
import config from './ranking.json' with { type: 'json' };
import packed from './words.mjs';
import { X509Certificate, verify, createHash } from 'node:crypto';
import { Buffer } from 'node:buffer';

const headers = {'Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'apikey,content-type',
  'Access-Control-Allow-Methods':'POST, OPTIONS','Cache-Control':'no-store'};
const reply = (data:unknown,status=200) => Response.json(data,{status,headers});
const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;
const stream = new Response(Buffer.from(packed,'base64')).body!.pipeThrough(new DecompressionStream('gzip'));
const dictionary = new Response(stream).text().then(text=>new Set(text.trim().split(/\s+/)));

async function identity(body) {
  const auth = body.auth;
  if (!auth && uuid.test(body.guest)) return 'guest:'+body.guest;
  if (auth?.provider === 'apple') {
    const url = new URL(auth.url);
    if (url.origin !== 'https://static.gc.apple.com' || !url.pathname.startsWith('/public-key/') ||
        Math.abs(Date.now()-Number(auth.time))>300000) return;
    const response = await fetch(url,{redirect:'error'});
    if (!response.ok) return;
    const cert = new X509Certificate(await response.arrayBuffer().then(b=>Buffer.from(b)));
    if (Date.now()>Date.parse(cert.validTo) || Date.now()<Date.parse(cert.validFrom)) return;
    const timestamp = Buffer.alloc(8);
    timestamp.writeBigUInt64BE(BigInt(auth.time));
    const payload = Buffer.concat([Buffer.from(auth.id),Buffer.from('com.fabiosasso.lettrix'),timestamp,Buffer.from(auth.salt,'base64')]);
    if (verify('sha256',payload,cert.publicKey,Buffer.from(auth.signature,'base64'))) return 'apple:'+auth.id;
  }
  if (auth?.provider === 'google') {
    const client_id = Deno.env.get('PLAY_CLIENT_ID'), client_secret = Deno.env.get('PLAY_CLIENT_SECRET');
    if (!client_id || !client_secret) return;
    const token = await fetch('https://oauth2.googleapis.com/token',{method:'POST',
      body:new URLSearchParams({code:auth.code,client_id,client_secret,grant_type:'authorization_code',redirect_uri:''})});
    if (!token.ok) return;
    const {access_token} = await token.json();
    const me = await fetch('https://games.googleapis.com/games/v1/players/me',{headers:{Authorization:'Bearer '+access_token}});
    if (me.ok) { const {playerId}=await me.json(); if (playerId) return 'google:'+playerId; }
  }
}

Deno.serve(async req=>{
  if (req.method==='OPTIONS') return new Response(null,{headers});
  if (req.method!=='POST' || req.headers.get('apikey')!==config.key) return reply({error:'Unauthorized'},401);
  try {
    const raw=await req.text();
    if (raw.length>16000) return reply({error:'Too large'},413);
    const body=JSON.parse(raw);
    const id=await identity(body);
    if (!id) return reply({error:'Sign in again'},401);
    const challenge = body.challenge === true;
    const rpc = challenge ? 'lettrix_daily_rankings' : 'lettrix_rankings';
    const args:Record<string,unknown>={p_player:createHash('sha256').update(id).digest('hex')};
    if (!challenge) args.p_today = body.today === true;
    if (body.round!=null) {
      const day=Math.floor(Date.now()/86400000);
      if (!uuid.test(body.round) || typeof body.tag!=='string' || !/^[A-Z0-9_]{1,12}$/.test(body.tag)
        || ![day,day-1].includes(body.day)) return reply({error:'Check tag or date'},400);
      const result = replay(body.moves,await dictionary,config.words[body.day%config.words.length],
        challenge ? {config,day:body.day} : null);
      if (!result || result.score!==body.score) return reply({error:'Round did not match'},422);
      Object.assign(args,{p_round:body.round,p_tag:body.tag,p_score:result.score,p_words:result.words,
        p_daily:result.daily,p_day:new Date(body.day*86400000).toISOString().slice(0,10)});
    }
    const key=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
    const res=await fetch(Deno.env.get('SUPABASE_URL')+'/rest/v1/rpc/'+rpc,{
      method:'POST',headers:{apikey:key,Authorization:'Bearer '+key,'Content-Type':'application/json'},body:JSON.stringify(args)});
    if(!res.ok) return reply({error:'Rankings unavailable'},503);
    return reply(await res.json());
  } catch {return reply({error:'Invalid request'},400)}
});
