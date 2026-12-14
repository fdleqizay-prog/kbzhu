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

-- Обновление 1.6.0: имя и фамилия, личный ID, друзья и огонёк (серия дней).
-- Существующие данные не меняются: только новые таблицы и функции.

-- Профиль: имя, фамилия и ID из 8 цифр, по которому добавляют в друзья.
create table if not exists public.profiles (
  user_id uuid primary key references auth.users on delete cascade,
  first_name text not null default '',
  last_name text not null default '',
  code text not null unique,
  created_at timestamptz not null default now()
);
alter table public.profiles enable row level security;
drop policy if exists own_profile on public.profiles;
create policy own_profile on public.profiles for select to authenticated using (user_id = auth.uid());
grant select on public.profiles to authenticated;

-- Дружба: заявка от from_id к to_id; accepted = true, когда приняли.
create table if not exists public.friendships (
  id uuid primary key default gen_random_uuid(),
  from_id uuid not null references auth.users on delete cascade,
  to_id uuid not null references auth.users on delete cascade,
  accepted boolean not null default false,
  created_at timestamptz not null default now(),
  check (from_id <> to_id)
);
create unique index if not exists friendships_pair on public.friendships (least(from_id, to_id), greatest(from_id, to_id));
alter table public.friendships enable row level security;
drop policy if exists own_friendships on public.friendships;
create policy own_friendships on public.friendships for select to authenticated using (auth.uid() in (from_id, to_id));
grant select on public.friendships to authenticated;
-- Менять профили и дружбу можно только через функции ниже.

-- Мой профиль (создаётся при первом входе; имя берётся из регистрации).
create or replace function public.my_profile()
returns json
language plpgsql
security definer
set search_path = public
as $$
declare
  u uuid := auth.uid();
  p public.profiles;
  m jsonb;
  c text;
begin
  if u is null then raise exception 'not signed in'; end if;
  select * into p from public.profiles where user_id = u;
  if not found then
    select raw_user_meta_data into m from auth.users where id = u;
    loop
      c := (10000000 + floor(random() * 90000000))::bigint::text;
      begin
        insert into public.profiles (user_id, first_name, last_name, code)
        values (u, left(trim(coalesce(m->>'first_name', '')), 40), left(trim(coalesce(m->>'last_name', '')), 40), c)
        returning * into p;
        exit;
      exception when unique_violation then
        select * into p from public.profiles where user_id = u;
        if found then exit; end if;
      end;
    end loop;
  end if;
  return json_build_object('first_name', p.first_name, 'last_name', p.last_name, 'code', p.code);
end;
$$;

