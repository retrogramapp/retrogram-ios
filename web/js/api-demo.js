// DEMO MODE backend: saves everything in this browser's localStorage.
// Same functions as api-supabase.js, so the app can't tell the difference.
// Nothing here is shared with anyone. Add Supabase keys to go live.

const KEY = 'retrogram-demo-v1';
let db = load();
let me = null;
const listeners = [];

function load() {
  try { return JSON.parse(localStorage.getItem(KEY)) || null; } catch { return null; }
}
function save() {
  try { localStorage.setItem(KEY, JSON.stringify(db)); }
  catch { throw new Error('Demo storage is full. Delete a few posts, or connect Supabase.'); }
}
const uid = () => (crypto.randomUUID ? crypto.randomUUID() : String(Math.random()).slice(2));
const ago = mins => new Date(Date.now() - mins * 60000).toISOString();
const pub = u => u && ({ id: u.id, username: u.username, full_name: u.full_name, avatar_url: u.avatar_url });
const userById = id => db.users.find(u => u.id === id);
const wait = () => new Promise(r => setTimeout(r, 80));

function blobToDataURL(blob) {
  return new Promise((res, rej) => {
    const fr = new FileReader();
    fr.onload = () => res(fr.result);
    fr.onerror = rej;
    fr.readAsDataURL(blob);
  });
}

// Shrinks images so demo storage doesn't fill up too fast.
async function shrink(blob, size) {
  const bmp = await createImageBitmap(blob);
  const c = document.createElement('canvas');
  c.width = c.height = size;
  c.getContext('2d').drawImage(bmp, 0, 0, size, size);
  return c.toDataURL('image/jpeg', 0.8);
}

// Simple generated "photos" for the sample accounts.
function art(seed, size = 480) {
  const c = document.createElement('canvas');
  c.width = c.height = size;
  const x = c.getContext('2d');
  const palettes = [
    ['#f6d365', '#fda085', '#7a3e2e'], ['#89f7fe', '#66a6ff', '#1b3a5c'],
    ['#fbc2eb', '#a6c1ee', '#4a3b6b'], ['#d4fc79', '#96e6a1', '#2f5d3a'],
    ['#ffecd2', '#fcb69f', '#6b4423'], ['#a1c4fd', '#c2e9fb', '#2c3e50'],
    ['#ff9a9e', '#fecfef', '#7b2d42'], ['#f093fb', '#f5576c', '#3d1838'],
    ['#43e97b', '#38f9d7', '#11423a'],
  ];
  const [a, b, d] = palettes[seed % palettes.length];
  const g = x.createLinearGradient(0, 0, 0, size);
  g.addColorStop(0, a); g.addColorStop(1, b);
  x.fillStyle = g; x.fillRect(0, 0, size, size);
  x.fillStyle = 'rgba(255,255,255,0.85)';
  x.beginPath(); x.arc(size * (0.3 + (seed % 3) * 0.2), size * 0.35, size * 0.12, 0, Math.PI * 2); x.fill();
  x.fillStyle = d;
  x.beginPath(); x.moveTo(0, size);
  for (let i = 0; i <= 6; i++) {
    x.lineTo((size / 6) * i, size * (0.62 + 0.12 * Math.sin(seed * 1.7 + i * 1.3)));
  }
  x.lineTo(size, size); x.closePath(); x.fill();
  return c.toDataURL('image/jpeg', 0.75);
}

function avatarArt(seed, letter) {
  const c = document.createElement('canvas');
  c.width = c.height = 120;
  const x = c.getContext('2d');
  x.fillStyle = ['#d96c4f', '#4f86d9', '#6fae5a', '#a65bc4'][seed % 4];
  x.fillRect(0, 0, 120, 120);
  x.fillStyle = '#fff'; x.font = 'bold 60px Helvetica, Arial'; x.textAlign = 'center'; x.textBaseline = 'middle';
  x.fillText(letter.toUpperCase(), 60, 64);
  return c.toDataURL('image/jpeg', 0.85);
}

