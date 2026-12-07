-- itinera 分享链接：在 Supabase 的 SQL Editor 里整段运行一次

create table if not exists public.itinera_shares (
  id text primary key,                         -- 链接里的那串随机码
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  title text,
  date_from date not null,
  date_to date not null,
  revoked boolean not null default false,      -- 关闭后链接就打不开
  created_at timestamptz not null default now()
);

alter table public.itinera_shares enable row level security;
grant select, insert, update, delete on public.itinera_shares to authenticated;

drop policy if exists "own shares select" on public.itinera_shares;
drop policy if exists "own shares insert" on public.itinera_shares;
drop policy if exists "own shares update" on public.itinera_shares;
drop policy if exists "own shares delete" on public.itinera_shares;
create policy "own shares select" on public.itinera_shares for select to authenticated using (auth.uid() = user_id);
create policy "own shares insert" on public.itinera_shares for insert to authenticated with check (auth.uid() = user_id);
create policy "own shares update" on public.itinera_shares for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own shares delete" on public.itinera_shares for delete to authenticated using (auth.uid() = user_id);

-- 不登录的人只能通过这个函数、用完整的随机码看到一个分享，看不到别的
create or replace function public.itinera_get_share(token text) returns json
language sql stable security definer set search_path = public as $$
  select json_build_object(
    'title', s.title,
    'from', s.date_from,
    'to', s.date_to,
    'events', coalesce((
      select json_agg(json_build_object(
        'id', e->>'id', 'name', e->>'name', 'date', e->>'date',
        'start', e->>'start', 'end', e->>'end', 'period', e->>'period',
        'note', e->>'note', 'color', e->>'color', 'order', e->'order'))
      from jsonb_array_elements(coalesce(b.data->'events', '[]'::jsonb)) e
      where e->>'date' >= to_char(s.date_from - 1, 'YYYY-MM-DD')
        and e->>'date' <= to_char(s.date_to, 'YYYY-MM-DD')
    ), '[]'::json)
  )
  from public.itinera_shares s
  join public.itinera_boards b on b.user_id = s.user_id
  where s.id = token and not s.revoked
$$;

revoke all on function public.itinera_get_share(text) from public;
grant execute on function public.itinera_get_share(text) to anon, authenticated;
