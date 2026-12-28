import { rankings, newID } from './rankings.mjs';
import { posters } from './posters.mjs';
import { Run, WIDTH, HEIGHT, POINTS, column, row, index, matches } from './rules.mjs';
import { createRenderer } from './type.mjs?v=9';
import { drift } from './physics.mjs';
import { Motion } from './motion.mjs';
import { Readouts, SCORE_FLIGHT_MS } from './readouts.mjs';
import { Sound } from './sound.mjs';
import { swipeAction } from './gestures.mjs';
import { definitions, WordBook } from './journal.mjs';

const $ = (selector) => document.querySelector(selector);
const key = (action) => $('[data-action="' + action + '"]');
const storage = {
  get(k) {
    try {
      // Read pre-rename progress and guest identity on the first visit.
      const value = localStorage.getItem('dropcase.' + k);
      if (value !== null) return value;
      const previous = localStorage.getItem('lettrix.' + k);
      if (previous !== null) storage.set(k, previous);
      return previous;
    } catch {
      return null;
    }
  },
  set(k, v) {
    try {
      localStorage.setItem('dropcase.' + k, v);
    } catch {
      /* private browsing */
    }
  },
};
const book = new WordBook(storage);
const sound = new Sound(storage.get('mute') === 'yes', storage.get('noHaptics') !== 'yes');
const well = $('#well'),
  modal = $('#overlay'),
  status = $('#status');
const number = (n) => n.toLocaleString('en-US');
const reduce = matchMedia('(prefers-reduced-motion: reduce)');
let rankingConfig,
  guide,
  dictionary,
  motion,
  run,
  mode,
  best = Number(storage.get('best')) || 0;
let now = 0,
  due = 0,
  last = 0,
  chain = 1,
  scoreAward = null,
  lockAt = null,
  pending = [],
  page = '',
  parentPage = '',
  bestAtStart = best;
let pendingMode = null;
let hasStarted = false,
  downSince = 0,
  displayed = -1;
let lastClear = null,
  extended = false;
const canPlay = () => ['play', 'extend'].includes(mode);
const EXTEND_MS = 1250;
const styles = $('.styles');
const choices = [...document.querySelectorAll('[data-choice]')];
const address = new URL(location.href);
const validStyle = (style) => Object.hasOwn(posters, style);
const selected = address.searchParams.get('poster');
const saved = storage.get('poster');
let currentStyle = validStyle(selected) ? selected : validStyle(saved) ? saved : 'gloss';

function arrive(element, theme = false) {
  if (reduce.matches) return;
  element.animate([
    { opacity: theme ? 0.6 : 0.25, transform: theme ? 'scale(.94)' : 'translateY(14px)' },
    { opacity: 1, transform: 'none' },
  ], { duration: theme ? 360 : 245, easing: 'cubic-bezier(.2,.85,.34,1.15)' });
}

function selectPoster(style, initial = false) {
  if (!validStyle(style)) return;
  currentStyle = style;
  document.documentElement.dataset.poster = style;
  $('meta[name="theme-color"]').content = posters[style].paper;
  for (const b of choices) b.setAttribute('aria-pressed', String(b.dataset.choice === style));
  if (page === 'pause') motion.restoreBoard();
  motion?.setPoster(style, now, !initial);
  if (page === 'pause') motion.showType($('#content .specimen'), hasStarted ? 'PAUSED' : 'SETTINGS');
  if (!initial) {
    arrive(modal.open ? $('.page') : $('#game'), true);
    storage.set('poster', style);
    address.searchParams.set('poster', style);
    history.replaceState(null, '', address);
  }
}
selectPoster(currentStyle, true);
for (const b of choices)
  b.addEventListener('click', (e) => {
    if (e.detail) b.blur();
    selectPoster(b.dataset.choice);
  });

function bump(el) {
  if (!reduce.matches)
    el.animate(
      [
        { transform: 'translateY(-3px)', opacity: 0.52 },
        { transform: 'none', opacity: 1 },
      ],
      { duration: 185, easing: 'ease-out' },
    );
}

function score(t) {
  if (scoreAward && !reduce.matches && t < scoreAward.start + SCORE_FLIGHT_MS) return;
  const landed = scoreAward !== null;
  scoreAward = motion.readouts.award = null;
  const value = run.score;
  if (value !== displayed) {
    displayed = value;
    motion.readouts.updateScore(number(value), t);
    motion.dirty = true;
  }
  if (landed) {
    sound.scoreHit();
    panel();
  }
}

