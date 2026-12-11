-- КБЖУ: таблицы, защита данных и функция для виджета.
-- Вставьте весь этот текст в Supabase → SQL Editor и нажмите Run.

create table if not exists public.entries (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  day date not null,
  name text not null,
  grams numeric not null check (grams > 0),
  p numeric not null,     -- белки на 100 г
  f numeric not null,     -- жиры на 100 г
  c numeric not null,     -- углеводы на 100 г
  kcal numeric not null,  -- ккал на 100 г
  source text,
  created_at timestamptz not null default now()
);
create index if not exists entries_user_day on public.entries (user_id, day);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null,
  p numeric not null, f numeric not null, c numeric not null, kcal numeric not null,
  source text,
  unique (user_id, name)
);

create table if not exists public.widget_keys (
  user_id uuid primary key default auth.uid() references auth.users on delete cascade,
  key uuid not null unique default gen_random_uuid()
);

alter table public.entries enable row level security;
alter table public.products enable row level security;
alter table public.widget_keys enable row level security;

-- Каждый видит и меняет только свои записи.
drop policy if exists own_entries on public.entries;
create policy own_entries on public.entries for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists own_products on public.products;
create policy own_products on public.products for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists own_widget_key on public.widget_keys;
create policy own_widget_key on public.widget_keys for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

grant select, insert, update, delete on public.entries, public.products, public.widget_keys to authenticated;

-- Виджет на телефоне получает только суммы за день по секретному ключу.
create or replace function public.widget_totals(k uuid, d date)
returns json
language sql
stable
security definer
set search_path = public
as $$
  select json_build_object(
    'p',    coalesce(sum(e.p    * e.grams / 100), 0),
    'f',    coalesce(sum(e.f    * e.grams / 100), 0),
    'c',    coalesce(sum(e.c    * e.grams / 100), 0),
    'kcal', coalesce(sum(e.kcal * e.grams / 100), 0))
  from public.entries e
  join public.widget_keys w on w.user_id = e.user_id
  where w.key = k and e.day = d;
$$;
revoke all on function public.widget_totals(uuid, date) from public;
grant execute on function public.widget_totals(uuid, date) to anon, authenticated;

-- Обновление 1.0.7: вес одной штуки и количество штук.
alter table public.products add column if not exists unit_g numeric;
alter table public.entries add column if not exists pieces numeric;

-- Обновление 1.0.9: шаги за день (считает телефон, видно везде).
create table if not exists public.steps (
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  day date not null,
  steps integer not null default 0,
  primary key (user_id, day)
);
alter table public.steps enable row level security;
drop policy if exists own_steps on public.steps;
create policy own_steps on public.steps for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
grant select, insert, update, delete on public.steps to authenticated;

-- Обновление 1.3.0: данные развёрнутой версии (цели, вода, план тренировок, упражнения, вес).
create table if not exists public.kv (
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  key text not null,
  value jsonb,
  updated_at timestamptz not null default now(),
  primary key (user_id, key)
);
alter table public.kv enable row level security;
drop policy if exists own_kv on public.kv;
create policy own_kv on public.kv for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
grant select, insert, update, delete on public.kv to authenticated;

-- Обновление 1.3.1: шаги с iPhone через приложение «Команды».
create or replace function public.push_steps(k uuid, s numeric, d date default null)
returns void
language sql
security definer
set search_path = public
as $$
  insert into public.steps (user_id, day, steps)
  select w.user_id, coalesce(d, (now() at time zone 'Europe/Moscow')::date), round(s)::int
  from public.widget_keys w
  where w.key = k and s between 0 and 300000
  on conflict (user_id, day) do update set steps = greatest(public.steps.steps, excluded.steps);
$$;
revoke all on function public.push_steps(uuid, numeric, date) from public;
grant execute on function public.push_steps(uuid, numeric, date) to anon, authenticated;
