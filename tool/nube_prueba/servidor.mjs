// Una nube de prueba en esta computadora: PostgreSQL de verdad (PGlite) con
// supabase/mi_tienda.sql. Sirve para probar cuentas y sincronización sin
// crear un proyecto. Ver test/cloud_sync_test.dart.
//   npm install && node servidor.mjs
import { createServer } from 'node:http';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const sql = readFileSync(
  new URL('../../supabase/mi_tienda.sql', import.meta.url), 'utf8');

// Lo mínimo que Supabase ya trae.
const base = `
  create role anon; create role authenticated;
  create schema auth; create schema storage;
  grant usage on schema auth, storage, public to anon, authenticated;
  create table auth.users (id uuid primary key default gen_random_uuid(),
    email text unique, password text);
  create function auth.jwt() returns jsonb language sql stable as
    $$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
  create function auth.uid() returns uuid language sql stable as
    $$ select (auth.jwt() ->> 'sub')::uuid $$;
  create table storage.buckets (id text primary key, name text, public boolean,
    file_size_limit bigint, allowed_mime_types text[]);
  create table storage.objects (bucket_id text, name text, body text,
    primary key (bucket_id, name));
  alter table storage.objects enable row level security;
  grant select, insert, update, delete on storage.objects to anon, authenticated;
  create function storage.foldername(name text) returns text[] language sql
    immutable as $$ select (string_to_array(name, '/'))[1:array_length(string_to_array(name, '/'), 1) - 1] $$;
`;

let db;
async function reset() {
  db = new PGlite();
  await db.exec(base);
  await db.exec(sql);
  await db.exec(sql); // se puede ejecutar más de una vez
}
await reset();

const admin = {
  reset,
  signUp: async ({ email, password }) => {
    const r = await db.query(
      `insert into auth.users (email, password) values ($1, $2)
       on conflict do nothing returning id`, [email, password]);
    return r.rows[0]?.id ?? null;
  },
  signIn: async ({ email, password }) => {
    const r = await db.query(
      'select id from auth.users where email = $1 and password = $2',
      [email, password]);
    return r.rows[0]?.id ?? null;
  },
};

createServer(async (req, res) => {
  let body = '';
  for await (const chunk of req) body += chunk;
  try {
    const { admin: name, user, query, params } = JSON.parse(body);
    let out;
    if (name) {
      out = await admin[name](params ?? {});
    } else {
      // Con los permisos de esa persona, igual que en Supabase.
      out = await db.transaction(async (tx) => {
        await tx.query(`select set_config('request.jwt.claims', $1, true)`,
          [user ? JSON.stringify({ sub: user }) : '']);
        await tx.exec(`set local role ${user ? 'authenticated' : 'anon'}`);
        return (await tx.query(query, params ?? [])).rows;
      });
    }
    res.end(JSON.stringify({ ok: out ?? null }, (_, v) =>
      typeof v === 'bigint' ? Number(v) : v));
  } catch (e) {
    res.end(JSON.stringify({ error: e.message, code: e.code }));
  }
}).listen(54999, '127.0.0.1', () => console.log('lista en 54999'));
