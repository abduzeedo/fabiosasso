// Board rows are read from the top down. Tiles retain their identity through gravity.
export const WIDTH = 6,
  HEIGHT = 10;
export const POINTS = [0, 0, 0, 100, 250, 500, 1000, 2000, 4000, 8000, 16000];
export const MAX_LEVEL = 12;
export const index = (x, y) => y * WIDTH + x;
export const column = (i) => i % WIDTH;
export const row = (i) => Math.floor(i / WIDTH);
export const levelFor = (words) => Math.min(MAX_LEVEL, 1 + Math.floor(words / 5));
export const fallTime = (level) => Math.max(295, 1020 * Math.pow(0.89, level - 1));
const lanes = [
  ...Array.from({ length: HEIGHT }, (_, y) => Array.from({ length: WIDTH }, (_, x) => index(x, y))),
  ...Array.from({ length: WIDTH }, (_, x) => Array.from({ length: HEIGHT }, (_, y) => index(x, y))),
];

export function readCase(lines) {
  return [...lines.join('')].map((letter, i) => (letter === '.' ? null : { letter, id: i }));
}

// A letter can score once per axis. Choose the highest-value nonoverlapping
// reading, so START supersedes STAR, ART and TART but adjacent words still work.
export function matches(board, dictionary) {
  const words = [];
  for (const [axis, lane] of lanes.entries()) {
    const best = [{ points: 0, words: [] }];
    for (let end = 1; end <= lane.length; end++) {
      let pick = best[end - 1],
        text = '';
      for (let j = end - 1; j >= 0; j--) {
        const tile = board[lane[j]];
        if (!tile) break;
        text = tile.letter + text;
        if (text.length < 3 || !dictionary.has(text)) continue;
        const points = best[j].points + POINTS[text.length];
        if (points <= pick.points) continue;
        const word = { text, cells: lane.slice(j, end), vertical: axis >= HEIGHT };
        pick = { points, words: [...best[j].words, word] };
      }
      best.push(pick);
    }
    words.push(...best.at(-1).words);
  }
  const cells = new Map();
  for (const word of words)
    for (const i of word.cells) {
      cells.set(i, (cells.get(i) || 0) | (word.vertical ? 2 : 1));
    }
  let points = 0;
  for (const word of words) {
    word.cross = word.cells.some((i) => cells.get(i) === 3);
    word.points = POINTS[word.text.length] * (word.cross ? 2 : 1);
    points += word.points;
  }
  return { words, cells, points };
}

export function collapse(board, cells) {
  const next = Array(WIDTH * HEIGHT).fill(null);
  for (let x = 0; x < WIDTH; x++) {
    let dest = index(x, HEIGHT - 1);
    for (let i = dest; i >= 0; i -= WIDTH) {
      if (!board[i] || cells.has(i)) continue;
      next[dest] = board[i];
      dest -= WIDTH;
    }
  }
  return next;
}

export function landing(board, x) {
  for (let y = 0; y < HEIGHT; y++) if (board[index(x, y)]) return y - 1;
  return HEIGHT - 1;
}

// The front faces of the two queued blocks never change. If several pieces
// failed to make a word, offer a useful alternate letter where the board allows it.
function rescueFace(board, dictionary, faces, random) {
  const possible = new Set();
  const test = board.slice();
  for (let x = 0; x < WIDTH; x++) {
    const spot = index(x, landing(board, x));
    if (spot < 0) continue;
    for (const letter of 'ETAOINSHRDLCUMWFGYPBVKJXQZ') {
      if (possible.has(letter)) continue;
      test[spot] = { letter };
      if (!matches(test, dictionary).points) continue;
      if (faces.includes(letter)) return faces;
      possible.add(letter);
    }
    test[spot] = null;
  }
  if (!possible.size) return faces;
  return faces.slice(0, -1) + Array.from(possible)[Math.floor(random() * possible.size)];
}

