// Build the shared deck once. Runtime clients only index into these arrays.
import {readFileSync,writeFileSync} from 'node:fs';
const file = new URL('../assets/ranking.json',import.meta.url);
const config = JSON.parse(readFileSync(file));
config.clues = {
  CAT:'A pet that purrs and meows', SUN:'The star nearest Earth', RAIN:'Water drops falling from clouds',
  LEAF:'A flat green part of a plant', SKY:'The space above us where clouds form', MOON:'Earth’s natural satellite',
  JAM:'Fruit cooked into a sweet spread', POP:'The sound of a bursting balloon', BIRD:'An animal with feathers and a beak',
  STAR:'A ball of hot gas that shines in space', MAP:'A drawing of a place seen from above', TIDE:'The rise and fall of the sea',
  FOX:'A wild canine with a bushy tail', JUMP:'To push off the ground into the air', KEY:'A tool that opens a lock',
  MINT:'A cool herb used in toothpaste', SEA:'A large body of salt water', LAMP:'A light you might keep by your bed',
  HAT:'A covering worn on the head', WAVE:'A moving ridge of water', GEM:'A precious stone',
  FISH:'An animal with fins and gills', PEN:'A tool for writing with ink', DRUM:'An instrument you beat with sticks',
  BEE:'A buzzing insect that makes honey', SNOW:'Frozen flakes falling from clouds', PIE:'A baked dish with a pastry crust',
  LION:'A big cat whose males grow manes', INK:'Colored liquid used in a pen', ROSE:'A fragrant flower with thorny stems',
  OWL:'A bird of prey that hoots', WIND:'Air moving outdoors', TEA:'A drink made by steeping leaves',
  GOLD:'A precious yellow metal', BOX:'A container with flat sides', PLAY:'To take part in a game',
  ICE:'Water frozen solid', BOOK:'A set of pages bound together', FUN:'Enjoyment or amusement',
  TREE:'A tall plant with a woody trunk', CUP:'A small drinking vessel with a handle', NOTE:'A short written message',
  RED:'The color of a ripe tomato', BOAT:'A small vessel for travel on water', ANT:'A tiny insect that lives in a colony',
  BLUE:'The color of a clear daytime sky', NUT:'An edible seed in a hard shell', DUST:'Fine particles that settle on shelves',
  ZIP:'To fasten with interlocking teeth', MILK:'A white drink produced by cows', RUG:'A small carpet',
  GLOW:'To shine with a soft light', DOG:'A pet that barks', ROCK:'A solid mass of minerals',
  EGG:'A shell enclosing a yolk and white', FIRE:'Flames that give off heat and light', AIR:'The mixture of gases we breathe',
  LIME:'A small green citrus fruit', HOP:'To spring on one foot', SALT:'White crystals used to season food',
  BUS:'A large vehicle for many passengers', CAKE:'A baked treat for birthdays', BUG:'A small insect or a software error',
  BEAR:'A large mammal with shaggy fur', DAY:'A period of twenty-four hours', RING:'A band worn on a finger',
  ART:'Creative work such as painting', DICE:'Numbered cubes rolled in games', WEB:'A net spun by a spider',
  PLUM:'A purple fruit with a single pit'
};
let state = 7349;
function pick(s) {
  state = (Math.imul(state,1664525) + 1013904223) >>> 0;
  return s[Math.floor(state / 4294967296 * s.length)];
}
const vowels = 'AAAEEEEEIIIOOOUU', consonants = 'BBCCDDFGGHHJKLLLMMNNNNPQRRRRSSSSTTTTTVWWXYYZ';
function hand(required = '') {
  const letters = new Set(required);
  for (const pool of [vowels,consonants]) {
    if (![...letters].some(c=>pool.includes(c))) letters.add(pick(pool));
  }
  while (letters.size < 4) letters.add(pick(vowels + consonants));
  let faces = '';
  while (letters.size) {
    const c = pick([...letters]);
    faces += c;
    letters.delete(c);
  }
  return faces;
}
const starters = readFileSync(new URL('../ios/Resources/starters.txt',import.meta.url),'utf8').trim().split(/\s+/);
config.openings = config.words.map(word => {
  // Leave a gap until drop four to avoid auto-clearing a three-letter prefix.
  const path = word.length === 3 ? word : word[0]+word[3]+word[1]+word[2];
  const easy = pick(starters.filter(w=>w!==word));
  const other = pick(starters.filter(w=>w!==word && [...w].every((c,i)=>c!==easy[i] || c===path[i])));
  return [...path].map((c,i)=>hand(c+(easy[i]||'')+(other[i]||'')));
});
config.deck = Array.from({length:1024},()=>hand());
writeFileSync(file,JSON.stringify(config,null,2)+'\n');