function updateSound() {
  key('sound')?.setAttribute('aria-checked', String(!sound.muted));
  key('haptics')?.setAttribute('aria-checked', String(sound.haptics));
}

function statusMessage(text = '') {
  status.hidden = !text;
  status.textContent = text;
}

let entries,
  noteStart = 0,
  nextNote = Infinity,
  hintUntil = 0;

function showMeaning(proof) {
  const note = $('#meaning');
  const words = proof?.words;
  const index = Math.floor((now - noteStart) / 5000);
  const word = words?.[Math.min(index, words.length - 1)]?.text;
  const meaning = !scoreAward && entries?.[word]?.[1];
  nextNote = meaning && index + 1 < words.length ? noteStart + (index + 1) * 5000 : Infinity;
  note.hidden = !meaning;
  $('#match').hidden = Boolean(meaning);
  if (!meaning) {
    note.replaceChildren();
    return;
  }
  if (note.firstChild?.textContent === word) return;
  const title = document.createElement('b');
  title.textContent = word;
  note.replaceChildren(title, '  ' + meaning);
  note.title = word + ' · ' + meaning;
  if (!reduce.matches) note.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 200 });
}

function panel(receipt = null) {

  const { words, points } = run.ready;
  // Only hint at a play in the column the player is already aiming at.
  let preview = null;
  if (canPlay() && run.active) {
    const copy = run.board.slice(),
      spot = index(run.active.x, run.floor);
    copy[spot] = run.active;
    const check = matches(copy, dictionary);
    if (check.cells.has(spot)) preview = check;
  }
  motion.guide.classList.toggle('possible', Boolean(preview));
  motion.guide.textContent = preview ? run.active.letter : '↓';
  const proof = receipt || (!points && !preview ? lastClear : null);
  showMeaning(proof);
  const shown = proof?.words || preview?.words || words;
  const text = shown.map((w) => w.text).join(' + ');
  const idle = !text;
  const clue = $('#clue'), bulb = $('#daily-hint');
  const available = run.challenge && !run.hit;
  const visible = available && now < hintUntil;
  clue.hidden = !visible;
  bulb.hidden = !available || visible;
  $('#proof').classList.toggle('with-hint', !bulb.hidden && !idle);
  if (visible) {
    $('#meaning').hidden = true;
    $('#match').hidden = true;
  }
  let label = '';
  if (proof) label = proof.daily ? 'Daily ×2' : 'Cleared';
  else if (preview) label = mode === 'extend' ? 'Quick drop' : 'On drop';
  else if (points)
    label = mode === 'extend' || mode === 'land' ? 'Matched' : canPlay() ? 'On board' : 'Clearing';
  const multiplier = proof?.chain ?? chain;
  const old = $('#words').textContent;
  $('#phase').textContent = label;
  const compact = shown.length > 2 || text.length > 13;
  $('#words').textContent = compact ? shown[0].text + ' + ' + (shown.length - 1) + ' more' : text;
  $('#words').classList.toggle('compact', text.length > 8);
  $('#reading').title = text;
  const extra = run.hit ? 0 : (shown.find(word => word.text === run.target)?.points ?? 0);
  const estimate = ((preview?.points ?? points) + extra) * multiplier;
  $('#points').textContent =
    idle || (proof && scoreAward) ? '' : '+' + number(proof?.total ?? estimate);
  $('#multiplier').textContent = proof?.bonus
    ? 'Board cleared!'
    : multiplier > 1
      ? 'Chain ×' + multiplier
      : shown.some((w) => w.cross)
        ? 'Cross ×2'
        : '';
  $('#match').classList.toggle('idle', idle);
  $('#match').classList.toggle('preview', !proof && !!preview);
  if (receipt && !reduce.matches) {
    $('#reading').animate(
      [
        { opacity: 0.2, transform: 'scale(1.08)' },
        { opacity: 1, transform: 'scale(.97)', offset: 0.37 },
        { transform: 'scale(1)' },
      ],
      { duration: 275, easing: 'ease-out' },
    );
  } else if (old !== $('#words').textContent) bump($('#reading'));
  motion.readouts.preview(run, now);
  const a = run.active;
  const description =
    (a ? 'Falling ' + a.letter + ', column ' + (a.x + 1) + '. ' : '') +
    (text ? label + ' ' + text + '. ' : '') +
    'Score ' +
    Math.max(0, displayed) +
    '.';
  well.setAttribute('aria-label', description);
  $('#announce').textContent = description;
  motion.dirty = true;
}

