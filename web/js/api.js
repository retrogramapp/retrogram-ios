// Picks the real Supabase backend if keys are set, otherwise demo mode.
import { SUPABASE_URL, SUPABASE_ANON_KEY } from './config.js';

export const DEMO = !(SUPABASE_URL && SUPABASE_ANON_KEY);

const mod = DEMO ? await import('./api-demo.js') : await import('./api-supabase.js');
export const api = mod.api;