function seed() {
  const people = [
    ['sunny.days', 'Sunny Rivera', 'chasing golden hour ☀️'],
    ['mike_shoots', 'Mike Chen', 'film nerd. 35mm forever.'],
    ['coffee.and.film', 'Jess Park', 'coffee first, photos second'],
  ];
  const users = people.map(([username, full_name, bio], i) => ({
    id: uid(), username, full_name, bio, email: `${username}@demo.local`, password: 'demo',
    avatar_url: avatarArt(i, username[0]), created_at: ago(60 * 24 * 30),
  }));
  const captions = [
    'sunset never gets old #nofilter (ok one filter)', 'weekend vibes', 'throwback to this view',
    'found this spot on a walk today', 'morning light hits different', 'cant stop shooting this place',
    'colors were unreal tonight', 'a little bit of calm', 'one more for the grid',
  ];
  const posts = captions.map((caption, i) => ({
    id: uid(), user_id: users[i % 3].id, image_url: art(i), caption,
    filter: 'normal', created_at: ago(40 + i * 190),
  }));
  const likes = [];
  posts.forEach((p, i) => users.forEach((u, j) => { if ((i + j) % 2 === 0 && u.id !== p.user_id) likes.push({ user_id: u.id, post_id: p.id }); }));
  const comments = [
    { id: uid(), post_id: posts[0].id, user_id: users[1].id, body: 'whoa this is beautiful', created_at: ago(30) },
    { id: uid(), post_id: posts[0].id, user_id: users[2].id, body: 'where is this??', created_at: ago(20) },
    { id: uid(), post_id: posts[1].id, user_id: users[0].id, body: '@mike_shoots teach me your ways', created_at: ago(100) },
  ];
  const follows = [
    { follower_id: users[0].id, following_id: users[1].id },
    { follower_id: users[1].id, following_id: users[0].id },
    { follower_id: users[2].id, following_id: users[0].id },
  ];
  return { users, posts, likes, comments, follows, session: null };
}

function decorate(p) {
  return {
    id: p.id, image_url: p.image_url, caption: p.caption, filter: p.filter, created_at: p.created_at,
    user: pub(userById(p.user_id)),
    like_count: db.likes.filter(l => l.post_id === p.id).length,
    comment_count: db.comments.filter(c => c.post_id === p.id).length,
    liked_by_me: !!me && db.likes.some(l => l.post_id === p.id && l.user_id === me.id),
  };
}
const newest = (a, b) => b.created_at.localeCompare(a.created_at);
function requireMe() { if (!me) throw new Error('Please log in first.'); }
function setMe(u) { me = u || null; db.session = me ? me.id : null; save(); listeners.forEach(cb => cb(me)); }