create or replace function public.set_name(f text, l text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.my_profile();
  update public.profiles
  set first_name = left(trim(coalesce(f, '')), 40), last_name = left(trim(coalesce(l, '')), 40)
  where user_id = auth.uid();
end;
$$;

-- Заявка в друзья по ID. Ответ: sent, accepted, pending, friends, self, notfound, limit.
create or replace function public.friend_request(c text)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  u uuid := auth.uid();
  o uuid;
  fr public.friendships;
begin
  if u is null then raise exception 'not signed in'; end if;
  perform public.my_profile();
  select user_id into o from public.profiles where code = regexp_replace(coalesce(c, ''), '\D', '', 'g');
  if o is null then return 'notfound'; end if;
  if o = u then return 'self'; end if;
  select * into fr from public.friendships
  where least(from_id, to_id) = least(u, o) and greatest(from_id, to_id) = greatest(u, o);
  if found then
    if fr.accepted then return 'friends'; end if;
    if fr.to_id = u then
      update public.friendships set accepted = true where id = fr.id;
      return 'accepted';
    end if;
    return 'pending';
  end if;
  if (select count(*) from public.friendships where from_id = u and not accepted) >= 50 then return 'limit'; end if;
  insert into public.friendships (from_id, to_id) values (u, o);
  return 'sent';
end;
$$;

-- Принять входящую заявку.
create or replace function public.friend_accept(other uuid)
returns void
language sql
security definer
set search_path = public
as $$
  update public.friendships set accepted = true where from_id = other and to_id = auth.uid();
$$;

-- Отклонить заявку, отменить свою или удалить из друзей.
create or replace function public.friend_remove(other uuid)
returns void
language sql
security definer
set search_path = public
as $$
  delete from public.friendships
  where (from_id = auth.uid() and to_id = other) or (from_id = other and to_id = auth.uid());
$$;

-- Огонёк пользователя u на день d (d — «сегодня» по часам телефона).
-- День засчитан, если калории в пределах ±10% от цели, а белки, жиры и углеводы — в пределах ±20%.
-- Пропустил день: на следующий день огонёк серый, спасти можно 15 000 шагов (не больше 2 раз в месяц).
-- Не спас — огонёк гаснет, счёт с нуля.
create or replace function public.streak_of(u uuid, d date)
returns json
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  g jsonb;
  gk numeric; gp numeric; gf numeric; gc numeric;
  r record;
  n int := 0;
  pending boolean := false;
  used int := 0;
  mon date;
  first_day date;
  met boolean;
  walked boolean;
  met_today boolean := false;
  walked_today boolean := false;
  saved boolean := false;
  status text;
begin
  select value into g from public.kv where user_id = u and key = 'goals';
  gk := case when jsonb_typeof(g->'kcal') = 'number' and (g->>'kcal')::numeric > 0 then (g->>'kcal')::numeric else 2000 end;
  gp := case when jsonb_typeof(g->'p') = 'number' then (g->>'p')::numeric else 100 end;
  gf := case when jsonb_typeof(g->'f') = 'number' then (g->>'f')::numeric else 70 end;
  gc := case when jsonb_typeof(g->'c') = 'number' then (g->>'c')::numeric else 250 end;

  select min(day) into first_day from public.entries where user_id = u and day between d - 400 and d;
  if first_day is null then first_day := d; end if;

  for r in
    select s.day::date as day,
      coalesce(e.k, 0) as k, coalesce(e.p, 0) as p, coalesce(e.f, 0) as f, coalesce(e.c, 0) as c,
      coalesce(st.steps, 0) as steps
    from generate_series(first_day, d, interval '1 day') as s(day)
    left join (
      select day, sum(kcal * grams / 100) as k, sum(p * grams / 100) as p, sum(f * grams / 100) as f, sum(c * grams / 100) as c
      from public.entries where user_id = u and day between first_day and d group by day
    ) e on e.day = s.day::date
    left join public.steps st on st.user_id = u and st.day = s.day::date
    order by 1
  loop
    met := abs(r.k - gk) <= gk * 0.10
      and (gp <= 0 or abs(r.p - gp) <= gp * 0.20)
      and (gf <= 0 or abs(r.f - gf) <= gf * 0.20)
      and (gc <= 0 or abs(r.c - gc) <= gc * 0.20);
    walked := r.steps >= 15000;
    if mon is distinct from date_trunc('month', r.day)::date then
      mon := date_trunc('month', r.day)::date;
      used := 0;
    end if;
    if r.day = d then
      met_today := met;
      walked_today := walked;
      exit;
    end if;
    if pending then
      pending := false;
      if walked and used < 2 then
        used := used + 1;
        if met then n := n + 1; end if;
      else
        n := case when met then 1 else 0 end;
      end if;
    elsif met then
      n := n + 1;
    elsif n > 0 then
      pending := true;
    end if;
  end loop;

  if pending and used < 2 then
    if walked_today then
      saved := true;
      used := used + 1;
      if met_today then n := n + 1; end if;
      status := 'lit';
    else
      status := 'grey';
    end if;
  else
    if pending then n := 0; end if; -- спасений в этом месяце не осталось
    if met_today then n := n + 1; end if;
    status := case when n > 0 then 'lit' else 'none' end;
  end if;

  return json_build_object('n', n, 'status', status, 'today', met_today, 'saved', saved,
    'rescues', greatest(0, 2 - used), 'kcal', gk, 'p', gp, 'f', gf, 'c', gc);
end;
$$;
revoke all on function public.streak_of(uuid, date) from public, anon, authenticated;

-- Мой огонёк.
create or replace function public.my_streak(d date)
returns json
language sql
stable
security definer
set search_path = public
as $$
  select public.streak_of(auth.uid(), d) where auth.uid() is not null;
$$;

-- Список друзей и заявок; у друзей — их огонёк.
create or replace function public.friends(d date)
returns json
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(json_agg(json_build_object(
      'id', p.user_id, 'first_name', p.first_name, 'last_name', p.last_name, 'code', p.code,
      'state', case when f.accepted then 'friend' when f.to_id = auth.uid() then 'incoming' else 'outgoing' end,
      'streak', case when f.accepted then public.streak_of(p.user_id, d) end)
    order by f.accepted, (f.to_id = auth.uid()) desc, p.first_name, p.last_name), '[]'::json)
  from public.friendships f
  join public.profiles p on p.user_id = case when f.from_id = auth.uid() then f.to_id else f.from_id end
  where auth.uid() is not null and auth.uid() in (f.from_id, f.to_id);
$$;

revoke all on function public.my_profile() from public, anon;
revoke all on function public.set_name(text, text) from public, anon;
revoke all on function public.friend_request(text) from public, anon;
revoke all on function public.friend_accept(uuid) from public, anon;
revoke all on function public.friend_remove(uuid) from public, anon;
revoke all on function public.my_streak(date) from public, anon;
revoke all on function public.friends(date) from public, anon;
grant execute on function public.my_profile() to authenticated;
grant execute on function public.set_name(text, text) to authenticated;
grant execute on function public.friend_request(text) to authenticated;
grant execute on function public.friend_accept(uuid) to authenticated;
grant execute on function public.friend_remove(uuid) to authenticated;
grant execute on function public.my_streak(date) to authenticated;
grant execute on function public.friends(date) to authenticated;

-- Обновление 1.8.0: подписка Pro. Пока необязательно: приложение включает Pro по списку адресов,
-- а эту таблицу начнёт заполнять сервер оплаты (ЮKassa), когда его подключим.
-- Записывать в таблицу может только сервер; пользователь видит только свою подписку.
create table if not exists public.subscriptions (
  user_id uuid primary key references auth.users on delete cascade,
  plan text not null default 'manual',          -- month, year или manual (выдано вручную)
  status text not null default 'active',        -- trial, active, past_due, canceled
  paid_until timestamptz not null,              -- до какого момента включён Pro
  payment_method_id text,                       -- сохранённая карта в ЮKassa (номера карт не храним)
  auto_renew boolean not null default false,
  updated_at timestamptz not null default now()
);
alter table public.subscriptions enable row level security;
drop policy if exists "own subscription" on public.subscriptions;
create policy "own subscription" on public.subscriptions for select using (auth.uid() = user_id);

-- Есть ли Pro у того, кто спрашивает.
create or replace function public.is_pro()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from subscriptions where user_id = auth.uid() and paid_until > now() and status <> 'canceled');
$$;
grant execute on function public.is_pro() to authenticated;

