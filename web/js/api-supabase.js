// Real backend: Supabase (accounts, database, photo storage).
import { createClient } from 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm';
import { SUPABASE_URL, SUPABASE_ANON_KEY } from './config.js';

// PKCE puts the email-confirmation code in ?code= instead of the #hash,
// so it doesn't clash with the app's #/page routing.
const sb = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, { auth: { flowType: 'pkce' } });
const BUCKET = 'photos';
let me = null;

const USER_COLS = 'id, username, full_name, avatar_url';
const POST_SELECT =
  `id, image_url, caption, filter, created_at, user_id,
   user:profiles(${USER_COLS}), likes(count), comments(count)`;

function chk({ data, error }) {
  if (error) throw new Error(friendly(error.message));
  return data;
}

function friendly(msg = '') {
  if (/duplicate key.*username/i.test(msg)) return 'That username is taken.';
  if (/Invalid login credentials/i.test(msg)) return 'Wrong email or password.';
  if (/Email not confirmed/i.test(msg)) return 'Check your email and click the confirmation link first.';
  return msg;
}

async function loadMe(session) {
  if (!session) { me = null; return null; }
  const { data } = await sb.from('profiles').select('*').eq('id', session.user.id).maybeSingle();
  me = data || null;
  return me;
}

// Adds like/comment counts and whether *you* liked each post.
async function decorate(rows) {
  if (!rows || !rows.length) return [];
  let liked = new Set();
  if (me) {
    const data = chk(await sb.from('likes').select('post_id')
      .eq('user_id', me.id).in('post_id', rows.map(r => r.id)));
    liked = new Set(data.map(r => r.post_id));
  }
  return rows.map(r => ({
    id: r.id,
    image_url: r.image_url,
    caption: r.caption,
    filter: r.filter,
    created_at: r.created_at,
    user: r.user,
    like_count: r.likes?.[0]?.count ?? 0,
    comment_count: r.comments?.[0]?.count ?? 0,
    liked_by_me: liked.has(r.id),
  }));
}

async function uploadImage(blob, name) {
  const path = `${me.id}/${name}`;
  chk(await sb.storage.from(BUCKET).upload(path, blob, { contentType: 'image/jpeg', upsert: false }));
  const { data } = sb.storage.from(BUCKET).getPublicUrl(path);
  return { path, url: data.publicUrl };
}

function requireMe() {
  if (!me) throw new Error('Please log in first.');
}