const vowels = 'AAAEEEEEIIIOOOUU';
const consonants = 'BBCCDDFGGHHJKLLLMMNNNNPQRRRRSSSSTTTTTVWWXYYZ';
const pool = vowels + consonants;
const pick = (letters, random) => letters[Math.floor(random() * letters.length)];

// Draw the preview letter from a shuffled bag. Deal three more distinct
// choices, with a vowel and a consonant guaranteed somewhere in the cycle.
// Flipping only rotates these choices, so it cannot change the queue.
export function dispenser(random = Math.random) {
  const bag = [];
  function draw() {
    if (!bag.length) {
      bag.push(...'AAABCDEEEEFGHIIIJKLLMNNNOOOPRRRSSSTTTTUUW', pick('QXVYZ', random));
      for (let i = bag.length - 1; i > 0; i--) {
        const j = Math.floor(random() * (i + 1));
        [bag[i], bag[j]] = [bag[j], bag[i]];
      }
    }
    return bag.pop();
  }
  return () => {
    const first = draw();
    let faces = first + pick(vowels.includes(first) ? consonants : vowels, random);
    while (faces.length < 4)
      faces += pick(
        [...pool].filter((l) => !faces.includes(l)),
        random,
      );
    return faces;
  };
}

// With an empty board, the earliest possible word takes three drops.
// Deal three familiar words across the first three pieces. Their letters
// must differ in each position so that every flip is a real choice.
const starters = `
ACE ACT AGE AID AIM AIR ANT APE ARC ARM ART ASH ASK AXE BAG BAN BAR BAT BAY BED BEE BIG BIN BIT BOW
BOX BUG BUS BUY CAB CAN CAP CAR CAT COW CRY CUB CUP CUT DAY DEN DEW DIG DIP DOG DOT DRY EAR EAT EEL
EGG ELF ELK ELM EMU END EYE FAN FAR FIG FIN FIT FIX FLY FOG FOX FUN FUR GAP GAS GEM GET GUM GYM HAM
HAT HAY HEN HIP HIT HOP HOT HUG HUT ICE ICY INK ION IVY JAM JAR JET JOB JOG JOY KEY KID KIT KOI LAB
LAP LAW LEG LID LIP LOG LOT LOW MAN MAP MAT MIX MOP MUD MUG NAP NET NEW NOD NUT OAK OAR OAT OIL OLD
ONE ORB OUT OWL OWN PAD PAN PAT PAW PEA PEN PET PIE PIG PIN POT POP PUP RAG RAT RAY RED RIB RIM RIP
ROW RUB RUG RUN SEA SEE SET SEW SIT SIX SKI SKY SON SUN TAG TAN TAP TEA TEN TIE TIN TIP TOE TOP TOY
TRY TUB TWO URN USE VAN VAT VET VOW WAY WEB WET WIN WIT WOW YAK YAM YUM ZIP ZOO
`
  .trim()
  .split(/\s+/);

function opening(dictionary, draw, random) {
  let options = starters.filter((word) => dictionary.has(word));
  const pieces = ['', '', ''];
  for (let i = 0; i < 3; i++) {
    if (!options.length) return [draw(), draw(), draw()];
    const word = pick(options, random);
    for (let j = 0; j < pieces.length; j++) pieces[j] += word[j];
    options = options.filter((candidate) => pieces.every((letters, j) => !letters.includes(candidate[j])));
  }
  return pieces.map((letters) => {
    const choices = !/[AEIOU]/.test(letters) ? vowels : /^[AEIOU]+$/.test(letters) ? consonants : pool;
    return (
      letters +
      pick(
        [...choices].filter((l) => !letters.includes(l)),
        random,
      )
    );
  });
}

// Index by deal number, never by board state, flip count or elapsed time.
export function dailyHand(config, day, turn) {
  const start = config.openings[day % config.words.length];
  return start[turn] ?? config.deck[(day * 37 + turn - start.length) % config.deck.length];
}

