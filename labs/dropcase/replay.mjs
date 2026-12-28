import {matches,collapse,landing,index,dailyHand} from './rules.mjs';

// Digits are columns, letters are the chosen faces, ! resolves a wave.
export function replay(moves, dictionary, target, challenge = null) {
  let turn = 0;
  let board = Array(60).fill(null), wave, chain = 1, words = 0, score = 0, daily = false, extending = false;
  if (typeof moves !== 'string' || moves.length > 12000) return null;
  for (let i = 0; i < moves.length; i++) {
    if (moves[i] === '!') {
      if (!wave?.points) return null;
      const hit = !daily && wave.words.find(w => w.text === target);
      score += (wave.points + (hit ? hit.points : 0)) * chain++;
      daily ||= Boolean(hit);
      words += wave.words.length;
      board = collapse(board, wave.cells);
      if (!board.some(Boolean)) score += 5000;
      extending = false;
    } else {
      if (!/^[0-5]$/.test(moves[i]) || board.slice(0,6).some(Boolean)) return null;
      if (wave?.points) {
        if (extending || chain > 1) return null;
        extending = true;
      }
      const x = Number(moves[i]), letter = moves[++i];
      if (!letter || !/^[A-Z]$/.test(letter)) return null;
      if (challenge && !dailyHand(challenge.config,challenge.day,turn++).includes(letter)) return null;
      board[index(x,landing(board,x))] = {letter};
      chain = 1;
    }
    wave = matches(board,dictionary);
  }
  return score && !wave.points && board.slice(0,6).some(Boolean) ? {score,words,daily} : null;
}
