-- Mi Tienda · parte 1: tiendas y cuentas.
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

revoke all on public.stores, public.members from public, anon, authenticated;
grant select on public.stores, public.members to authenticated;

drop policy if exists "ver mi tienda" on public.stores;
create policy "ver mi tienda" on public.stores
  for select to authenticated using (id = (select private.my_store()));

drop policy if exists "ver las cuentas de mi tienda" on public.members;
create policy "ver las cuentas de mi tienda" on public.members
  for select to authenticated using (store_id = (select private.my_store()));

-- Mi cuenta con el nombre de la tienda (vacío si no tengo o me la quitaron).
create or replace function public.my_account()
returns table (
  member_id uuid, name text, role text, store_id uuid, store_name text
)
language sql stable security definer set search_path = '' as $$
  select m.id, m.name, m.role, s.id, s.name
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

-- Por defecto cualquiera puede ejecutar una función: solo con sesión.
revoke execute on function
  private.my_store(), private.my_role(), public.my_account(),
  public.create_store(text, text), public.rename_store(text)
  from public, anon;
grant execute on function
  private.my_store(), private.my_role(), public.my_account(),
  public.create_store(text, text), public.rename_store(text)
  to authenticated;

commit;