function dailyLabel() {
  const word = rankingConfig.words[Math.floor(Date.now()/86400000) % rankingConfig.words.length];
  const hint = rankingConfig.clues[word] + ' · ' + word.length + ' letters';
  if ($('.daily-link small').textContent !== hint) $('.daily-link small').textContent = hint;
  if (mode === 'splash') run.clue = hint;
}

function reset(splash = false, challenge = false) {
  const day = Math.floor(Date.now()/86400000);
  run = new Run(dictionary, Math.random, challenge ? {config:rankingConfig,day} : null);
  run.day = day;
  run.target = rankingConfig.words[run.day % rankingConfig.words.length];
  run.roundID = newID();
  dailyLabel();
  hintUntil = challenge ? now + 6000 : 0;
  run.clue = rankingConfig.clues[run.target] + ' · ' + run.target.length + ' letters';
  $('#clue').textContent = run.clue;
  bestAtStart = best;
  mode = splash ? 'splash' : 'play';
  hasStarted = !splash;
  extended = false;
  $('#game').classList.toggle('splash', splash);
  pending = [];
  scoreAward = null;
  displayed = -1;
  chain = 1;
  lockAt = lastClear = null;
  nextNote = Infinity;
  statusMessage();
  motion.reset(now, splash);
  if (splash) {
    well.setAttribute('aria-label', 'Dropcase');
    key('start').disabled = key('daily').disabled = false;
    return;
  }
  panel();
  score(now);
}

function resumePlay() {
  statusMessage();
  if (run.full) {
    mode = 'over';
    pending = [];
    showPage('over');
  } else {
    mode = 'play';
    if (!run.active) run.spawn();
    lockAt = null;
  }
  panel();
}

// A landing sets a deadline on the simulation clock. Moving, flipping
// and OS key repeat can never delay an automatic clear.
function afterLanding() {
  if (!run.ready.points) return resumePlay();
  if (!extended && run.canExtend()) {
    extended = true;
    motion.remaining = 1;
    run.spawn();
    mode = 'extend';
    due = now + EXTEND_MS;
  } else {
    pending = [];
    mode = 'match';
    due = now + (reduce.matches ? 45 : 155);
  }
  panel();
}

function lock() {
  const piece = run.active;
  const target = run.lock();
  mode = 'land';
  due = lockAt === null ? motion.drop(piece, target, run.board, now) : now;
  lockAt = null;
  panel();
}

function startClear() {
  mode = 'pop';
  due = now + motion.clear(run.ready, now, chain);
  statusMessage();
  panel();
}

function commit() {
  const { board, level } = run;
  const receipt = run.clear(chain);
  extended = false;
  hintUntil = 0;
  lastClear = receipt;
  noteStart = now;
  if (!entries)
    definitions().then((data) => {
      entries = data;
      if (data && lastClear === receipt && !scoreAward) panel();
    });
  book.collect(receipt.words);
  const duration = motion.release(board, run.board, now);
  if (run.score > best) {
    best = run.score;
    storage.set('best', best);
  }
  const cells = [...receipt.cells.keys()];
  scoreAward = {
    start: now,
    text: '+' + number(receipt.total),
    x: cells.reduce((sum, i) => sum + column(i) + 0.5, 0) / cells.length,
    y: cells.reduce((sum, i) => sum + row(i) + 0.5, 0) / cells.length,
  };
  motion.readouts.award = scoreAward;
  mode = 'collapse';
  due = now + duration;
  if (level !== run.level) statusMessage('Level ' + run.level);
  panel(receipt);
}

// Timing is based on active play time. Switching tabs and opening a sheet
// suspend gravity, the landing grace period and every stage of a cascade.
function advance(delta) {
  if (mode === 'play') {
    if (lockAt !== null) {
      if (now >= lockAt) lock();
      return;
    }
    const piece = run.active;
    const row = Math.floor(piece.y);
    if (drift(piece, run.floor, run.level, delta)) {
      motion.impact(run.board, piece, now, piece.speed);
      lockAt = now + Math.max(245, 490 - 22 * run.level);
    }
    if (!reduce.matches || Math.floor(piece.y) !== row) motion.dirty = true;
    return;
  }
  if (mode === 'extend') motion.remaining = Math.max(0, (due - now) / EXTEND_MS);
  if (now < due) return;
  switch (mode) {
    case 'land':
      afterLanding();
      break;
    case 'extend':
    case 'match':
    case 'chain':
      startClear();
      break;
    case 'pop':
      commit();
      break;
    case 'collapse':
      if (run.full && scoreAward && !run.ready.points) break;
      if (run.ready.points) {
        chain++;
        mode = 'chain';
        due = now + (reduce.matches ? 80 : 130);
        panel();
      } else {
        chain = 1;
        resumePlay();
      }
      break;
  }
}

