export function newID() {
  if (crypto.randomUUID) return crypto.randomUUID();
  // A local network preview can lack randomUUID outside a secure context.
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  const hex = Array.from(bytes, b => b.toString(16).padStart(2,'0')).join('');
  return hex.replace(/^(.{8})(.{4})(.{4})(.{4})(.+)$/, '$1-$2-$3-$4-$5');
}

export function rankings(host, config, run, storage, finished) {
  const guest = storage.get('guest') || newID();
  storage.set('guest', guest);
  host.innerHTML = `
    <div class="tabs"><button>All time</button><button>Today</button><button>Daily</button></div>
    <p class="target"></p>
    <form><strong></strong><input aria-label="Public tag or initials" placeholder="Tag or initials" maxlength="12"
      required pattern="[A-Za-z0-9_]{1,12}" title="Use letters, numbers or underscores" autocomplete="off">
      <button class="link">Post score</button></form>
    <small role="status"></small><ol></ol>`;
  const form = host.querySelector('form'), input = form.querySelector('input');
  form.querySelector('strong').textContent = 'Your score · '+run.score.toLocaleString('en-US');
  const message = host.querySelector('small'), list = host.querySelector('ol');
  const tabs = [...host.querySelectorAll('.tabs button')];
  host.querySelector('.target').textContent = run.hit ? '✓ '+run.target+' ×2' : 'Mystery word · '+run.clue;
  input.value = storage.get('tag') || '';
  const canPost = finished && run.score > 0;
  form.hidden = !canPost || run.posted;
  const submit = form.querySelector('button');
  let request = 0, tabIndex = finished && run.challenge ? 2 : 0;
  async function refresh(post = false) {
    const seq = ++request;
    if (post && (tabIndex === 2) !== run.challenge) tabIndex = run.challenge ? 2 : 0;
    host.querySelector(".target").hidden = tabIndex !== 2;
    const payload = {guest,today:tabIndex !== 0,challenge:tabIndex === 2};
    const tag = input.value.toUpperCase();
    if (post) Object.assign(payload,{tag,round:run.roundID,day:run.day,moves:run.moves,score:run.score});
    tabs.forEach((tab,i)=>{
      tab.setAttribute('aria-pressed',i===tabIndex);
      tab.disabled = post;
    });
    submit.disabled = post;
    message.textContent = post ? 'Posting…' : 'Loading…';
    list.replaceChildren();
    try {
      const res = await fetch(config.url,{method:'POST',headers:{apikey:config.key,'Content-Type':'application/json'},
        body:JSON.stringify(payload),signal:AbortSignal.timeout(15000)});
      if (!res.ok) throw Error();
      const rows = await res.json();
      if (seq!==request) return;
      if (post) {
        storage.set('tag',tag);
        run.posted = form.hidden = true;
      }
      message.textContent = run.posted ? 'Posted · Best score per player' : canPost ?
        'Your tag and score will be public.' : 'Best score per player';
      if (!rows.length) {
        if (!canPost) message.textContent = '';
        list.innerHTML = '<li class="empty-ranks"><img src="assets/menu-cup.png" alt=""><strong>Claim first place</strong>Post a score at the end of a round.</li>';
      }
      for (const row of rows) {
        const li = document.createElement('li');
        if (row.mine) li.className = 'mine';
        for (const value of ['#'+row.rank,row.tag+(row.mine?' · You':''),row.score.toLocaleString('en-US')]) {
          const cell = document.createElement('span');
          cell.textContent = value;
          li.append(cell);
        }
        list.append(li);
      }
    } catch {
      if (seq===request) message.textContent = post ? 'Couldn’t post. Check your connection and retry.' : 'Offline · Tap a tab to retry.';
    } finally {
      if (seq===request) {
        submit.disabled=false;
        tabs.forEach(tab=>tab.disabled=false);
      }
    }
  }
  tabs.forEach((tab,i)=>tab.onclick=()=>{tabIndex=i;refresh()});
  form.onsubmit=e=>{e.preventDefault();if(!submit.disabled)refresh(true)};
  refresh();
}
