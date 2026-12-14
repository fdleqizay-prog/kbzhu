-- КБЖУfidle 1.9.0: подписка Pro, администратор, лимит фото.
-- Вставьте ВЕСЬ этот текст в Supabase → SQL Editor и нажмите Run. Существующие данные не меняются.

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
-- Вставьте весь файл в Supabase → SQL Editor и нажмите Run (старые данные не меняются).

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