function handle(action) {
  if (!run || modal.open || mode === 'over') return;
  if (!canPlay()) {
    if (pending.length < 3 && mode === 'land' && !run.ready.points) pending.push(action);
    return;
  }
  if (action === 'drop') {
    lock();
    return;
  }
  if (action === 'flip' || action === 'flipBack') {
    const direction = action === 'flipBack' ? -1 : 1;
    run.flip(direction);
    motion.flipDirection = direction;
    sound.play('flip');
  } else {
    if (!run.move(action === 'left' ? -1 : 1)) return;
    if (lockAt !== null && run.active.y < run.floor) {
      lockAt = null;
      run.active.speed = 0;
    }
    sound.play('move');
  }
  panel();
}

// Opt-in frame pacing diagnostics. Only sample active play in the foreground.
const pacing = new URLSearchParams(location.search).has('fps') ? [] : null;
function frame(t) {
  if (pacing && !modal.open && hasStarted && !document.hidden && t > last) {
    pacing.push(t - last);
    if (pacing.length === 180) {
      pacing.sort((a, b) => a - b);
      const mean = pacing.reduce((sum, x) => sum + x, 0) / pacing.length;
      console.info(
        'Dropcase frames',
        motion.renderer.mode,
        mean.toFixed(2) + 'ms mean',
        pacing[170].toFixed(2) + 'ms p95',
      );
      pacing.length = 0;
    }
  }
  const delta = Math.min(1000 / 30, Math.max(0, t - last));
  last = t;
  if (!modal.open) {
    now += delta;
    advance(delta);
    if (pending.length && canPlay()) handle(pending.shift());
    score(now);
    if (hintUntil && now >= hintUntil) {
      hintUntil = 0;
      panel();
    } else if (now >= nextNote) panel();
    if (!modal.open) motion.draw(run, mode, now);
  }
  if (modal.open) motion.interlude.draw(t, reduce.matches);
  requestAnimationFrame(frame);
}

function actionButton(text, action, icon, primary = false) {
  const button = document.createElement('button');
  button.dataset.action = action;
  button.className = primary ? 'key red' : 'link';
  if (icon) {
    const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    svg.setAttribute('aria-hidden', 'true');
    const use = document.createElementNS(svg.namespaceURI, 'use');
    use.setAttribute('href', '#' + icon);
    svg.append(use);
    button.append(svg);
  }
  button.append(text);
  return button;
}

