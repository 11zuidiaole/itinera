-- itinera 共享行程：在 Supabase 的 SQL Editor 里整段运行一次

create table if not exists public.itinera_spaces (
  id uuid primary key,
  name text not null default '共享行程',
  owner uuid not null default auth.uid() references auth.users on delete cascade,
  owner_email text,
  data jsonb not null default '{"events":[]}'::jsonb,
  ver integer not null default 0,              -- 每次保存 +1，用来避免两个人同时改时互相覆盖
  created_at timestamptz not null default now()
);

create table if not exists public.itinera_members (
  space_id uuid not null references public.itinera_spaces on delete cascade,
  email text not null,                         -- 被邀请人登录用的邮箱（小写）
  created_at timestamptz not null default now(),
  primary key (space_id, email)
);

alter table public.itinera_spaces enable row level security;
alter table public.itinera_members enable row level security;
grant select, insert, update, delete on public.itinera_spaces to authenticated;
grant select, insert, delete on public.itinera_members to authenticated;

-- 是不是这个共享行程的创建者或者成员
create or replace function public.itinera_is_member(sid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from itinera_spaces s where s.id = sid and s.owner = auth.uid())
      or exists (select 1 from itinera_members m
                 where m.space_id = sid and m.email = lower(coalesce(auth.jwt() ->> 'email', '')))
$$;
create or replace function public.itinera_is_owner(sid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from itinera_spaces s where s.id = sid and s.owner = auth.uid())
$$;
revoke all on function public.itinera_is_member(uuid) from public;
revoke all on function public.itinera_is_owner(uuid) from public;
grant execute on function public.itinera_is_member(uuid) to authenticated;
grant execute on function public.itinera_is_owner(uuid) to authenticated;

drop policy if exists "sp select" on public.itinera_spaces;
drop policy if exists "sp insert" on public.itinera_spaces;
drop policy if exists "sp update" on public.itinera_spaces;
drop policy if exists "sp delete" on public.itinera_spaces;
create policy "sp select" on public.itinera_spaces for select to authenticated using (owner = auth.uid() or public.itinera_is_member(id));
create policy "sp insert" on public.itinera_spaces for insert to authenticated with check (owner = auth.uid());
create policy "sp update" on public.itinera_spaces for update to authenticated using (owner = auth.uid() or public.itinera_is_member(id)) with check (owner = auth.uid() or public.itinera_is_member(id));
create policy "sp delete" on public.itinera_spaces for delete to authenticated using (owner = auth.uid());

drop policy if exists "mem select" on public.itinera_members;
drop policy if exists "mem insert" on public.itinera_members;
drop policy if exists "mem delete" on public.itinera_members;
create policy "mem select" on public.itinera_members for select to authenticated using (public.itinera_is_member(space_id));
create policy "mem insert" on public.itinera_members for insert to authenticated with check (public.itinera_is_owner(space_id) and email = lower(email));
create policy "mem delete" on public.itinera_members for delete to authenticated
  using (public.itinera_is_owner(space_id) or email = lower(coalesce(auth.jwt() ->> 'email', '')));