export class Run {
  constructor(dictionary, random = Math.random, challenge = null) {
    this.dictionary = dictionary;
    this.random = random;
    this.challenge = Boolean(challenge);
    let turn = 0;
    this.draw = challenge ? () => dailyHand(challenge.config,challenge.day,turn++) : dispenser(random);
    this.board = Array(WIDTH * HEIGHT).fill(null);
    this.score = 0;
    this.count = 0;
    this.dryDrops = 0;
    this.history = [];
    this.moves = '';
    this.hit = false;
    this.serial = this.board.length;
    this.queue = challenge ? Array.from({length:3},this.draw) : opening(dictionary, this.draw, random);
    this.scan();
    this.spawn();
  }

  get level() {
    return levelFor(this.count);
  }
  get full() {
    return this.board.slice(0, WIDTH).some(Boolean);
  }
  get floor() {
    return landing(this.board, this.active.x);
  }
  scan() {
    this.ready = matches(this.board, this.dictionary);
  }

  spawn(x = 2) {
    if (this.full) return;
    let faces = this.queue.shift();
    this.queue.push(this.draw());
    if (!this.challenge && this.dryDrops >= (this.level < 4 ? 3 : 5)) {
      faces = rescueFace(this.board, this.dictionary, faces, this.random);
      this.dryDrops = 0;
    }
    this.active = { id: this.serial++, x, y: 0, letter: faces[0], alternatives: faces.slice(1), speed: 0 };
  }

  move(dx) {
    const p = this.active,
      x = p.x + dx;
    if (x < 0 || x >= WIDTH) return false;
    const floor = landing(this.board, x);
    // The glyphs leave a narrow gap inside each cell. Let the piece slide
    // onto a nearby ledge while it still fits, including in the top row.
    if (p.y > floor + 0.11) return false;
    p.y = Math.min(p.y, floor);
    p.x = x;
    return true;
  }

  flip(direction = 1) {
    const p = this.active;
    const faces = p.letter + p.alternatives;
    const rotated = faces.slice(direction) + faces.slice(0, direction);
    p.letter = rotated[0];
    p.alternatives = rotated.slice(1);
  }

  lock() {
    const { id, x, letter } = this.active;
    const y = this.floor;
    this.moves += String(x) + letter;
    this.board[index(x, y)] = { id, letter };
    this.active = null;
    this.scan();
    this.dryDrops = this.ready.points ? 0 : this.dryDrops + 1;
    return { id, x, y };
  }

  // Offer a short extension only when the next block can actually add
  // letters to a scored word or cross it. A separate word doesn't qualify.
  canExtend() {
    if (!this.ready.points || this.full) return false;
    const trial = this.board.slice();
    for (let x = 0; x < WIDTH; x++) {
      const spot = index(x, landing(this.board, x));
      for (const letter of this.queue[0]) {
        trial[spot] = { letter };
        const check = matches(trial, this.dictionary);
        if (
          check.points > this.ready.points &&
          check.words.some(
            (word) => word.cells.includes(spot) && word.cells.some((i) => this.ready.cells.has(i)),
          )
        )
          return true;
      }
      trial[spot] = null;
    }
    return false;
  }

  // Resolve one wave. Shared letters are removed only once.
  clear(chain = 1) {
    if (!this.ready.points) return null;
    const { words, cells, points } = this.ready;
    this.board = collapse(this.board, cells);
    const bonus = this.board.some(Boolean) ? 0 : 5000;
    this.moves += '!';
    const daily = !this.hit && words.find(w => w.text === this.target);
    if (daily) this.hit = true;
    const total = (points + (daily ? daily.points : 0)) * chain + bonus;
    this.score += total;
    this.count += words.length;
    this.history.unshift(
      ...words.map((w, i) => ({
        text: w.text,
        points: w.points * chain * (w === daily ? 2 : 1),
        cross: w.cross,
        chain,
        // A crossing or multi-word clear still earns just one board bonus.
        bonus: i === 0 ? bonus : 0,
      })),
    );
    this.scan();
    return { words, cells, chain, bonus, total, daily: Boolean(daily) };
  }
}