function summary(content, actions, over) {
  const specimen = document.createElement('div');
  specimen.className = 'specimen';
  if (over) {
    specimen.setAttribute('role', 'img');
    specimen.setAttribute('aria-label', 'Score ' + number(run.score));
  } else specimen.setAttribute('aria-hidden', 'true');
  const stats = document.createElement('dl');
  stats.className = 'stats';
  function stat(label, value) {
    const item = document.createElement('div');
    const title = document.createElement('dt'),
      detail = document.createElement('dd');
    title.textContent = label;
    detail.textContent = value;
    item.append(title, detail);
    stats.append(item);
  }
  if (!over && hasStarted) stat('Score', number(run.score));
  stat('Words', number(hasStarted ? run.count : book.size));
  if (over) stat('Level', run.level);
  const longest = run.history.reduce((a, b) => (a.length >= b.text.length ? a : b.text), '');
  if (over && longest) stat('Longest', longest);
  stat(run.score > bestAtStart ? 'New best' : 'Best', number(best));
  // Avoid an orphaned fourth stat when a long word or score fills a phone display.
  if (stats.children.length === 4 && ((over && longest.length > 6) || best >= 100000))
    stats.classList.add('wide');
  content.append(specimen, stats);
  const links = document.createElement('div');
  links.className = 'links';
  if (over) {
    links.className = 'home-tools';
    links.append(actionButton('Words', 'history'), actionButton(run.score && !run.posted ? 'Post score' : 'Rankings', 'rankings'));
    actions.append(
      actionButton(run.challenge ? 'Retry daily' : 'Play again', 'new', null, true),
      actionButton(run.challenge ? 'Play regular game' : 'Daily Challenge', run.challenge ? 'start' : 'daily'),
      links,
    );
  } else {
    const meter = document.createElement('div');
    meter.className = 'level-meter';
    meter.textContent = 'Level ' + run.level;
    const progress = run.level >= 12 ? 5 : run.count % 5;
    meter.setAttribute('role', 'img');
    meter.setAttribute(
      'aria-label',
      run.level >= 12 ? 'Level 12, maximum' : 'Level ' + run.level + ', ' + progress + ' of 5 words',
    );
    for (let i = 0; i < 5; i++) {
      const segment = document.createElement('span');
      if (i < progress) segment.className = 'filled';
      meter.append(segment);
    }
    if (hasStarted) content.prepend(meter);
    const row = document.createElement('div');
    row.className = 'resume-row';
    const restart = actionButton('', 'restart', 'again', true);
    restart.className = 'key';
    restart.setAttribute('aria-label', 'Start over');
    restart.title = 'Start over';
    if (hasStarted) row.append(actionButton('Resume', 'close', 'play', true), restart);
    else row.append(actionButton('Done', 'close', null, true));
    const feedback = document.createElement('div');
    feedback.className = 'feedback';
    for (const name of ['Sound', 'Haptics']) {
      const toggle = actionButton(name, name.toLowerCase());
      toggle.setAttribute('role', 'switch');
      toggle.append(document.createElement('span'));
      feedback.append(toggle);
    }
    links.append(
      actionButton('How to play', 'help'),
      actionButton('Words', 'history'),
      actionButton('Info', 'info'),
    );
    const settings = document.createElement('div');
    settings.className = 'settings-panel';
    settings.append(feedback, styles);
    actions.append(settings, links, row);
    if (typeof navigator.vibrate !== 'function') {
      const note = document.createElement('small');
      note.id = 'haptics-note';
      note.textContent = 'Vibration unavailable in this browser';
      key('haptics').setAttribute('aria-describedby', note.id);
      feedback.append(note);
    }
    updateSound();
  }
  motion.showType(specimen, over ? number(run.score) : hasStarted ? 'PAUSED' : 'SETTINGS');
}