export const api = {
  async init() {
    if (!db) { db = seed(); save(); }
    me = db.session ? userById(db.session) || null : null;
    return me;
  },
  currentUser() { return me; },
  onAuthChange(cb) { listeners.push(cb); },

  async usernameAvailable(username) {
    return !db.users.some(u => u.username === username.toLowerCase());
  },

  async signUp({ email, password, username, fullName }) {
    await wait();
    username = username.toLowerCase();
    if (db.users.some(u => u.email === email.toLowerCase())) throw new Error('That email already has an account.');
    if (!(await this.usernameAvailable(username))) throw new Error('That username is taken.');
    const u = { id: uid(), username, full_name: fullName || null, bio: null, avatar_url: null,
      email: email.toLowerCase(), password, created_at: new Date().toISOString() };
    db.users.push(u);
    // Auto-follow the sample accounts so the demo feed isn't empty.
    db.users.slice(0, 3).forEach(s => s.id !== u.id && db.follows.push({ follower_id: u.id, following_id: s.id }));
    setMe(u);
    return { needsConfirm: false };
  },

  async signIn({ email, password }) {
    await wait();
    const u = db.users.find(x => x.email === email.toLowerCase() && x.password === password);
    if (!u) throw new Error('Wrong email or password.');
    setMe(u);
    return me;
  },

  async signOut() { setMe(null); },

  async getProfile(username) {
    const u = db.users.find(x => x.username === username.toLowerCase());
    if (!u) return null;
    return {
      ...pub(u), bio: u.bio,
      post_count: db.posts.filter(p => p.user_id === u.id).length,
      follower_count: db.follows.filter(f => f.following_id === u.id).length,
      following_count: db.follows.filter(f => f.follower_id === u.id).length,
      is_following: !!me && db.follows.some(f => f.follower_id === me.id && f.following_id === u.id),
    };
  },

  async updateProfile({ fullName, bio, avatarBlob }) {
    requireMe();
    me.full_name = fullName || null;
    me.bio = bio || null;
    if (avatarBlob) me.avatar_url = await shrink(avatarBlob, 160);
    save();
    return me;
  },

  async follow(userId) {
    requireMe();
    if (userId === me.id) return;
    if (!db.follows.some(f => f.follower_id === me.id && f.following_id === userId)) {
      db.follows.push({ follower_id: me.id, following_id: userId, created_at: new Date().toISOString() }); save();
    }
  },
  async unfollow(userId) {
    requireMe();
    db.follows = db.follows.filter(f => !(f.follower_id === me.id && f.following_id === userId)); save();
  },
  async getFollowers(userId) {
    return db.follows.filter(f => f.following_id === userId).map(f => pub(userById(f.follower_id))).filter(Boolean);
  },
  async getFollowing(userId) {
    return db.follows.filter(f => f.follower_id === userId).map(f => pub(userById(f.following_id))).filter(Boolean);
  },

  async getFeed() {
    requireMe(); await wait();
    const ids = new Set([me.id, ...db.follows.filter(f => f.follower_id === me.id).map(f => f.following_id)]);
    return db.posts.filter(p => ids.has(p.user_id)).sort(newest).slice(0, 50).map(decorate);
  },
  async getExplore() {
    await wait();
    return [...db.posts].sort(newest).slice(0, 60).map(p => ({ id: p.id, image_url: p.image_url }));
  },
  async getUserPosts(userId) {
    return db.posts.filter(p => p.user_id === userId).sort(newest).map(p => ({ id: p.id, image_url: p.image_url }));
  },
  async getPost(id) {
    const p = db.posts.find(x => x.id === id);
    return p ? decorate(p) : null;
  },

  async createPost({ blob, caption, filter }) {
    requireMe();
    const image_url = await shrink(blob, 640);
    const p = { id: uid(), user_id: me.id, image_url, caption: caption || null, filter, created_at: new Date().toISOString() };
    db.posts.push(p);
    try { save(); } catch (e) { db.posts.pop(); throw e; }
    return p.id;
  },
  async deletePost(id) {
    requireMe();
    db.posts = db.posts.filter(p => !(p.id === id && p.user_id === me.id));
    db.likes = db.likes.filter(l => l.post_id !== id);
    db.comments = db.comments.filter(c => c.post_id !== id);
    save();
  },

  async like(postId) {
    requireMe();
    if (!db.likes.some(l => l.user_id === me.id && l.post_id === postId)) { db.likes.push({ user_id: me.id, post_id: postId, created_at: new Date().toISOString() }); save(); }
  },
  async unlike(postId) {
    requireMe();
    db.likes = db.likes.filter(l => !(l.user_id === me.id && l.post_id === postId)); save();
  },

  async getComments(postId) {
    return db.comments.filter(c => c.post_id === postId)
      .sort((a, b) => a.created_at.localeCompare(b.created_at))
      .map(c => ({ id: c.id, body: c.body, created_at: c.created_at, user: pub(userById(c.user_id)) }));
  },
  async addComment(postId, body) {
    requireMe();
    const c = { id: uid(), post_id: postId, user_id: me.id, body, created_at: new Date().toISOString() };
    db.comments.push(c); save();
    return { id: c.id, body, created_at: c.created_at, user: pub(me) };
  },
  async deleteComment(id) {
    requireMe();
    const c = db.comments.find(x => x.id === id);
    const post = c && db.posts.find(p => p.id === c.post_id);
    if (c && (c.user_id === me.id || post?.user_id === me.id)) { db.comments = db.comments.filter(x => x.id !== id); save(); }
  },

  async getActivity() {
    requireMe();
    const mine = new Map(db.posts.filter(p => p.user_id === me.id).map(p => [p.id, p]));
    const postOf = id => { const p = mine.get(id); return { id: p.id, image_url: p.image_url, user_id: p.user_id }; };
    const items = [
      ...db.likes.filter(l => mine.has(l.post_id) && l.user_id !== me.id)
        .map(l => ({ type: 'like', created_at: l.created_at || mine.get(l.post_id).created_at, user: pub(userById(l.user_id)), post: postOf(l.post_id) })),
      ...db.comments.filter(c => mine.has(c.post_id) && c.user_id !== me.id)
        .map(c => ({ type: 'comment', body: c.body, created_at: c.created_at, user: pub(userById(c.user_id)), post: postOf(c.post_id) })),
      ...db.follows.filter(f => f.following_id === me.id)
        .map(f => ({ type: 'follow', created_at: f.created_at || ago(60 * 24 * 7), user: pub(userById(f.follower_id)) })),
    ].filter(i => i.user);
    return items.sort((a, b) => b.created_at.localeCompare(a.created_at)).slice(0, 50);
  },

  async searchUsers(q) {
    const s = q.toLowerCase().trim();
    if (!s) return [];
    return db.users.filter(u => u.username.includes(s) || (u.full_name || '').toLowerCase().includes(s)).slice(0, 20).map(pub);
  },
};
