let glossary;
async function loadDefinitions() {
  const response = await fetch('./assets/glossary.gz?v=13');
  if (!response.ok) throw Error('Word notes unavailable');
  const bytes = await response.arrayBuffer();
  // Some static hosts transparently decompress files with a .gz extension.
  const body =
    new Uint8Array(bytes)[0] === 0x1f
      ? new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'))
      : bytes;
  return (await new Response(body).json()).entries;
}

export function definitions() {
  glossary ??= loadDefinitions().catch(() => {
    glossary = null;
    return null;
  });
  return glossary;
}

function element(tag, text, className) {
  const el = document.createElement(tag);
  if (text) el.textContent = text;
  if (className) el.className = className;
  return el;
}

export class WordBook {
  constructor(storage) {
    this.storage = storage;
    this.words = new Set((storage.get('collection') || '').split(' ').filter((w) => /^[A-Z]{3,10}$/.test(w)));
  }
  get size() {
    return this.words.size;
  }
  collect(words) {
    const before = this.size;
    for (const word of words) this.words.add(word.text);
    if (before !== this.size) this.storage.set('collection', [...this.words].join(' '));
  }
  open(container, history, dictionary) {
    const tabs = element('div', null, 'tabs');
    const list = element('div', null, 'book-list');
    const current = element('button', 'This game');
    const collection = element('button', 'Collection');
    const search = element('button', 'Dictionary');
    const lookup = element('input');
    const field = element('label', null, 'book-search');
    const glass = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    glass.setAttribute('aria-hidden', 'true');
    const use = document.createElementNS(glass.namespaceURI, 'use');
    use.setAttribute('href', '#search');
    glass.append(use);
    field.append(glass, lookup);
    lookup.type = 'search';
    lookup.autocomplete = 'off';
    lookup.spellcheck = false;
    const credit = element('button', 'Sources and licenses', 'credit');
    this.backToWords = null;
    credit.onclick = () => {
      const heading = document.querySelector('#heading');
      const saved = [...container.childNodes];
      const scroll = list.scrollTop;
      const sources = element('div', '', 'sources');
      heading.textContent = 'Sources';
      sources.append(element('p', 'Definitions come from WordNet 3.1. You can still play words that have no definition.'));
      for (const [title, subtitle, file] of [
        ['WordNet 3.1', 'Princeton University', 'wordnet-LICENSE'],
        ['Word list', 'Sindre Sorhus · MIT license', 'words-LICENSE'],
        ['Fredoka', 'Gloss · SIL Open Font License', 'fredoka-LICENSE'],
        ['Barlow Semi Condensed', 'Relief · SIL Open Font License', 'barlow-semi-condensed-LICENSE'],
        ['Anton', 'Punch · SIL Open Font License', 'anton-LICENSE'],
        ['IBM Plex Mono', 'Interface · SIL Open Font License', 'ibm-plex-mono-LICENSE'],
        ['Three.js', 'Renderer · MIT license', 'three-LICENSE'],
      ]) {
        const details = element('details');
        const summary = element('summary', title);
        summary.append(element('small', subtitle));
        const text = element('p');
        details.append(summary, text);
        details.ontoggle = async () => {
          if (!details.open || text.textContent) return;
          const url = (file === 'three-LICENSE' ? './vendor/' : './assets/') + file + '.txt';
          try {
            const response = await fetch(url);
            if (!response.ok) throw Error();
            text.textContent = await response.text();
          } catch {
            const link = element('a', 'Open the original text');
            link.href = url;
            text.append(link);
          }
        };
        sources.append(details);
      }
      container.replaceChildren(sources);
      heading.focus();
      this.backToWords = () => {
        this.backToWords = null;
        heading.textContent = 'Words';
        container.replaceChildren(...saved);
        list.scrollTop = scroll;
        credit.focus({ preventScroll: true });
        return true;
      };
    };
    const status = element('div', null, 'book-status');
    status.setAttribute('role', 'status');
    tabs.append(current, collection, search);
    container.append(tabs, field, status, list, credit);
    let tab = history.length ? current : this.size ? collection : search;
    let entries,
      failed = false,
      limit = 30;

    const render = () => {
      list.replaceChildren();
      status.replaceChildren();
      for (const button of tabs.children) button.setAttribute('aria-pressed', String(button === tab));
      field.hidden = tab === current || (tab === collection && !this.size);
      lookup.placeholder = tab === search ? 'Search the dictionary' : 'Search saved words';
      lookup.setAttribute('aria-label', lookup.placeholder);
      const query = lookup.value.trim().toUpperCase();
      const items =
        tab === current
          ? history
          : tab === collection
            ? [...this.words]
                .sort()
                .filter((w) => w.includes(query))
                .map((text) => ({ text }))
            : query
              ? findWords(dictionary, query, limit).map((text) => ({ text }))
              : [];
      if (!items.length) {
        status.textContent =
          tab === current
            ? 'No words cleared yet.'
            : tab === collection && !this.size
              ? 'No saved words yet.'
              : tab === search && !query
                ? dictionary.size.toLocaleString('en-US') + ' playable words.'
                : 'No matching words.';
        return;
      }
      if (failed) {
        const retry = element('button', 'Try again', 'more');
        retry.onclick = load;
        status.append('Couldn’t load definitions. ', retry);
      } else if (!entries) status.textContent = 'Loading definitions…';
      for (const word of items.slice(0, limit)) {
        const row = element('div', null, 'entry');
        const [part, gloss] = entries?.[word.text] || [];
        const detail =
          tab !== current
            ? part || ''
            : (word.cross ? 'Cross · ' : '') +
              (word.chain > 1 ? 'Chain ×' + word.chain + ' · ' : '') +
              '+' +
              word.points.toLocaleString('en-US');
        const entry = element('article');
        row.append(element('b', word.text), element('span', detail));
        entry.append(row);
        if (entries) entry.append(element('p', gloss || 'No definition in WordNet.', 'meaning'));
        list.append(entry);
        if (word.bonus) {
          const bonus = element('div', null, 'entry bonus');
          bonus.append(
            element('span', 'Board cleared'),
            element('span', '+' + word.bonus.toLocaleString('en-US')),
          );
          list.append(bonus);
        }
      }
      if (items.length > limit) {
        const more = element('button', 'Show more', 'more');
        more.onclick = () => {
          limit += 30;
          render();
        };
        list.append(more);
      }
    };
    const update = () => {
      limit = 30;
      list.scrollTop = 0;
      render();
    };
    for (const button of tabs.children) {
      button.onclick = () => {
        if (tab !== button) lookup.value = '';
        tab = button;
        update();
        if (tab === search) lookup.focus();
      };
    }
    lookup.oninput = update;
    function load() {
      failed = false;
      render();
      definitions().then((data) => {
        if (!list.isConnected) return;
        entries = data;
        failed = !data;
        render();
      });
    }
    load();
  }
}

// The game's word list is alphabetical. Stop after the first extra match
// so that a one-letter prefix doesn't allocate thousands of results.
export function findWords(dictionary, query, limit) {
  if (dictionary.has(query)) return [query];
  const results = [];
  for (const word of dictionary) {
    if (word < query) continue;
    if (!word.startsWith(query)) break;
    results.push(word);
    if (results.length > limit) break;
  }
  return results;
}