function showGuide(content, help) {
  const append = (parent, tag, text = '', className = '') => {
    const el = document.createElement(tag);
    el.className = className;
    el.textContent = text;
    parent.append(el);
    return el;
  };
  const labels = help ? guide.lessons.map((item) => item.tab) : ['Points', 'Bonuses', 'Levels'];
  const tabs = append(content, 'div', '', 'tabs');
  const buttons = labels.map((label, i) => {
    const button = append(tabs, 'button', label);
    if (help) button.disabled = true;
    else button.onclick = () => select(i);
    return button;
  });
  const body = append(content, 'div', '', 'guide-body');
  const demo = help ? append(body, 'div', '', 'specimen') : null;
  const copy = append(body, 'div', '', 'guide-copy');
  if (demo) {
    copy.setAttribute('aria-live', 'polite');
    demo.tabIndex = 0;
    demo.setAttribute('role', 'button');
    motion.showType(demo, 'CAT', true);
    const steps = ['right', 'flip', 'drop'];
    const practice = (action) => {
      const index = motion.interlude.lesson;
      if (index >= steps.length || steps[index] !== action) return;
      sound.play(['move', 'flip', 'land'][index]);
      select(index + 1);
    };
    let start;
    demo.onpointerdown = (e) => {
      if (!e.isPrimary || e.button !== 0) return;
      demo.setPointerCapture(e.pointerId);
      start = { id: e.pointerId, x: e.clientX, y: e.clientY, time: e.timeStamp, travel: 0 };
    };
    demo.onpointermove = (e) => {
      if (start?.id === e.pointerId)
        start.travel = Math.max(start.travel, Math.hypot(e.clientX - start.x, e.clientY - start.y));
    };
    demo.onlostpointercapture = demo.onpointercancel = () => { start = null; };
    demo.onpointerup = (e) => {
      if (start?.id !== e.pointerId) return;
      const dx = e.clientX - start.x, dy = e.clientY - start.y;
      const tap = Math.max(start.travel, Math.hypot(dx, dy)) <= 10 && e.timeStamp - start.time < 400;
      start = null;
      practice(tap ? 'flip' : swipeAction(dx, dy));
    };
    demo.onclick = (e) => {
      if (e.detail === 0) practice(steps[motion.interlude.lesson]);
    };
    demo.addEventListener('practice', (e) => practice(e.detail));
  }
  function entry(item) {
    append(copy, 'h3', item.title);
    append(copy, 'p', item.body);
    if (item.keys) append(copy, 'p', item.keys, 'shortcut');
  }
  function row(name, value) {
    const line = append(copy, 'div', name, 'point-row');
    append(line, 'span', value);
  }
  function select(index) {
    buttons.forEach((button, i) => button.setAttribute('aria-pressed', i === index));
    copy.replaceChildren();
    if (help) {
      motion.interlude.replay(index);
      demo.querySelector('.practice-hand')?.remove();
      if (index < 3) {
        const hand = append(demo, 'span', '', 'practice-hand');
        hand.dataset.step = index;
        hand.setAttribute('aria-hidden', 'true');
        hand.innerHTML = '<svg viewBox="-2 0 61 61"><path d="M12 30 L3 13 Q0 6 6 5 Q9 4 12 9 L20 21 Q21 15 27 18 Q30 13 36 17 Q40 14 44 19 L51 30 Q57 40 50 48 L38 56 Q31 59 22 52 L5 42 Q-1 36 5 32 Q8 30 15 34 Z" /></svg>';
      }
      entry(guide.lessons[index]);
      const nav = append(copy, 'div', '', 'lesson-nav');
      const last = index === labels.length - 1;
      demo.setAttribute('aria-label', guide.lessons[index].title);
      demo.tabIndex = last ? -1 : 0;
      if (last) {
        storage.set('didPractice', 'yes');
        append(nav, 'button', pendingMode ? 'Play' : 'Got it').onclick = closePage;
      }
      append(nav, 'button', 'Replay').onclick = () => select(0);
    } else if (index === 0) {
      if (hasStarted) row('Score  ' + number(run.score), 'Level  ' + run.level);
      for (let i = 3; i < POINTS.length; i++) row(i + ' letters', number(POINTS[i]) + ' pts');
    } else {
      (index === 1 ? guide.bonuses : guide.levels).forEach(entry);
      if (index === 2)
        entry({
          title: 'Keyboard',
          body: 'F or ↑ also flips forward. Esc pauses, M toggles sound and 1, 2, 3 switch styles.',
        });
    }
    body.scrollTop = 0;
  }
  select(0);
}

function showPage(name, from = '') {
  if (!run) return;
  motion.restoreBoard();
  page = name;
  parentPage = from;
  modal.dataset.page = name;
  modal.classList.toggle('settings', name === 'pause' && !hasStarted);
  const content = $('#content'),
    actions = $('#actions'),
    heading = $('#heading');
  heading.textContent = {
    over: run.challenge ? (run.hit ? 'You found ' : 'The word was ') + run.target : 'Game over',
    pause: hasStarted ? 'Paused' : 'Settings',
    history: 'Words',
    rankings: 'Rankings',
    help: 'How to play',
    info: 'Info',
    restart: 'Start over?',
  }[name];
  heading.classList.toggle('daily-result', name === 'over' && run.challenge);
  const dismiss = modal.querySelector('.close');
  dismiss.classList.toggle('back', Boolean(from));
  dismiss.classList.toggle('skip', Boolean(pendingMode));
  dismiss.hidden = ['over', 'pause', 'restart'].includes(name);
  dismiss.setAttribute(
    'aria-label',
    from === 'over' ? 'Back to score' : from === 'pause' ? 'Back to pause' : 'Close',
  );
  if (pendingMode) dismiss.setAttribute('aria-label', 'Skip');
  dismiss.querySelector('use').setAttribute('href', from ? '#arrow' : '#close');
  content.replaceChildren();
  actions.replaceChildren();
  if (!modal.open) modal.showModal();
  if (name === 'over' || name === 'pause') {
    summary(content, actions, name === 'over');
  } else if (name === 'help' || name === 'info') {
    showGuide(content, name === 'help');
    if (!hasStarted && !from && !pendingMode) actions.append(actionButton('Play', 'start', null, true));
  } else if (name === 'restart') {
    content.textContent = 'Your saved words and personal best will carry over.';
    actions.append(
      actionButton('Keep playing', 'resume', 'play', true),
      actionButton('Start over', 'new', 'again'),
    );
  } else if (name === 'rankings') {
    rankings(content, rankingConfig, run, storage, from === 'over');
  } else if (name === 'history') {
    book.open(content, run.history, dictionary);
  }
  arrive($('.page'));
  modal.scrollTop = 0;
  content.scrollTop = 0;
  heading.focus({ preventScroll: true });
}

