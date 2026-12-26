import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { Run } from '../rules.mjs';
import { replay } from '../replay.mjs';

const read = file => readFileSync(new URL('../assets/' + file,import.meta.url),'utf8');
const words = new Set(read('words.txt').trim().split(/\s+/));
const targets = JSON.parse(read('ranking.json')).words;

test('all daily targets exist in the playable dictionary', () => {
  assert.equal(new Set(targets).size, targets.length);
  for (const word of targets) assert.ok(words.has(word),word);
});

test('game and server double only the first matching word, excluding board bonus', () => {
  const run = new Run(words);
  run.target = 'CAT';
  function drop(letter,x) {
    run.active = { letter,x,id:run.moves.length };
    run.lock();
  }
  for (const expected of [5200,5100]) {
    [...run.target].forEach(drop);
    assert.equal(run.clear().total,expected);
  }
  for (let i=0;i<10;i++) drop('X',0);
  assert.deepEqual(replay(run.moves,words,run.target), {score:run.score,words:2,daily:true});
  assert.equal(replay(run.moves,words,'DOG').score,10200);
});

test('reject malformed, premature, unfinished or overfilled rounds', () => {
  const round = '0C1A2T!' + '0X'.repeat(10);
  for (const bad of [null, '', '6X'+round, '!'+round, round.slice(0,-2), round+'1A', round+'!', round.replace('!','')])
    assert.equal(replay(bad,words,'CAT'),null);
});

import {dailyHand} from '../rules.mjs';
const config = JSON.parse(read('ranking.json'));

test('every clue has a playable solution from an empty board before a premature clear', () => {
  for (const [day,target] of targets.entries()) {
    assert.ok(config.clues[target] && !config.clues[target].toUpperCase().split(/\W+/).includes(target),target);
    const game = new Run(words,Math.random,{day,config});
    game.target = target;
    const columns = target.length === 4 ? [0,3,1,2] : [0,1,2];
    for (const x of columns) {
      assert.equal(game.ready.points,0,target);
      const letter = target[x];
      for (let i=0;i<4 && game.active.letter!==letter;i++) game.flip();
      assert.equal(game.active.letter,letter,target);
      game.active.x = x;
      game.lock();
      game.spawn();
    }
    assert.equal(game.clear().daily,true,target);
    assert.equal(game.score, target.length===4 ? 5500 : 5200);
  }
});

test('every hand has four choices and a mix of vowels and consonants',()=>{
  for (const hand of [...config.openings.flat(),...config.deck]) {
    assert.equal(hand.length,4);
    assert.equal(new Set(hand).size,4);
    assert.match(hand,/[AEIOU]/);
    assert.match(hand,/[^AEIOU]/);
  }
});

test('daily stream ignores board, dry spell and random generator, including at deck wrap',()=>{
  const day = 20813;
  const run = new Run(words,()=>0.75,{day,config});
  assert.deepEqual([run.active.letter+run.active.alternatives,...run.queue],['ODTA','AMRN','REPM','USNT']);
  for(let i=0;i<1100;i++){
    const hand = run.active.letter+run.active.alternatives;
    assert.equal(hand,dailyHand(config,day,i));
    assert.equal(run.queue[0],dailyHand(config,day,i+1));
    run.dryDrops=10;
    run.flip();
    run.spawn();
  }
  assert.notEqual(dailyHand(config,day,5),dailyHand(config,day+1,5));
});

test('daily replay rejects a substituted face even if classic replay scores the same',()=>{
  const challenge = {day:20813,config};
  let moves = '0D3M1R2U!';
  for(let i=4;i<14;i++) moves += '0'+dailyHand(config,20813,i)[0];
  assert.equal(replay(moves,new Set(['DRUM']),'DRUM',challenge).score,5500);
  const forged = moves.slice(0,-1) + [...'ABCDE'].find(c=>!dailyHand(config,20813,13).includes(c));
  assert.equal(replay(forged,new Set(['DRUM']),'DRUM').score,5500);
  assert.equal(replay(forged,new Set(['DRUM']),'DRUM',challenge),null);
});