export const api = {
  async init() {
    const { data: { session } } = await sb.auth.getSession();
    return loadMe(session);
  },

  currentUser() { return me; },

  onAuthChange(cb) {
    sb.auth.onAuthStateChange((_event, session) => {
      // Supabase recommends not awaiting other calls inside this callback.
      setTimeout(async () => cb(await loadMe(session)), 0);
    });
  },

  async usernameAvailable(username) {
    const data = chk(await sb.from('profiles').select('id').eq('username', username.toLowerCase()).maybeSingle());
    return !data;
  },

  async signUp({ email, password, username, fullName }) {
    username = username.toLowerCase();
    if (!(await this.usernameAvailable(username))) throw new Error('That username is taken.');
    const { data, error } = await sb.auth.signUp({
      email, password,
      options: {
        data: { username, full_name: fullName },
        emailRedirectTo: location.origin + location.pathname,
      },
    });
    if (error) throw new Error(friendly(error.message));
    if (!data.session) return { needsConfirm: true };
    await loadMe(data.session);
    return { needsConfirm: false };
  },

  async signIn({ email, password }) {
    const { data, error } = await sb.auth.signInWithPassword({ email, password });
    if (error) throw new Error(friendly(error.message));
    return loadMe(data.session);
  },

  async signOut() {
    await sb.auth.signOut();
    me = null;
  },

  async getProfile(username) {
    const p = chk(await sb.from('profiles').select('*').eq('username', username.toLowerCase()).maybeSingle());
    if (!p) return null;
    const [posts, followers, following] = await Promise.all([
      sb.from('posts').select('id', { count: 'exact', head: true }).eq('user_id', p.id),
      sb.from('follows').select('follower_id', { count: 'exact', head: true }).eq('following_id', p.id),
      sb.from('follows').select('following_id', { count: 'exact', head: true }).eq('follower_id', p.id),
    ]);
    let isFollowing = false;
    if (me && me.id !== p.id) {
      const row = chk(await sb.from('follows').select('follower_id')
        .eq('follower_id', me.id).eq('following_id', p.id).maybeSingle());
      isFollowing = !!row;
    }
    return {
      ...p,
      post_count: posts.count || 0,
      follower_count: followers.count || 0,
      following_count: following.count || 0,
      is_following: isFollowing,
    };
  },

  async updateProfile({ fullName, bio, avatarBlob }) {
    requireMe();
    const patch = { full_name: fullName || null, bio: bio || null };
    if (avatarBlob) {
      const { url } = await uploadImage(avatarBlob, `avatar-${Date.now()}.jpg`);
      patch.avatar_url = url;
    }
    me = chk(await sb.from('profiles').update(patch).eq('id', me.id).select().single());
    return me;
  },

  async follow(userId) {
    requireMe();
    const { error } = await sb.from('follows').insert({ follower_id: me.id, following_id: userId });
    if (error && error.code !== '23505') throw new Error(error.message);
  },

  async unfollow(userId) {
    requireMe();
    chk(await sb.from('follows').delete().eq('follower_id', me.id).eq('following_id', userId));
  },

  async getFollowers(userId) {
    const rows = chk(await sb.from('follows')
      .select(`u:profiles!follows_follower_id_fkey(${USER_COLS})`)
      .eq('following_id', userId).order('created_at', { ascending: false }));
    return rows.map(r => r.u);
  },

  async getFollowing(userId) {
    const rows = chk(await sb.from('follows')
      .select(`u:profiles!follows_following_id_fkey(${USER_COLS})`)
      .eq('follower_id', userId).order('created_at', { ascending: false }));
    return rows.map(r => r.u);
  },

  async getFeed() {
    requireMe();
    const f = chk(await sb.from('follows').select('following_id').eq('follower_id', me.id));
    const ids = [me.id, ...f.map(x => x.following_id)];
    const rows = chk(await sb.from('posts').select(POST_SELECT)
      .in('user_id', ids).order('created_at', { ascending: false }).limit(50));
    return decorate(rows);
  },

  async getExplore() {
    return chk(await sb.from('posts').select('id, image_url')
      .order('created_at', { ascending: false }).limit(60));
  },

  async getUserPosts(userId) {
    return chk(await sb.from('posts').select('id, image_url')
      .eq('user_id', userId).order('created_at', { ascending: false }));
  },

  async getPost(id) {
    const row = chk(await sb.from('posts').select(POST_SELECT).eq('id', id).maybeSingle());
    if (!row) return null;
    return (await decorate([row]))[0];
  },

  async createPost({ blob, caption, filter }) {
    requireMe();
    const { path, url } = await uploadImage(blob, `${crypto.randomUUID()}.jpg`);
    const row = chk(await sb.from('posts')
      .insert({ user_id: me.id, image_url: url, image_path: path, caption: caption || null, filter })
      .select('id').single());
    return row.id;
  },

  async deletePost(id) {
    requireMe();
    const row = chk(await sb.from('posts').select('image_path').eq('id', id).eq('user_id', me.id).maybeSingle());
    if (!row) return;
    chk(await sb.from('posts').delete().eq('id', id));
    await sb.storage.from(BUCKET).remove([row.image_path]);
  },

  async like(postId) {
    requireMe();
    const { error } = await sb.from('likes').insert({ user_id: me.id, post_id: postId });
    if (error && error.code !== '23505') throw new Error(error.message);
  },

  async unlike(postId) {
    requireMe();
    chk(await sb.from('likes').delete().eq('user_id', me.id).eq('post_id', postId));
  },

  async getComments(postId) {
    return chk(await sb.from('comments')
      .select(`id, body, created_at, user:profiles(${USER_COLS})`)
      .eq('post_id', postId).order('created_at', { ascending: true }));
  },

  async addComment(postId, body) {
    requireMe();
    return chk(await sb.from('comments')
      .insert({ post_id: postId, user_id: me.id, body })
      .select(`id, body, created_at, user:profiles(${USER_COLS})`).single());
  },

  async deleteComment(id) {
    requireMe();
    chk(await sb.from('comments').delete().eq('id', id));
  },

  // Recent likes, comments and follows on *your* stuff, newest first.
  async getActivity() {
    requireMe();
    const postCols = 'post:posts!inner(id, image_url, user_id)';
    const [likes, comments, follows] = await Promise.all([
      sb.from('likes').select(`created_at, user:profiles(${USER_COLS}), ${postCols}`)
        .eq('post.user_id', me.id).neq('user_id', me.id)
        .order('created_at', { ascending: false }).limit(40),
      sb.from('comments').select(`body, created_at, user:profiles(${USER_COLS}), ${postCols}`)
        .eq('post.user_id', me.id).neq('user_id', me.id)
        .order('created_at', { ascending: false }).limit(40),
      sb.from('follows').select(`created_at, user:profiles!follows_follower_id_fkey(${USER_COLS})`)
        .eq('following_id', me.id)
        .order('created_at', { ascending: false }).limit(40),
    ]);
    const items = [
      ...chk(likes).map(r => ({ type: 'like', ...r })),
      ...chk(comments).map(r => ({ type: 'comment', ...r })),
      ...chk(follows).map(r => ({ type: 'follow', ...r })),
    ];
    return items.sort((a, b) => b.created_at.localeCompare(a.created_at)).slice(0, 50);
  },

  async searchUsers(q) {
    const clean = q.toLowerCase().replace(/[^a-z0-9_. ]/g, '').trim();
    if (!clean) return [];
    return chk(await sb.from('profiles').select(USER_COLS)
      .or(`username.ilike.%${clean}%,full_name.ilike.%${clean}%`).limit(20));
  },
};