function hidePage() {
  motion.restoreBoard();
  modal.close();
  arrive($('#game'));
  page = parentPage = '';
  last = performance.now();
  motion.dirty = true;
}

function closePage() {
  if (pendingMode) {
    const daily = pendingMode === 'daily';
    pendingMode = null;
    storage.set('didPractice', 'yes');
    hidePage();
    reset(false, daily);
    return;
  }
  if (page === 'history' && book.backToWords?.()) return;
  if (parentPage) return showPage(parentPage);
  if (page !== 'over') hidePage();
}

function dispatch(action) {
  sound.unlock();
  if (action === 'sound') {
    sound.muted = !sound.muted;
    storage.set('mute', sound.muted ? 'yes' : 'no');
    updateSound();
    if (!sound.muted) {
      sound.unlock();
      sound.play('pop');
    }
  } else if (action === 'haptics') {
    sound.haptics = !sound.haptics;
    storage.set('noHaptics', sound.haptics ? 'no' : 'yes');
    updateSound();
    if (sound.haptics) navigator.vibrate?.(12);
  } else if (action === 'new' || action === 'start' || action === 'daily') {
    if (!hasStarted && storage.get('didPractice') !== 'yes') {
      pendingMode = action;
      showPage('help');
      return;
    }
    hidePage();
    reset(false, action === 'daily' || (action === 'new' && run.challenge));
  } else if (action === 'close') closePage();
  else if (action === 'resume') hidePage();
  else if (['help', 'info', 'history', 'rankings', 'pause', 'restart'].includes(action)) showPage(action, page);
  else handle(action);
}