-- Выдать Pro вручную (выполнять в SQL Editor), например на год:
-- insert into public.subscriptions (user_id, paid_until)
-- select id, now() + interval '1 year' from auth.users where email = 'адрес@почта.ру'
-- on conflict (user_id) do update set paid_until = excluded.paid_until, status = 'active';

-- Обновление 1.9.0: администратор, выдача Pro и лимит 10 фото еды в день.
-- Для уже работающей базы достаточно файла update_1.9.0.sql.

-- Администраторы (видят кнопку «Выдать Pro» и могут выдавать Pro другим).
create table if not exists public.app_admins (email text primary key);
alter table public.app_admins enable row level security;
insert into public.app_admins (email) values ('fdleqizay@gmail.com') on conflict do nothing;

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from auth.users u join app_admins a on lower(a.email) = lower(u.email) where u.id = auth.uid());
$$;

-- Pro: у администратора всегда, у остальных — пока не кончился срок подписки.
create or replace function public.is_pro()
returns boolean language sql stable security definer set search_path = public as $$
  select is_admin() or exists (select 1 from subscriptions where user_id = auth.uid() and paid_until > now() and status <> 'canceled');
$$;

-- Найти пользователя по почте или по ID из 8 цифр.
create or replace function public.admin_find(q text)
returns table (email text, first_name text, last_name text, code text, pro_until timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Нет прав администратора'; end if;
  return query
    select u.email::text, coalesce(p.first_name, ''), coalesce(p.last_name, ''), coalesce(p.code, ''),
           (select s.paid_until from subscriptions s where s.user_id = u.id and s.status <> 'canceled')
    from auth.users u left join profiles p on p.user_id = u.id
    where lower(u.email) = lower(trim(q)) or p.code = regexp_replace(q, '\D', '', 'g')
    limit 5;
end $$;

-- Выдать Pro на days дней (0 — навсегда). Срок добавляется к оставшемуся.
create or replace function public.admin_give_pro(e text, days int)
returns timestamptz language plpgsql security definer set search_path = public as $$
declare uid uuid; till timestamptz;
begin
  if not is_admin() then raise exception 'Нет прав администратора'; end if;
  select id into uid from auth.users where lower(email) = lower(trim(e));
  if uid is null then raise exception 'Пользователь не найден'; end if;
  select case when days <= 0 then timestamptz '2999-01-01'
              else greatest(now(), coalesce((select paid_until from subscriptions where user_id = uid and status <> 'canceled'), now())) + make_interval(days => days) end
    into till;
  insert into subscriptions (user_id, plan, status, paid_until, updated_at) values (uid, 'manual', 'active', till, now())
  on conflict (user_id) do update set paid_until = excluded.paid_until, status = 'active', plan = 'manual', updated_at = now();
  return till;
end $$;

-- Забрать Pro.
create or replace function public.admin_take_pro(e text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Нет прав администратора'; end if;
  delete from subscriptions where user_id = (select id from auth.users where lower(email) = lower(trim(e)));
end $$;

-- Все, у кого сейчас есть Pro.
create or replace function public.admin_pro_list()
returns table (email text, first_name text, last_name text, pro_until timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Нет прав администратора'; end if;
  return query
    select u.email::text, coalesce(p.first_name, ''), coalesce(p.last_name, ''), s.paid_until
    from subscriptions s join auth.users u on u.id = s.user_id left join profiles p on p.user_id = u.id
    where s.paid_until > now() and s.status <> 'canceled'
    order by s.paid_until;
end $$;

-- Лимит фото еды: 10 в день на человека (день по Москве). Считает только сервер.
create table if not exists public.photo_uses (
  user_id uuid not null references auth.users on delete cascade,
  day date not null,
  n int not null default 0,
  primary key (user_id, day)
);
alter table public.photo_uses enable row level security;

-- Взять одно фото из лимита. Ответ: сколько осталось после этого (0..9), -1 — нет Pro, -2 — лимит исчерпан.
create or replace function public.photo_take()
returns int language plpgsql security definer set search_path = public as $$
declare d date := (now() at time zone 'Europe/Moscow')::date; used int;
begin
  if auth.uid() is null or not is_pro() then return -1; end if;
  insert into photo_uses (user_id, day, n) values (auth.uid(), d, 1)
  on conflict (user_id, day) do update set n = photo_uses.n + 1 where photo_uses.n < 10
  returning n into used;
  if used is null then return -2; end if;
  return 10 - used;
end $$;

-- Вернуть фото в лимит, если распознать не получилось.
create or replace function public.photo_refund()
returns void language sql security definer set search_path = public as $$
  update photo_uses set n = n - 1 where user_id = auth.uid() and day = (now() at time zone 'Europe/Moscow')::date and n > 0;
$$;

-- Сколько фото осталось сегодня.
create or replace function public.photo_left()
returns int language sql stable security definer set search_path = public as $$
  select 10 - coalesce((select n from photo_uses where user_id = auth.uid() and day = (now() at time zone 'Europe/Moscow')::date), 0);
$$;

revoke execute on function public.is_admin(), public.admin_find(text), public.admin_give_pro(text, int), public.admin_take_pro(text),
  public.admin_pro_list(), public.photo_take(), public.photo_refund(), public.photo_left() from public, anon;
grant execute on function public.is_admin(), public.is_pro(), public.admin_find(text), public.admin_give_pro(text, int), public.admin_take_pro(text),
  public.admin_pro_list(), public.photo_take(), public.photo_refund(), public.photo_left() to authenticated;
