-- Mi Tienda: cuentas, productos compartidos y fotos.
-- Se pega en Supabase → SQL Editor → Run. Se puede ejecutar más de una vez.
--
-- Regla de oro: cada persona solo ve SU tienda. Nadie escribe directo en
-- estas tablas: todo pasa por funciones que revisan quién es.

begin;

create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

create table if not exists public.stores (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 1 and 40),
  created_at timestamptz not null default now()
);

-- Contador de cambios de la tienda: cada cambio recibe el número siguiente, y
-- cada celular pide "lo que hay después del último que vi".
alter table public.stores add column if not exists seq bigint not null default 0;

create table if not exists public.members (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores (id) on delete cascade,
  -- Con qué cuenta entra. Una cuenta pertenece a una sola tienda.
  user_id uuid unique references auth.users (id) on delete set null,
  name text not null check (char_length(btrim(name)) between 1 and 40),
  -- owner: principal (puede haber varias), manager: encargado, helper: ayudante
  role text not null check (role in ('owner', 'manager', 'helper')),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create index if not exists members_store_idx on public.members (store_id);

-- Invitaciones: la cuenta principal crea un código y se lo pasa a la persona.
create table if not exists public.invites (
  code text primary key,
  store_id uuid not null references public.stores (id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 40),
  role text not null check (role in ('owner', 'manager', 'helper')),
  expires_at timestamptz not null default now() + interval '2 days'
);

-- Todo lo de la tienda, una fila por cosa. Los celulares guardan lo mismo en
-- sus propias tablas; aquí solo se comparte.
create table if not exists public.shared_rows (
  store_id uuid not null references public.stores (id) on delete cascade,
  kind text not null check (kind in
    ('section', 'supplier', 'product', 'lot', 'sale', 'audit', 'missed')),
  id text not null check (char_length(id) between 1 and 80),
  data jsonb not null,
  -- Solo lotes: cuánto queda. Se suma y se resta, nunca se reemplaza.
  qty numeric not null default 0,
  updated_at timestamptz not null,
  seq bigint not null,
  primary key (store_id, kind, id)
);
create index if not exists shared_rows_seq_idx
  on public.shared_rows (store_id, seq);

-- Envíos ya aplicados: si se corta la respuesta y el celular repite, no se
-- descuenta dos veces.
create table if not exists public.applied_batches (
  store_id uuid not null references public.stores (id) on delete cascade,
  id uuid not null,
  result jsonb not null,
  at timestamptz not null default now(),
  primary key (store_id, id)
);

-- Quién soy. "security definer" evita que las reglas se llamen a sí mismas.
create or replace function private.my_store() returns uuid
language sql stable security definer set search_path = '' as $$
  select store_id from public.members
  where user_id = (select auth.uid()) and active
$$;

create or replace function private.my_role() returns text
language sql stable security definer set search_path = '' as $$
  select role from public.members
  where user_id = (select auth.uid()) and active
$$;

alter table public.stores enable row level security;
alter table public.members enable row level security;

alter table public.invites enable row level security;
alter table public.shared_rows enable row level security;
alter table public.applied_batches enable row level security;

revoke all on public.stores, public.members, public.invites,
  public.shared_rows, public.applied_batches from public, anon, authenticated;
-- shared_rows y applied_batches: solo por push_changes y pull_changes.
grant select on public.stores, public.members, public.invites to authenticated;

drop policy if exists "ver invitaciones de mi tienda" on public.invites;
create policy "ver invitaciones de mi tienda" on public.invites
  for select to authenticated using (
    store_id = (select private.my_store())
    and (select private.my_role()) = 'owner' and expires_at > now()
  );

drop policy if exists "ver mi tienda" on public.stores;
create policy "ver mi tienda" on public.stores
  for select to authenticated using (id = (select private.my_store()));

drop policy if exists "ver las cuentas de mi tienda" on public.members;
create policy "ver las cuentas de mi tienda" on public.members
  for select to authenticated using (store_id = (select private.my_store()));

-- Mi cuenta con el nombre de la tienda (vacío si no tengo o me la quitaron).
drop function if exists public.my_account();
create function public.my_account()
returns table (
  member_id uuid, name text, role text, store_id uuid, store_name text,
  last_seq bigint
)
language sql stable security definer set search_path = '' as $$
  select m.id, m.name, m.role, s.id, s.name, s.seq
  from public.members m join public.stores s on s.id = m.store_id
  where m.user_id = (select auth.uid()) and m.active
$$;

-- Crea la tienda y me deja como su primera cuenta principal. Si ya tengo una
-- cuenta no hace nada: repetir por mala conexión no crea otra tienda.
create or replace function public.create_store(store_name text, my_name text)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  new_store uuid;
begin
  if uid is null
     or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    raise exception 'sin permiso' using errcode = '42501';
  end if;
  -- Dos intentos a la vez con la misma cuenta esperan su turno.
  perform pg_advisory_xact_lock(hashtextextended(uid::text, 0));
  if exists (select 1 from public.members where user_id = uid) then
    return;
  end if;
  insert into public.stores (name) values (btrim(store_name))
    returning id into new_store;
  insert into public.members (store_id, user_id, name, role)
    values (new_store, uid, btrim(my_name), 'owner');
end $$;

create or replace function public.rename_store(new_name text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if private.my_role() is distinct from 'owner' then
    raise exception 'sin permiso' using errcode = '42501';
  end if;
  update public.stores set name = btrim(new_name)
    where id = private.my_store();
end $$;

-- ───────────────────────── Cuentas de la tienda ─────────────────────────

create or replace function private.require_owner() returns uuid
language plpgsql stable security definer set search_path = '' as $$
begin
  if private.my_role() is distinct from 'owner' then
    raise exception 'sin permiso' using errcode = '42501';
  end if;
  return private.my_store();
end $$;

create or replace function public.create_invite(new_name text, new_role text)
returns text
language plpgsql security definer set search_path = '' as $$
declare
  store uuid := private.require_owner();
  new_code text;
begin
  delete from public.invites where expires_at < now();
  if (select count(*) from public.invites where store_id = store) >= 20 then
    raise exception 'Hay muchas invitaciones sin usar. Borre alguna.'
      using errcode = 'P0001';
  end if;
  -- 10 letras y números al azar, sin O ni I que se confundan.
  new_code := upper(left(replace(gen_random_uuid()::text, '-', ''), 10));
  insert into public.invites (code, store_id, name, role)
    values (new_code, store, btrim(new_name), new_role);
  return new_code;
end $$;

create or replace function public.cancel_invite(old_code text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  store uuid := private.require_owner();
begin
  delete from public.invites where code = old_code and store_id = store;
end $$;

create or replace function public.join_store(invite_code text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  inv public.invites;
begin
  if uid is null
     or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    raise exception 'sin permiso' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(uid::text, 0));
  delete from public.invites
    where code = upper(regexp_replace(invite_code, '[^0-9A-Za-z]', '', 'g'))
      and expires_at > now()
    returning * into inv;
  if not found then
    -- Repetir tras un corte: si ya entró, no es un error.
    if exists (select 1 from public.members where user_id = uid and active) then
      return;
    end if;
    raise exception 'Ese código no existe o ya venció. Pida uno nuevo.'
      using errcode = 'P0001';
  end if;
  if exists (select 1 from public.members where user_id = uid and active) then
    raise exception 'Ese correo ya pertenece a una tienda. Use otro.'
      using errcode = 'P0001';
  end if;
  -- Una cuenta que se había quitado puede volver con otra invitación.
  update public.members set user_id = null where user_id = uid;
  insert into public.members (store_id, user_id, name, role)
    values (inv.store_id, uid, inv.name, inv.role);
end $$;

-- Cambia nombre o tipo de una cuenta, o la quita. Nunca deja la tienda sin
-- ninguna cuenta principal.
create or replace function public.set_member(
  member uuid, new_name text, new_role text, new_active boolean
) returns void
language plpgsql security definer set search_path = '' as $$
declare
  store uuid := private.require_owner();
begin
  -- Dos principales quitándose a la vez esperan su turno.
  perform 1 from public.stores where id = store for update;
  update public.members
    set name = btrim(new_name), role = new_role, active = new_active
    where id = member and store_id = store;
  if not exists (
    select 1 from public.members
    where store_id = store and role = 'owner' and active and user_id is not null
  ) then
    raise exception 'La tienda debe tener al menos una cuenta principal.'
      using errcode = 'P0001';
  end if;
end $$;

-- ───────────────────────── Compartir los cambios ─────────────────────────

-- Recibe cambios de un celular. Cada uno: kind, id, data, at (milisegundos),
-- base (último número que ese celular había visto) y delta (lotes).
-- Si dos personas cambiaron lo mismo sin internet, queda lo más reciente.
create or replace function public.push_changes(batch uuid, changes jsonb)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  store uuid := private.my_store();
  who text := private.my_role();
  me uuid;
  n bigint;
  c jsonb;
  k text;
  rid text;
  d jsonb;
  ts timestamptz;
  delta numeric;
  old public.shared_rows;
  found_old boolean;
  allowed boolean;
  writes boolean;
  accepted boolean;
  out jsonb := '[]'::jsonb;
begin
  if store is null then
    raise exception 'sin permiso' using errcode = '42501';
  end if;
  if jsonb_array_length(changes) > 500 then
    raise exception 'demasiados cambios' using errcode = '22023';
  end if;
  select id into me from public.members
    where user_id = (select auth.uid()) and active;
  -- Un envío a la vez por tienda: así los números salen en orden y nadie se
  -- salta un cambio.
  select seq into n from public.stores where id = store for update;
  select result into out from public.applied_batches
    where store_id = store and id = batch;
  if found then return out; end if;
  out := '[]'::jsonb;

  for c in select value from jsonb_array_elements(changes) loop
    k := c ->> 'kind';
    rid := c ->> 'id';
    d := c -> 'data';
    delta := coalesce((c ->> 'delta')::numeric, 0);
    -- Un celular con la hora adelantada no gana siempre.
    ts := least(to_timestamp((c ->> 'at')::numeric / 1000), now());
    select * into old from public.shared_rows
      where store_id = store and kind = k and id = rid;
    found_old := found;

    if who = 'helper' then
      -- Vende y anota lo que falta. Nada más.
      allowed := case k
        when 'sale' then not found_old
          and d -> 'sale' ->> 'seller_id' = me::text
          and d -> 'sale' ->> 'voided_at' is null
        when 'missed' then not found_old and d ->> 'done_at' is null
        when 'lot' then found_old and delta <= 0
        else false end;
      writes := k <> 'lot';
    else
      allowed := true;
      writes := true;
    end if;
    allowed := coalesce(allowed, false)
      and pg_column_size(d) < 300000;
    writes := writes and (
      not found_old
      or coalesce((c ->> 'base')::bigint, 0) >= old.seq
      or ts >= old.updated_at
    );
    accepted := allowed and (writes or (k = 'lot' and found_old and delta <> 0));

    if accepted then
      n := n + 1;
      if found_old then
        update public.shared_rows set
          data = case when writes then d else data end,
          updated_at = case when writes then ts else updated_at end,
          qty = greatest(0, qty + delta),
          seq = n
        where store_id = store and kind = k and id = rid
        returning * into old;
      else
        insert into public.shared_rows
          (store_id, kind, id, data, qty, updated_at, seq)
          values (store, k, rid, d, greatest(0, delta), ts, n)
        returning * into old;
      end if;
    end if;
    out := out || jsonb_build_object(
      'kind', k, 'id', rid,
      -- Aceptado del todo: ese celular ya tiene la última versión.
      'ok', accepted and writes,
      'seq', case when accepted then n else coalesce(old.seq, 0) end,
      'qty', case when k = 'lot' and (accepted or found_old)
             then old.qty end
    );
  end loop;

  update public.stores set seq = n where id = store;
  delete from public.applied_batches
    where store_id = store and at < now() - interval '60 days';
  insert into public.applied_batches (store_id, id, result)
    values (store, batch, out);
  return out;
end $$;

-- Lo que cambió después del número [after]. A un ayudante no le llegan
-- costos, proveedores, ventas de otros ni el registro.
create or replace function public.pull_changes(after bigint) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  store uuid := private.my_store();
  who text := private.my_role();
  me text;
  page constant int := 500;
  result jsonb;
  total int;
  upto bigint;
begin
  if store is null then
    raise exception 'sin permiso' using errcode = '42501';
  end if;
  select id::text into me from public.members
    where user_id = (select auth.uid()) and active;
  select coalesce(jsonb_agg(jsonb_build_object(
      'kind', r.kind, 'id', r.id, 'seq', r.seq, 'qty', r.qty,
      'at', floor(extract(epoch from r.updated_at) * 1000),
      'data', case when who = 'helper' and r.kind = 'lot'
        then r.data || '{"total_cost_cents": null, "supplier_id": null}'::jsonb
        else r.data end
    ) order by r.seq), '[]'::jsonb), count(*), max(r.seq)
  into result, total, upto
  from (
    select * from public.shared_rows s
    where s.store_id = store and s.seq > after and case who
      when 'owner' then true
      when 'manager' then s.kind <> 'audit' or s.data ->> 'actor_id' = me
      else s.kind in ('section', 'product', 'lot') end
    order by s.seq limit page
  ) r;
  if total < page then
    select seq into upto from public.stores where id = store;
  end if;
  return jsonb_build_object(
    'rows', result, 'last', upto, 'more', total >= page, 'role', who);
end $$;

-- ───────────────────────── Fotos ─────────────────────────
-- Cada tienda tiene su carpeta: <id de la tienda>/<foto>.jpg

insert into storage.buckets
  (id, name, public, file_size_limit, allowed_mime_types)
  values ('fotos', 'fotos', false, 3145728,
    array['image/jpeg', 'image/png', 'image/webp'])
  on conflict (id) do update set public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "mi tienda: ver fotos" on storage.objects;
create policy "mi tienda: ver fotos" on storage.objects
  for select to authenticated using (
    bucket_id = 'fotos'
    and (storage.foldername(name))[1] = (select private.my_store())::text
  );
drop policy if exists "mi tienda: subir fotos" on storage.objects;
create policy "mi tienda: subir fotos" on storage.objects
  for insert to authenticated with check (
    bucket_id = 'fotos'
    and (storage.foldername(name))[1] = (select private.my_store())::text
  );

-- ───────────────────────── Permisos ─────────────────────────
-- Por defecto cualquiera puede ejecutar una función: solo con sesión.
do $$
declare
  f text;
begin
  foreach f in array array[
    'private.my_store()', 'private.my_role()', 'private.require_owner()',
    'public.my_account()', 'public.create_store(text, text)',
    'public.rename_store(text)', 'public.create_invite(text, text)',
    'public.cancel_invite(text)', 'public.join_store(text)',
    'public.set_member(uuid, text, text, boolean)',
    'public.push_changes(uuid, jsonb)', 'public.pull_changes(bigint)'
  ] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

commit;
