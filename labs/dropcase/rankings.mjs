export function newID() {
  if (crypto.randomUUID) return crypto.randomUUID();
  // A local network preview can lack randomUUID outside a secure context.
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  const hex = Array.from(bytes, b => b.toString(16).padStart(2,'0')).join('');
  return hex.replace(/^(.{8})(.{4})(.{4})(.{4})(.+)$/, '$1-$2-$3-$4-$5');
}

// Clear the old, player-entered tag when upgrading to generated aliases.
try { localStorage.removeItem('lettrix.tag'); } catch { /* Storage unavailable. */ }

export function rankings(host, config, run, storage, finished) {
  const guest = storage.get('guest') || newID();
  storage.set('guest', guest);
  const savedGuest = storage.get('guest') === guest;
  host.innerHTML = `
    <div class="tabs"><button>All time</button><button>Today</button><button>Daily</button></div>
    <p class="target"></p>
    <form><strong></strong><button aria-describedby="rank-privacy">Post score</button></form>
    <div class="rank-account">
      <strong>Playing as a guest</strong>
      <p id="rank-privacy">Scores you post appear under a generated alias. Use this browser to manage them.</p>
      <div><button class="link" data-rank-delete aria-describedby="rank-privacy">Delete scores</button>
        <button class="link" data-rank-privacy>Privacy</button>
        <a href="mailto:hello@steale.co">Support</a></div>
    </div>
    <small role="status"></small><button class="link rank-retry" hidden>Try again</button><ol></ol>
    <dialog class="rank-dialog" aria-labelledby="rank-privacy-title">
      <img src="assets/menu-info.png" alt="">
      <h2 id="rank-privacy-title">Privacy policy</h2>
      <p>Your personal best and word collection stay in this browser. Scores you choose to post appear in Rankings under a generated alias.</p>
      <p><a href="./release/privacy.html" target="_blank" rel="noopener">Read the full privacy policy</a></p>
      <form method="dialog"><button class="key red" autofocus>Done</button></form>
    </dialog>
    <dialog class="rank-dialog" aria-labelledby="rank-delete-title" aria-describedby="rank-delete-detail">
      <h2 id="rank-delete-title">Delete all scores?</h2>
      <p id="rank-delete-detail">This permanently removes this browser’s public ranking scores, including Daily Challenge results. Your personal best and word collection stay here.</p>
      <form method="dialog">
        <button class="key" value="cancel" autofocus>Keep scores</button>
        <button class="key red" value="delete">Delete scores</button>
      </form>
    </dialog>`;
  const form = host.querySelector('form');
  form.querySelector('strong').textContent = 'Your score · '+run.score.toLocaleString('en-US');
  const message = host.querySelector('small'), list = host.querySelector('ol');
  const retry = host.querySelector('.rank-retry');
  const tabs = [...host.querySelectorAll('.tabs button')];
  const target = host.querySelector('.target');
  target.textContent = run.hit ? '✓ '+run.target+' ×2' : 'Mystery word · '+run.clue;
  const canPost = finished && run.score > 0;
  form.hidden = !canPost || run.posted;
  const submit = form.querySelector('button');
  const remove = host.querySelector('[data-rank-delete]');
  const privacyDialog = host.querySelector('[aria-labelledby="rank-privacy-title"]');
  const deleteDialog = host.querySelector('[aria-labelledby="rank-delete-title"]');
  if (!savedGuest) {
    host.querySelector('#rank-privacy').textContent = 'Enable browser storage to post and manage guest scores.';
    remove.hidden = true;
  }
  let request = 0, tabIndex = finished && run.challenge ? 2 : 0;
  const send = payload => fetch(config.url, {
    method:'POST', headers:{apikey:config.key,'Content-Type':'application/json'},
    body:JSON.stringify(payload), signal:AbortSignal.timeout(15000)
  });
  async function refresh(action = 'view') {
    const post = action === 'post', deleting = action === 'delete';
    const seq = ++request;
    if (post && (tabIndex === 2) !== run.challenge) tabIndex = run.challenge ? 2 : 0;
    target.hidden = tabIndex !== 2;
    const payload = {guest,today:tabIndex !== 0,challenge:tabIndex === 2};
    if (post) Object.assign(payload,{tag:'PLAYER',round:run.roundID,day:run.day,moves:run.moves,score:run.score,wordSet:2});
    tabs.forEach((tab,i)=>{
      tab.setAttribute('aria-pressed',i===tabIndex);
      tab.disabled = post || deleting;
    });
    submit.disabled = remove.disabled = !savedGuest || post || deleting;
    retry.hidden = true;
    message.textContent = deleting ? 'Deleting scores…' : post ? 'Posting your score…' : 'Loading rankings…';
    list.replaceChildren();
    let deleted = false;
    try {
      if (deleting) {
        const confirmation = await send({guest,deleteScores:true});
        if (confirmation.status !== 200 || confirmation.headers.get('X-Dropcase-Deleted') !== '1') throw Error();
        const receipt = await confirmation.json();
        if (!Array.isArray(receipt) || receipt.length) throw Error();
        deleted = true;
      }
      const res = await send(payload);
      if (!res.ok) throw Error();
      const rows = await res.json();
      if (seq!==request) return;
      if (post) run.posted = form.hidden = true;
      const notice = deleted ? 'Guest scores deleted.' : post ? 'Score posted.' : '';
      message.textContent = [notice, rows.length ? 'Best score per player' : ''].filter(Boolean).join(' ');
      if (!rows.length) {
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
      if (seq!==request) return;
      if (deleted) message.textContent = 'Your scores were deleted. Reload to see the latest rankings.';
      else if (deleting) message.textContent = 'We couldn’t confirm that your scores were deleted. Try again or contact support.';
      else message.textContent = post ? 'Your score is still here. Tap Post score to try again.' : 'We couldn’t load the rankings.';
      retry.hidden = !deleted && (post || deleting);
    } finally {
      if (seq===request) {
        submit.disabled = remove.disabled = !savedGuest;
        tabs.forEach(tab=>tab.disabled=false);
      }
    }
  }
  tabs.forEach((tab,i)=>tab.onclick=()=>{tabIndex=i;refresh()});
  retry.onclick=()=>refresh();
  form.onsubmit=e=>{e.preventDefault();if(!submit.disabled && !form.hidden)refresh('post')};
  host.querySelector('[data-rank-privacy]').onclick=()=>privacyDialog.showModal();
  remove.onclick=()=>{
    if (remove.disabled) return;
    deleteDialog.returnValue = '';
    deleteDialog.showModal();
  };
  deleteDialog.onclose=()=>{
    if (deleteDialog.returnValue === 'delete' && !remove.disabled && host.contains(deleteDialog)) refresh('delete');
  };
  refresh();
}
