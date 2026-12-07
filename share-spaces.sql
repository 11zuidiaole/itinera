-- itinera：让共享行程也能生成分享链接
-- 要先跑过 share.sql 和 spaces.sql，然后在 SQL Editor 里整段运行一次

alter table public.itinera_shares
  add column if not exists space_id uuid references public.itinera_spaces(id) on delete cascade;

-- 只能给自己是成员的共享行程建分享
drop policy if exists "own shares insert" on public.itinera_shares;
create policy "own shares insert" on public.itinera_shares for insert to authenticated
  with check (auth.uid() = user_id and (space_id is null or public.itinera_is_member(space_id)));

-- 同一个共享行程的成员都能看到、关闭这个行程的分享链接
drop policy if exists "own shares select" on public.itinera_shares;
drop policy if exists "own shares update" on public.itinera_shares;
create policy "own shares select" on public.itinera_shares for select to authenticated
  using (auth.uid() = user_id or (space_id is not null and public.itinera_is_member(space_id)));
create policy "own shares update" on public.itinera_shares for update to authenticated
  using (auth.uid() = user_id or (space_id is not null and public.itinera_is_member(space_id)))
  with check (auth.uid() = user_id or (space_id is not null and public.itinera_is_member(space_id)));

-- 打开链接时：共享行程的分享读共享行程，个人分享读个人日程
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
      from jsonb_array_elements(coalesce(
        case when s.space_id is not null then sp.data->'events' else b.data->'events' end,
        '[]'::jsonb)) e
      where e->>'date' >= to_char(s.date_from - 1, 'YYYY-MM-DD')
        and e->>'date' <= to_char(s.date_to, 'YYYY-MM-DD')
    ), '[]'::json)
  )
  from public.itinera_shares s
  left join public.itinera_boards b on b.user_id = s.user_id
  left join public.itinera_spaces sp on sp.id = s.space_id
  where s.id = token and not s.revoked
$$;

revoke all on function public.itinera_get_share(text) from public;
grant execute on function public.itinera_get_share(text) to anon, authenticated;
