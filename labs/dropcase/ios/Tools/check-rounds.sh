#!/bin/bash
# Offline release check. Run on macOS with Swift and Node, without a simulator.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/dropcase-rounds.XXXXXX")
trap 'rm -rf "$work"' EXIT

# Compile the shipping models, including the Foundation-only portion of the
# rankings screen. Bundle.main resolves resources beside this CLI executable.
cp ios/Resources/{words,starters}.txt assets/ranking.json "$work/"
echo 'import Foundation' > "$work/RankingsConfig.swift"
sed -n '/^struct RankingsConfig:/,/^}/p' ios/Sources/Rankings.swift >> "$work/RankingsConfig.swift"
cat > "$work/main.swift" <<'SWIFT'
import Foundation

let config = RankingsConfig.shared!
let lexicon = try Lexicon.bundled()

// Exercise a complete first clear with the real clock, including any optional
// extension window. The visible score and haptic cue must land together.
func checkTiming(hz: Float, reduced: Bool) {
    let play = Play(lexicon: lexicon)
    play.reduced = reduced
    var hits = 0
    play.onScoreHit = { hits += 1 }
    func advance(until done: () -> Bool) {
        let timeout = play.time + 5
        while !done() {
            precondition(play.time < timeout, "Timed out waiting for gameplay transition")
            play.advance(1 / hz)
        }
    }
    for column in 0..<3 {
        advance { play.canPlay }
        let faces = play.run.active!.faces
        precondition(Set(faces).count == 4)
        for _ in 0..<4 { play.input(.flip) }
        precondition(play.run.active!.faces == faces)
        for _ in 0..<column { play.input(.right) }
        play.input(.drop)
    }
    advance { play.run.score > 0 }
    let points = play.run.score
    precondition(play.run.found.count == 1 && play.run.board.allSatisfy { $0 == nil })
    if !reduced {
        let start = play.time
        precondition(play.displayScore == 0 && hits == 0)
        play.paused = true
        play.advance(1)
        precondition(play.time == start)
        play.paused = false
        advance { hits > 0 }
        precondition(abs(play.time - start - ScoreTransfer.duration) <= 1 / hz + 0.0001)
        precondition(play.scoreBounce(digit: 0).squash > 0)
    }
    precondition(hits == 1 && play.displayScore == points)
}
for hz: Float in [30, 60, 120] {
    checkTiming(hz: hz, reduced: false)
    checkTiming(hz: hz, reduced: true)
}

// Solve every Daily from an empty board. Leave a gap for four-letter answers
// so a three-letter prefix never clears first. Then end each round legally.
precondition(!config.words.isEmpty)
for day in config.words.indices {
    var run = Round(lexicon: lexicon, challenge: true, day: day)
    let word = Array(run.target)
    let columns = word.count == 3 ? [0,1,2] : [0,3,1,2]
    for column in columns {
        precondition(run.ready.words.isEmpty, "Early clear on day \(day)")
        for _ in 0..<4 where run.active!.letter != word[column] { run.flip(1) }
        precondition(run.active!.letter == word[column], "Missing face on day \(day)")
        while run.active!.column != column {
            precondition(run.move(run.active!.column > column ? -1 : 1))
        }
        run.lock()
        if run.ready.words.isEmpty { run.spawn() }
    }
    let receipt = run.clear(chain: 1)
    precondition(receipt.daily && receipt.total == 5000 + 2 * Round.points[word.count])
    while !run.full {
        precondition(run.moves.count < 12000)
        run.spawn()
        run.lock()
        var chain = 1
        while !run.ready.words.isEmpty {
            _ = run.clear(chain: chain)
            chain += 1
        }
    }
    print(day, run.score, run.found.count, run.moves)
}
SWIFT
xcrun swiftc -O -module-cache-path "$work/modules" ios/Sources/{Rules,Play}.swift \
    "$work/RankingsConfig.swift" "$work/main.swift" -o "$work/check"
"$work/check" > "$work/rounds"

node --input-type=module - "$work/rounds" <<'JS'
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {gunzipSync} from 'node:zlib';
import {replay} from './supabase/functions/rankings/replay.mjs';
import packed from './supabase/functions/rankings/words.mjs';
const config = JSON.parse(readFileSync('supabase/functions/rankings/ranking.json'));
const client = JSON.parse(readFileSync('assets/ranking.json'));
for (const key of ['words','clues','openings','deck']) assert.deepEqual(config[key], client[key], key);
const words = new Set(gunzipSync(Buffer.from(packed, 'base64')).toString().trim().split(/\s+/));
assert.deepEqual(words, new Set(readFileSync('ios/Resources/words.txt','utf8').trim().split(/\s+/)));
const runs = readFileSync(process.argv[2],'utf8').trim().split('\n');
assert.equal(runs.length, config.words.length);
for (const line of runs) {
    const [date, score, count, moves] = line.split(' ');
    const day = Number(date);
    const result = replay(moves, words, config.words[day], {config, day});
    assert.deepEqual(result, {score: Number(score), words: Number(count), daily: true}, 'Day ' + day);
}
console.log('Score timing passed at 30/60/120 Hz with and without reduced motion.');
console.log(runs.length + ' native daily rounds matched local server replay.');
JS
