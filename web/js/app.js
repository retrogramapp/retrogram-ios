import { api, DEMO } from './api.js';
import { APP_NAME, TAGLINE } from './config.js';
import { FILTERS, loadImage, renderSquare, canvasToBlob, cropRect } from './filters.js';

// ---------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------
const $view = document.getElementById('view');
const $ = (sel, root = document) => root.querySelector(sel);

const esc = s => String(s ?? '').replace(/[&<>"']/g, c =>
  ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

const DEFAULT_AVATAR = 'data:image/svg+xml;utf8,' + encodeURIComponent(
  '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 40 40"><rect width="40" height="40" fill="#dbdbdb"/>' +
  '<circle cx="20" cy="15" r="7" fill="#fff"/><path d="M6 38c1-8 7-12 14-12s13 4 14 12z" fill="#fff"/></svg>');

const avatar = (u, size = 32) =>
  `<img class="avatar" width="${size}" height="${size}" src="${esc(u?.avatar_url || DEFAULT_AVATAR)}" alt="">`;

const userLink = u => `<a class="uname" href="#/u/${esc(u.username)}">${esc(u.username)}</a>`;

function timeAgo(iso) {
  const s = Math.max(1, (Date.now() - new Date(iso)) / 1000);
  if (s < 60) return `${Math.floor(s)}s`;
  if (s < 3600) return `${Math.floor(s / 60)}m`;
  if (s < 86400) return `${Math.floor(s / 3600)}h`;
  if (s < 604800) return `${Math.floor(s / 86400)}d`;
  return `${Math.floor(s / 604800)}w`;
}

// Escapes text, then turns @mentions into profile links and styles #tags.
function richText(text) {
  return esc(text)
    .replace(/@([a-z0-9_.]{3,30})/gi, (_, u) => `<a href="#/u/${u.toLowerCase()}">@${u}</a>`)
    .replace(/(^|\s)#(\w+)/g, '$1<span class="tag">#$2</span>');
}

const plural = (n, word) => `${n.toLocaleString()} ${word}${n === 1 ? '' : 's'}`;
const spinner = () => '<div class="spinner" aria-label="Loading"></div>';
const errorBox = msg => `<div class="empty"><h3>Something went wrong</h3><p>${esc(msg)}</p></div>`;

function toast(msg) {
  const t = $('#toast');
  t.textContent = msg;
  t.classList.add('show');
  clearTimeout(toast._t);
  toast._t = setTimeout(() => t.classList.remove('show'), 2400);
}

const ICON = {
  // Glossy icons use the shared gradients defined in index.html.
  heart: `<svg viewBox="0 0 24 24"><path class="ic-main" d="M12 21.3s-7.7-4.7-9.8-9.5C.6 8.1 2.8 3.7 7 3.7c2.3 0 3.8 1.2 5 3 1.2-1.8 2.7-3 5-3 4.2 0 6.4 4.4 4.8 8.1-2.1 4.8-9.8 9.5-9.8 9.5z"/><path class="ic-gloss" d="M4.3 9.2C4.6 6.9 6 5.6 7.6 5.6c1.8 0 3 1.2 4.4 3.1 1.4-1.9 2.6-3.1 4.4-3.1 1.6 0 3 1.3 3.3 3.6-2.6-1-12.8-1-15.4 0z"/></svg>`,
  heartPlain: '<svg viewBox="0 0 24 24"><path d="M12 21.3s-7.7-4.7-9.8-9.5C.6 8.1 2.8 3.7 7 3.7c2.3 0 3.8 1.2 5 3 1.2-1.8 2.7-3 5-3 4.2 0 6.4 4.4 4.8 8.1-2.1 4.8-9.8 9.5-9.8 9.5z"/></svg>',
  comment: `<svg viewBox="0 0 24 24"><path class="ic-main" d="M12 3C6.2 3 1.8 6.6 1.8 11.1c0 2.5 1.4 4.7 3.6 6.2L4.3 21.4l4.6-2.5c1 .2 2 .3 3.1.3 5.8 0 10.2-3.6 10.2-8.1S17.8 3 12 3z"/><path class="ic-gloss" d="M4.2 10.4C4.9 7.3 8 5.2 12 5.2s7.1 2.1 7.8 5.2c-3.2-1.3-12.4-1.3-15.6 0z"/></svg>`,
  dots: `<svg viewBox="0 0 24 24"><circle class="ic-main" cx="5" cy="12" r="2.4"/><circle class="ic-main" cx="12" cy="12" r="2.4"/><circle class="ic-main" cx="19" cy="12" r="2.4"/></svg>`,
  camera: '<svg viewBox="0 0 24 24"><path class="ic-main" fill-rule="evenodd" d="M8.6 4.3h6.8l1.6 2.6H20a2.1 2.1 0 0 1 2.1 2.1v10.2a2.1 2.1 0 0 1-2.1 2.1H4a2.1 2.1 0 0 1-2.1-2.1V9a2.1 2.1 0 0 1 2.1-2.1h3zM12 8.1a5.4 5.4 0 1 0 0 10.8 5.4 5.4 0 0 0 0-10.8zM17.3 8.6h2.6v1.7h-2.6z"/><circle class="ic-main" cx="12" cy="13.5" r="3.7"/><path class="ic-gloss" d="M3.6 9.2A1.4 1.4 0 0 1 5 7.8h14a1.4 1.4 0 0 1 1.4 1.4v2.2c-4.9-1.3-12-1.3-16.8 0z"/><ellipse cx="10.7" cy="12.2" rx="1.3" ry=".85" fill="#fff" opacity=".6"/></svg>',
};

// ---------------------------------------------------------------
// Light / dark mode
// ---------------------------------------------------------------
const THEME_KEY = 'retrogram-theme';
const darkQuery = window.matchMedia('(prefers-color-scheme: dark)');
const themePref = () => { try { return localStorage.getItem(THEME_KEY) || 'auto'; } catch { return 'auto'; } };

function applyTheme() {
  const pref = themePref();
  const dark = pref === 'dark' || (pref === 'auto' && darkQuery.matches);
  document.documentElement.dataset.theme = dark ? 'dark' : 'light';
}

function setTheme(pref) {
  try { localStorage.setItem(THEME_KEY, pref); } catch { /* private mode: still apply for now */ }
  applyTheme();
}

// Follow the phone's setting live while on Auto.
darkQuery.addEventListener('change', () => { if (themePref() === 'auto') applyTheme(); });

// ---------------------------------------------------------------
// Router
// ---------------------------------------------------------------
let current = 0;          // increases on every navigation
let routedAs = null;      // user id the current screen was built for
const postCache = new Map();

// Puts HTML on screen unless the user has already navigated away.
function paint(token, html) {
  if (token !== current) return false;
  $view.innerHTML = html;
  $view.classList.remove('enter'); void $view.offsetWidth; $view.classList.add('enter');
  return true;
}

const go = path => {
  if (location.hash === '#' + path) route();
  else location.hash = path;
};

const routes = [
  [/^\/$/, viewFeed],
  [/^\/explore$/, viewExplore],
  [/^\/activity$/, viewActivity],
  [/^\/new$/, viewNew],
  [/^\/edit$/, viewEdit],
  [/^\/u\/([^/]+)$/, viewProfile],
  [/^\/u\/([^/]+)\/(followers|following)$/, viewFollowList],
  [/^\/p\/([^/]+)$/, viewPost],
  [/^\/login$/, viewLogin],
  [/^\/signup$/, viewSignup],
];

async function route() {
  let path = location.hash.slice(1) || '/';
  if (!path.startsWith('/')) path = '/';
  const me = api.currentUser();
  routedAs = me?.id || null;
  const isAuthPage = path === '/login' || path === '/signup';
  if (!me && !isAuthPage) return go('/login');
  if (me && isAuthPage) return go('/');

  document.body.classList.toggle('auth-page', isAuthPage);
  updateChrome(path, me);

  const token = ++current;
  for (const [re, fn] of routes) {
    const m = path.match(re);
    if (!m) continue;
    window.scrollTo(0, 0);
    try {
      await fn(token, ...m.slice(1).map(decodeURIComponent));
    } catch (e) {
      console.error(e);
      paint(token, errorBox(e.message || String(e)));
    }
    return;
  }
  paint(token, '<div class="empty"><h3>Page not found</h3><p><a href="#/">Go home</a></p></div>');
}

const TITLES = [
  [/^\/explore$/, 'Explore'], [/^\/new$/, 'Share'], [/^\/activity$/, 'Activity'],
  [/^\/edit$/, 'Edit Profile'], [/^\/p\//, 'Photo'],
  [/^\/u\/[^/]+\/followers$/, 'Followers'], [/^\/u\/[^/]+\/following$/, 'Following'],
  [/^\/u\/([^/]+)$/, m => m[1]],
];

function updateChrome(path, me) {
  const roots = ['/', '/explore', '/new', '/activity'];
  const isMyProfile = me && path === `/u/${me.username}`;
  $('#back-btn').hidden = roots.includes(path) || isMyProfile;

  // Logo on the home feed, a plain title everywhere else.
  let title = null;
  for (const [re, t] of TITLES) {
    const m = path.match(re);
    if (m) { title = typeof t === 'function' ? decodeURIComponent(t(m)) : t; break; }
  }
  $('#top-logo').hidden = !!title;
  $('#top-title').hidden = !title;
  $('#top-title').textContent = title || '';

  document.querySelectorAll('.tabbar a').forEach(a => a.classList.remove('active'));
  if (!me) return;
  $('#tab-profile').href = `#/u/${me.username}`;
  const active = path === '/' ? '#tab-home' : path === '/explore' ? '#tab-explore'
    : path === '/new' ? '#tab-new' : path === '/activity' ? '#tab-activity'
    : isMyProfile || path === '/edit' ? '#tab-profile' : null;
  if (active) $(active).classList.add('active');
  if (path === '/') checkActivity();
}

// Shows a dot on the Activity tab when there's something new.
const seenKey = () => `retrogram-activity-seen-${api.currentUser()?.id}`;
async function checkActivity() {
  try {
    const items = await api.getActivity();
    const seen = localStorage.getItem(seenKey()) || '';
    $('#activity-dot').hidden = !(items[0] && items[0].created_at > seen);
  } catch { /* not important */ }
}

// ---------------------------------------------------------------
// Post card
// ---------------------------------------------------------------
function likeLine(n) {
  return n === 0 ? '<span class="muted">Be the first to like this</span>' : `${ICON.heart} ${plural(n, 'like')}`;
}

function postCard(p, { full = false } = {}) {
  postCache.set(p.id, p);
  const me = api.currentUser();
  const mine = me && p.user.id === me.id;
  return `
  <article class="post" data-id="${esc(p.id)}">
    <header class="post-head">
      <a href="#/u/${esc(p.user.username)}" class="post-user">${avatar(p.user, 32)}<b>${esc(p.user.username)}</b></a>
      <span class="ago">${timeAgo(p.created_at)}</span>
    </header>
    <div class="post-img" data-action="tap">
      <img src="${esc(p.image_url)}" alt="${esc(p.caption || 'Photo')}" loading="lazy">
      <div class="burst">${ICON.heartPlain}</div>
    </div>
    <div class="post-actions">
      <button class="act like ${p.liked_by_me ? 'on' : ''}" data-action="like" aria-label="Like">${ICON.heart}</button>
      <a class="act" href="#/p/${esc(p.id)}" data-action="comment" aria-label="Comment">${ICON.comment}</a>
      ${mine ? `<button class="act right" data-action="delete-post" aria-label="Delete">${ICON.dots}</button>` : ''}
    </div>
    <div class="post-meta">
      <div class="likes">${likeLine(p.like_count)}</div>
      ${p.caption ? `<p class="caption">${userLink(p.user)} ${richText(p.caption)}</p>` : ''}
      ${!full && p.comment_count > 0
        ? `<a class="view-comments" href="#/p/${esc(p.id)}">View all ${plural(p.comment_count, 'comment')}</a>` : ''}
    </div>
  </article>`;
}

async function toggleLike(article, forceOn = false) {
  const id = article.dataset.id;
  const p = postCache.get(id);
  if (!p) return;
  if (forceOn && p.liked_by_me) return;
  const on = !p.liked_by_me;
  p.liked_by_me = on;
  p.like_count += on ? 1 : -1;
  $('.like', article).classList.toggle('on', on);
  $('.likes', article).innerHTML = likeLine(p.like_count);
  try {
    await (on ? api.like(id) : api.unlike(id));
  } catch (e) {
    p.liked_by_me = !on;
    p.like_count += on ? -1 : 1;
    $('.like', article).classList.toggle('on', !on);
    $('.likes', article).innerHTML = likeLine(p.like_count);
    toast(e.message);
  }
}

// Double-tap (or double-click) a photo to like it.
let lastTap = { el: null, t: 0 };
$view.addEventListener('pointerup', e => {
  const img = e.target.closest('[data-action="tap"]');
  if (!img) return;
  const now = Date.now();
  if (lastTap.el === img && now - lastTap.t < 320) {
    const burst = $('.burst', img);
    burst.classList.remove('go'); void burst.offsetWidth; burst.classList.add('go');
    toggleLike(img.closest('.post'), true);
    lastTap = { el: null, t: 0 };
  } else {
    lastTap = { el: img, t: now };
  }
});

$view.addEventListener('click', async e => {
  const btn = e.target.closest('[data-action]');
  if (!btn) return;
  const action = btn.dataset.action;
  const article = btn.closest('.post');

  if (action === 'like') toggleLike(article);

  if (action === 'comment' && location.hash === `#/p/${article.dataset.id}`) {
    e.preventDefault();
    $('#comment-input')?.focus();
  }

  if (action === 'delete-post') {
    if (!confirm('Delete this photo? This can’t be undone.')) return;
    try {
      await api.deletePost(article.dataset.id);
      toast('Photo deleted');
      go(`/u/${api.currentUser().username}`);
    } catch (err) { toast(err.message); }
  }

  if (action === 'delete-comment') {
    const li = btn.closest('li');
    try {
      await api.deleteComment(li.dataset.id);
      li.remove();
    } catch (err) { toast(err.message); }
  }
});

// ---------------------------------------------------------------
// Screens
// ---------------------------------------------------------------
async function viewFeed(t) {
  paint(t, spinner());
  const posts = await api.getFeed();
  paint(t, posts.length ? posts.map(p => postCard(p)).join('') : `
    <div class="empty">
      <div class="empty-icon">${ICON.camera}</div>
      <h3>Welcome to ${esc(APP_NAME)}</h3>
      <p>Follow people to see their photos here, or share your own.</p>
      <p><a class="btn" href="#/explore">Find people</a> <a class="btn blue" href="#/new">Share a photo</a></p>
    </div>`);
}

async function viewPost(t, id) {
  paint(t, spinner());
  const p = await api.getPost(id);
  if (!p) return paint(t, '<div class="empty"><h3>This photo isn’t available</h3><p>It may have been deleted.</p></div>');
  const comments = await api.getComments(id);
  const me = api.currentUser();
  if (!paint(t, `
    ${postCard(p, { full: true })}
    <section class="comments">
      <ul id="comment-list">${comments.map(c => commentItem(c, me, p)).join('')}</ul>
      <form id="comment-form" class="comment-form">
        ${avatar(me, 28)}
        <input id="comment-input" maxlength="500" placeholder="Add a comment…" autocomplete="off">
        <button class="link-btn" type="submit">Post</button>
      </form>
    </section>`)) return;

  $('#comment-form').addEventListener('submit', async e => {
    e.preventDefault();
    const input = $('#comment-input');
    const body = input.value.trim();
    if (!body) return;
    input.disabled = true;
    try {
      const c = await api.addComment(id, body);
      $('#comment-list').insertAdjacentHTML('beforeend', commentItem(c, me, p));
      input.value = '';
      p.comment_count++;
    } catch (err) { toast(err.message); }
    input.disabled = false;
    input.focus();
  });
}

function commentItem(c, me, post) {
  const canDelete = me && (c.user.id === me.id || post.user.id === me.id);
  return `<li data-id="${esc(c.id)}">
    <a href="#/u/${esc(c.user.username)}">${avatar(c.user, 28)}</a>
    <p>${userLink(c.user)} ${richText(c.body)}<span class="ago">${timeAgo(c.created_at)}</span></p>
    ${canDelete ? '<button class="x" data-action="delete-comment" aria-label="Delete comment">×</button>' : ''}
  </li>`;
}

async function viewProfile(t, username) {
  paint(t, spinner());
  const prof = await api.getProfile(username);
  if (!prof) return paint(t, '<div class="empty"><h3>User not found</h3><p>That account doesn’t exist.</p></div>');
  const posts = await api.getUserPosts(prof.id);
  const me = api.currentUser();
  const mine = me.id === prof.id;
  const btn = mine
    ? '<a class="btn wide" href="#/edit">Edit Your Profile</a>'
    : `<button id="follow-btn" class="btn wide ${prof.is_following ? 'green' : 'blue'}">${prof.is_following ? '✓ Following' : '+ Follow'}</button>`;

  if (!paint(t, `
    <section class="profile-head">
      ${avatar(prof, 86)}
      <div class="profile-right">
        <div class="stats">
          <div><b>${prof.post_count}</b><span>posts</span></div>
          <a href="#/u/${esc(prof.username)}/followers"><b id="follower-count">${prof.follower_count}</b><span>followers</span></a>
          <a href="#/u/${esc(prof.username)}/following"><b>${prof.following_count}</b><span>following</span></a>
        </div>
        ${btn}
      </div>
    </section>
    <section class="profile-bio">
      <b>${esc(prof.full_name || prof.username)}</b>
      ${prof.bio ? `<p>${richText(prof.bio)}</p>` : ''}
    </section>
    ${posts.length ? grid(posts) : `<div class="empty small">
      ${mine ? `<p>Share your first photo.</p><p><a class="btn blue" href="#/new">Share a photo</a></p>` : '<p>No posts yet.</p>'}
    </div>`}`)) return;

  const fb = $('#follow-btn');
  if (fb) fb.addEventListener('click', async () => {
    fb.disabled = true;
    const was = prof.is_following;
    try {
      await (was ? api.unfollow(prof.id) : api.follow(prof.id));
      prof.is_following = !was;
      prof.follower_count += was ? -1 : 1;
      fb.className = `btn wide ${prof.is_following ? 'green' : 'blue'}`;
      fb.textContent = prof.is_following ? '✓ Following' : '+ Follow';
      $('#follower-count').textContent = prof.follower_count;
    } catch (e) { toast(e.message); }
    fb.disabled = false;
  });
}

const grid = posts => `<div class="grid">${posts.map(p =>
  `<a href="#/p/${esc(p.id)}"><img src="${esc(p.image_url)}" alt="" loading="lazy"></a>`).join('')}</div>`;

const userRow = u => `<a class="user-row" href="#/u/${esc(u.username)}">${avatar(u, 40)}
  <span><b>${esc(u.username)}</b><small>${esc(u.full_name || '')}</small></span></a>`;

async function viewFollowList(t, username, which) {
  paint(t, spinner());
  const prof = await api.getProfile(username);
  if (!prof) return paint(t, '<div class="empty"><h3>User not found</h3></div>');
  const list = which === 'followers' ? await api.getFollowers(prof.id) : await api.getFollowing(prof.id);
  paint(t, `<h2 class="page-title">${which === 'followers' ? 'Followers' : 'Following'}</h2>
    <div class="list">${list.length ? list.map(userRow).join('')
      : `<div class="empty small"><p>${which === 'followers' ? 'No followers yet.' : 'Not following anyone yet.'}</p></div>`}</div>`);
}

async function viewActivity(t) {
  paint(t, spinner());
  const items = await api.getActivity();
  try { localStorage.setItem(seenKey(), items[0]?.created_at || new Date().toISOString()); } catch {}
  $('#activity-dot').hidden = true;
  const row = i => {
    const who = userLink(i.user);
    const text = i.type === 'like' ? `${who} liked your photo.`
      : i.type === 'comment' ? `${who} commented: ${richText(i.body)}`
      : `${who} started following you.`;
    const right = i.post
      ? `<a href="#/p/${esc(i.post.id)}"><img class="thumb" src="${esc(i.post.image_url)}" alt=""></a>`
      : '';
    return `<div class="activity-row">
      <a href="#/u/${esc(i.user.username)}">${avatar(i.user, 36)}</a>
      <p>${text} <span class="ago">${timeAgo(i.created_at)}</span></p>${right}</div>`;
  };
  paint(t, `<h2 class="page-title">News</h2><div class="list">${items.length ? items.map(row).join('')
    : '<div class="empty small"><p>When people like or comment on your photos, or follow you, you’ll see it here.</p></div>'}</div>`);
}

async function viewExplore(t) {
  paint(t, spinner());
  const posts = await api.getExplore();
  if (!paint(t, `
    <div class="search"><input id="search" type="search" placeholder="Search people" autocomplete="off"></div>
    <div id="results" class="list" hidden></div>
    <div id="explore-grid">${posts.length ? grid(posts) : '<div class="empty small"><p>No photos yet. Be the first!</p></div>'}</div>`)) return;

  const input = $('#search'), results = $('#results'), gridEl = $('#explore-grid');
  let timer;
  input.addEventListener('input', () => {
    clearTimeout(timer);
    timer = setTimeout(async () => {
      const q = input.value.trim();
      if (!q) { results.hidden = true; gridEl.hidden = false; return; }
      const users = await api.searchUsers(q);
      if (input.value.trim() !== q) return;
      results.innerHTML = users.length ? users.map(userRow).join('') : '<div class="empty small"><p>No matches.</p></div>';
      results.hidden = false; gridEl.hidden = true;
    }, 250);
  });
}

async function viewNew(t) {
  let source = null, filter = 'normal';
  const crop = { zoom: 1, x: 0.5, y: 0.5 };
  paint(t, `
    <div class="new-post">
      <label class="picker" id="picker">
        <input type="file" id="file" accept="image/*" hidden>
        <div class="empty-icon">${ICON.camera}</div>
        <b>Choose a photo</b>
        <span class="muted">Drag to frame it, pick a filter, and share.</span>
      </label>
      <div id="editor" hidden>
        <div class="crop-wrap" id="crop-wrap">
          <canvas id="preview" width="600" height="600"></canvas>
          <div class="crop-grid"></div>
        </div>
        <div class="zoom-row">Zoom <input type="range" id="zoom" min="1" max="3" step="0.01" value="1"></div>
        <div class="filters" id="filters"></div>
        <textarea id="caption" maxlength="2200" placeholder="Write a caption…"></textarea>
        <div class="row">
          <button class="btn" id="change">Change photo</button>
          <button class="btn primary" id="share">Share</button>
        </div>
      </div>
    </div>`);

  const fileInput = $('#file');
  let raf = 0;
  const draw = () => {
    cancelAnimationFrame(raf);
    raf = requestAnimationFrame(() => {
      const c = renderSquare(source, 600, filter, crop);
      $('#preview').getContext('2d').drawImage(c, 0, 0);
    });
  };

  const buildFilterStrip = () => {
    const strip = $('#filters');
    strip.innerHTML = '';
    for (const [key, f] of Object.entries(FILTERS)) {
      const b = document.createElement('button');
      b.className = 'filter' + (key === filter ? ' on' : '');
      b.dataset.filter = key;
      b.append(renderSquare(source, 120, key, crop));
      b.insertAdjacentHTML('beforeend', `<span>${f.label}</span>`);
      strip.append(b);
    }
  };

  fileInput.addEventListener('change', async () => {
    const file = fileInput.files[0];
    if (!file) return;
    try { source = await loadImage(file); }
    catch (e) { return toast(e.message); }
    filter = 'normal';
    Object.assign(crop, { zoom: 1, x: 0.5, y: 0.5 });
    $('#zoom').value = 1;
    $('#picker').hidden = true;
    $('#editor').hidden = false;
    draw();
    buildFilterStrip();
  });

  // Drag to move the photo inside the square.
  const wrap = $('#crop-wrap');
  let drag = null;
  wrap.addEventListener('pointerdown', e => {
    if (!source) return;
    drag = { x: e.clientX, y: e.clientY };
    wrap.setPointerCapture(e.pointerId);
    wrap.classList.add('dragging');
  });
  wrap.addEventListener('pointermove', e => {
    if (!drag) return;
    const { s } = cropRect(source, crop);
    const scale = s / wrap.clientWidth;           // source pixels per screen pixel
    crop.x -= ((e.clientX - drag.x) * scale) / source.width;
    crop.y -= ((e.clientY - drag.y) * scale) / source.height;
    // keep the center where the square stays inside the photo
    const r = cropRect(source, crop);
    crop.x = (r.sx + r.s / 2) / source.width;
    crop.y = (r.sy + r.s / 2) / source.height;
    drag = { x: e.clientX, y: e.clientY };
    draw();
  });
  const endDrag = () => {
    if (!drag) return;
    drag = null;
    wrap.classList.remove('dragging');
    buildFilterStrip();
  };
  wrap.addEventListener('pointerup', endDrag);
  wrap.addEventListener('pointercancel', endDrag);

  $('#zoom').addEventListener('input', e => { crop.zoom = +e.target.value; draw(); });
  $('#zoom').addEventListener('change', buildFilterStrip);

  $('#filters').addEventListener('click', e => {
    const b = e.target.closest('.filter');
    if (!b) return;
    filter = b.dataset.filter;
    document.querySelectorAll('.filter').forEach(x => x.classList.toggle('on', x === b));
    draw();
  });

  $('#change').addEventListener('click', () => fileInput.click());

  $('#share').addEventListener('click', async e => {
    const btn = e.currentTarget;
    btn.disabled = true; btn.textContent = 'Sharing…';
    try {
      const blob = await canvasToBlob(renderSquare(source, 1080, filter, crop));
      const id = await api.createPost({ blob, caption: $('#caption').value.trim(), filter });
      toast('Shared!');
      go(`/p/${id}`);
    } catch (err) {
      toast(err.message);
      btn.disabled = false; btn.textContent = 'Share';
    }
  });
}

async function viewEdit(t) {
  const me = api.currentUser();
  let avatarBlob = null;
  paint(t, `
    <form class="card form" id="edit-form">
      <div class="avatar-edit">
        <span id="avatar-preview">${avatar(me, 86)}</span>
        <label class="link-btn">Change profile photo<input type="file" id="avatar-file" accept="image/*" hidden></label>
      </div>
      <label>Username<input value="${esc(me.username)}" disabled></label>
      <label>Name<input id="full-name" maxlength="60" value="${esc(me.full_name || '')}"></label>
      <label>Bio<textarea id="bio" maxlength="150" rows="3">${esc(me.bio || '')}</textarea></label>
      <button class="btn blue wide" type="submit">Save</button>
    </form>
    <div class="card form">
      <div class="label" id="appearance-label">Appearance
        <div class="segmented" role="group" aria-labelledby="appearance-label" id="appearance">
          <button type="button" data-theme="auto">Auto</button>
          <button type="button" data-theme="light">Light</button>
          <button type="button" data-theme="dark">Dark</button>
        </div>
      </div>
    </div>
    <div class="card form">
      <button class="btn wide" id="logout">Log out</button>
      ${DEMO ? '<button class="btn wide" id="reset-demo">Reset demo data</button>' : ''}
    </div>`);

  $('#avatar-file').addEventListener('change', async e => {
    const f = e.target.files[0];
    if (!f) return;
    const c = renderSquare(await loadImage(f), 320, 'normal');
    avatarBlob = await canvasToBlob(c, 0.9);
    $('#avatar-preview').innerHTML = `<img class="avatar" width="86" height="86" src="${c.toDataURL('image/jpeg')}" alt="">`;
  });

  $('#edit-form').addEventListener('submit', async e => {
    e.preventDefault();
    const btn = $('button[type=submit]', e.target);
    btn.disabled = true;
    try {
      await api.updateProfile({ fullName: $('#full-name').value.trim(), bio: $('#bio').value.trim(), avatarBlob });
      toast('Profile saved');
      go(`/u/${me.username}`);
    } catch (err) { toast(err.message); btn.disabled = false; }
  });

  const markTheme = () => document.querySelectorAll('#appearance button').forEach(b =>
    b.setAttribute('aria-pressed', String(b.dataset.theme === themePref())));
  markTheme();
  $('#appearance').addEventListener('click', e => {
    const b = e.target.closest('button[data-theme]');
    if (!b) return;
    setTheme(b.dataset.theme);
    markTheme();
  });

  $('#logout').addEventListener('click', async () => { await api.signOut(); go('/login'); });
  $('#reset-demo')?.addEventListener('click', () => {
    if (!confirm('Erase all demo accounts and posts in this browser?')) return;
    localStorage.removeItem('retrogram-demo-v1');
    location.hash = '';
    location.reload();
  });
}

function authShell(inner) {
  return `<div class="auth">
    <img class="auth-icon for-light" src="img/icon-light.svg" alt="" width="112" height="112">
    <img class="auth-icon for-dark" src="img/icon.svg" alt="" width="112" height="112">
    <h1 class="logo big"><span class="wordmark big" role="img" aria-label="${esc(APP_NAME)}"></span></h1>
    <p class="tagline">${esc(TAGLINE)}</p>
    ${inner}
  </div>`;
}

async function viewLogin(t) {
  paint(t, authShell(`
    <form id="login" class="auth-form">
      <input id="email" type="email" placeholder="Email" autocomplete="email" required>
      <input id="password" type="password" placeholder="Password" autocomplete="current-password" required>
      <button class="btn primary auth-btn" type="submit">Log In</button>
      <p class="err" id="err"></p>
    </form>
    <p class="switch">Don’t have an account? <a href="#/signup">Sign up</a></p>
    ${DEMO ? '<p class="hint">Demo: try <b>sunny.days@demo.local</b> / <b>demo</b></p>' : ''}`));

  $('#login').addEventListener('submit', async e => {
    e.preventDefault();
    const btn = $('button', e.target);
    btn.disabled = true; $('#err').textContent = '';
    try {
      await api.signIn({ email: $('#email').value.trim(), password: $('#password').value });
      if (location.hash !== '#/') go('/');
    } catch (err) {
      $('#err').textContent = err.message;
      btn.disabled = false;
    }
  });
}

async function viewSignup(t) {
  paint(t, authShell(`
    <form id="signup" class="auth-form">
      <input id="email" type="email" placeholder="Email" autocomplete="email" required>
      <input id="full-name" placeholder="Full name" maxlength="60" autocomplete="name">
      <input id="username" placeholder="Username" maxlength="30" autocomplete="username" required
             autocapitalize="none" spellcheck="false">
      <input id="password" type="password" placeholder="Password (6+ characters)" minlength="6"
             autocomplete="new-password" required>
      <button class="btn primary auth-btn" type="submit">Sign Up</button>
      <p class="err" id="err"></p>
    </form>
    <p class="switch">Have an account? <a href="#/login">Log in</a></p>`));

  const u = $('#username');
  u.addEventListener('input', () => { u.value = u.value.toLowerCase().replace(/[^a-z0-9_.]/g, ''); });

  $('#signup').addEventListener('submit', async e => {
    e.preventDefault();
    const err = $('#err'), btn = $('button', e.target);
    err.textContent = '';
    const username = u.value;
    if (!/^[a-z0-9_.]{3,30}$/.test(username)) {
      err.textContent = 'Usernames are 3–30 characters: letters, numbers, periods and underscores.';
      return;
    }
    btn.disabled = true;
    try {
      const email = $('#email').value.trim();
      const res = await api.signUp({
        email, password: $('#password').value, username, fullName: $('#full-name').value.trim(),
      });
      if (res.needsConfirm) {
        paint(current, authShell(`<div class="auth-form"><p class="confirm">
          Almost done! We sent a link to <b>${esc(email)}</b>. Click it to confirm your account, then log in.</p>
          <a class="btn primary auth-btn" href="#/login">Back to log in</a></div>`));
      } else if (location.hash !== '#/') go('/');
    } catch (ex) {
      err.textContent = ex.message;
      btn.disabled = false;
    }
  });
}

// ---------------------------------------------------------------
// Start up
// ---------------------------------------------------------------
(async function start() {
  applyTheme();
  document.title = `${APP_NAME}: ${TAGLINE}`;
  document.querySelectorAll('.app-name').forEach(el => { el.textContent = APP_NAME; });
  $('#back-btn').addEventListener('click', () => history.length > 1 ? history.back() : go('/'));
  if (DEMO) $('#demo-banner').hidden = false;

  $view.innerHTML = spinner();
  try {
    await api.init();
  } catch (e) {
    console.error(e);
    $view.innerHTML = errorBox('Couldn’t connect to the server. Check your Supabase settings in js/config.js. (' + e.message + ')');
    return;
  }
  api.onAuthChange(u => { if ((u?.id || null) !== routedAs) route(); });
  window.addEventListener('hashchange', route);
  route();
})();