function bind() {
  $('#daily-hint').onclick = () => {
    if (!run.challenge || run.hit || modal.open) return;
    hintUntil = now + 6000;
    panel();
  };
  // Safari requires a user gesture. Refusing the prompt leaves play unchanged.
  const api = window.DeviceMotionEvent;
  let allowed = !!api && !api.requestPermission;
  const sample = (event) => motion.wobble.sample(event, now);
  function syncMotion() {
    if (allowed && !reduce.matches && !document.hidden && !modal.open) {
      window.addEventListener('devicemotion', sample, { passive: true });
    } else {
      window.removeEventListener('devicemotion', sample);
      motion.wobble.reset();
      motion.dirty = true;
    }
  }
  if (api?.requestPermission)
    for (const button of [key('start'), key('daily')]) button.addEventListener(
      'click',
      async () => {
        if (reduce.matches) return;
        try {
          allowed = (await api.requestPermission()) === 'granted';
          syncMotion();
        } catch {
          /* Motion is optional. */
        }
      },
      { once: true },
    );
  reduce.addEventListener('change', syncMotion);
  document.addEventListener('visibilitychange', syncMotion);
  new MutationObserver(syncMotion).observe(modal, { attributes: true, attributeFilter: ['open'] });
  syncMotion();
  document.addEventListener('click', (e) => {
    const title = e.target.closest('.splash #well, [data-page="pause"] .specimen');
    if (title && motion && !reduce.matches) {
      const rect = title.getBoundingClientRect();
      motion.tapTitle((e.clientX - rect.left) / rect.width, now);
      sound.unlock();
      sound.play('pop');
      return;
    }
    const button = e.target.closest('button[data-action]');
    if (button && !button.disabled) {
      if (e.detail) button.blur();
      dispatch(button.dataset.action);
    }
  });
  modal.addEventListener('cancel', (e) => {
    e.preventDefault();
    closePage();
  });
  document.addEventListener('visibilitychange', () => {
    if (document.hidden && hasStarted && !modal.open) showPage('pause');
  });
  const keys = {
    arrowleft: 'left',
    a: 'flipBack',
    arrowright: 'right',
    d: 'flip',
    arrowup: 'flip',
    f: 'flip',
    arrowdown: 'drop',
    ' ': 'drop',
    escape: 'pause',
    m: 'sound',
    '?': 'help',
  };
  document.addEventListener('keydown', (e) => {
    if (e.altKey || e.ctrlKey || e.metaKey) return;
    if (modal.open) {
      if (page === 'help') {
        const action = keys[e.key.toLowerCase()];
        const demo = $('#content .specimen');
        if (e.target === demo && e.key === 'Enter') {
          if (!e.repeat) demo.click();
          return;
        }
        if (['left', 'right', 'flip', 'drop'].includes(action) && !(e.key === ' ' && e.target.closest('button'))) {
          e.preventDefault();
          if (!e.repeat) demo.dispatchEvent(new CustomEvent('practice', { detail: action }));
          return;
        }
      }
      if (e.target === $('#heading') && e.key === 'Enter' && !e.repeat) {
        e.preventDefault();
        $('#actions .key')?.click();
      }
      return;
    }
    if (e.target.closest('button') && ['Enter', ' '].includes(e.key)) return;
    if (['1', '2', '3'].includes(e.key)) {
      if (!e.repeat) selectPoster(choices[Number(e.key) - 1].dataset.choice);
      return;
    }
    if (mode === 'splash') {
      if (e.key === 'Enter' || e.key === ' ') {
        e.preventDefault();
        if (!e.repeat) dispatch('start');
        return;
      }
      if (!['?', 'm', 'M'].includes(e.key)) return;
    }
    const action = keys[e.key.toLowerCase()];
    if (!action) return;
    e.preventDefault();
    if (e.repeat && !['left', 'right'].includes(action)) return;
    if (e.repeat && performance.now() - downSince < 65) return;
    downSince = performance.now();
    const el = key(action === 'flipBack' ? 'flip' : action);
    if (el) {
      el.classList.add('pushed');
      setTimeout(() => el.classList.remove('pushed'), 115);
    }
    dispatch(action);
  });

  let gesture = null;
  well.addEventListener('pointerdown', (event) => {
    if (!event.isPrimary || event.button !== 0 || !canPlay() || !run.active) return;
    sound.unlock();
    well.setPointerCapture(event.pointerId);
    gesture = {
      pointer: event.pointerId,
      piece: run.active.id,
      x: event.clientX,
      y: event.clientY,
      time: event.timeStamp,
      travel: 0,
    };
  });
  well.addEventListener('pointermove', (event) => {
    if (gesture?.pointer !== event.pointerId) return;
    gesture.travel = Math.max(
      gesture.travel,
      Math.hypot(event.clientX - gesture.x, event.clientY - gesture.y),
    );
  });
  function cancelGesture(event) {
    if (gesture?.pointer === event.pointerId) gesture = null;
  }
  well.addEventListener('pointercancel', cancelGesture);
  well.addEventListener('lostpointercapture', cancelGesture);
  well.addEventListener('pointerup', (event) => {
    if (gesture?.pointer !== event.pointerId) return;
    const start = gesture;
    gesture = null;
    if (!canPlay() || start.piece !== run.active?.id) return;
    const dx = event.clientX - start.x;
    const dy = event.clientY - start.y;
    const action = swipeAction(dx, dy);
    if (action) handle(action);
    else if (Math.max(start.travel, Math.hypot(dx, dy)) <= 10 && event.timeStamp - start.time < 400)
      handle('flip');
  });
}

async function boot() {
  const [words, renderer, instructions, ranking] = await Promise.all([
    fetch('./assets/words.txt?v=12').then((r) => {
      if (!r.ok) throw Error('Missing word list');
      return r.text();
    }),
    createRenderer($('#board')),
    fetch('./assets/guide.json').then((r) => r.json()),
    fetch('./assets/ranking.json').then((r) => r.json()),
  ]);
  guide = instructions;
  rankingConfig = ranking;
  // Warm up after splash loads, before the first score animation.
  definitions().then((data) => {
    entries = data;
  });
  dictionary = new Set(words.trim().split(/\s+/));
  motion = new Motion(renderer, well, sound, new Readouts($('#score'), $('#next')));
  selectPoster(currentStyle, true);
  updateSound();
  reset(true);
  setInterval(() => { if (mode === 'splash') dailyLabel(); }, 1000);
  bind();
  motion.draw(run, mode, now);
  $('#game').classList.remove('loading');
  requestAnimationFrame(frame);
  if ('serviceWorker' in navigator) navigator.serviceWorker.register('./sw.js').catch(() => {});
}
boot().catch((err) => {
  console.error(err);
  statusMessage('Unable to load · Tap to retry');
  status.onclick = () => location.reload();
});
