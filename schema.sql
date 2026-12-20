-- VEYRO database schema (Supabase / Postgres)
-- Run in Supabase: SQL Editor > New query. Only on an EMPTY project (it creates tables).

create table profiles (
  id uuid primary key references auth.users on delete cascade,
  username text unique not null,
  full_name text,
  avatar text default '😎',
  created_at timestamptz default now()
);
create table posts (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references profiles(id) on delete cascade,
  kind text default 'note',
  body text not null,
  is_public boolean default false,
  created_at timestamptz default now()
);
create table comments (
  id bigint generated always as identity primary key,
  post_id bigint not null references posts(id) on delete cascade,
  user_id uuid not null default auth.uid() references profiles(id) on delete cascade,
  body text not null,
  created_at timestamptz default now()
);
create table likes (
  post_id bigint references posts(id) on delete cascade,
  user_id uuid default auth.uid() references profiles(id) on delete cascade,
  primary key (post_id, user_id)
);
create table groups (
  id bigint generated always as identity primary key,
  name text not null,
  kind text default 'study',
  owner_id uuid not null default auth.uid() references profiles(id),
  created_at timestamptz default now()
);
create table group_members (
  group_id bigint references groups(id) on delete cascade,
  user_id uuid default auth.uid() references profiles(id) on delete cascade,
  primary key (group_id, user_id)
);
create table messages (
  id bigint generated always as identity primary key,
  sender_id uuid not null default auth.uid() references profiles(id),
  receiver_id uuid references profiles(id),
  group_id bigint references groups(id) on delete cascade,
  body text not null,
  created_at timestamptz default now(),
  check ((receiver_id is null) <> (group_id is null))
);
create table files (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references profiles(id) on delete cascade,
  name text not null,
  path text,
  size_bytes bigint,
  created_at timestamptz default now()
);

alter table profiles enable row level security;
alter table posts enable row level security;
alter table comments enable row level security;
alter table likes enable row level security;
alter table groups enable row level security;
alter table group_members enable row level security;
alter table messages enable row level security;
alter table files enable row level security;

create policy "p_read" on profiles for select to authenticated using (true);
create policy "p_ins" on profiles for insert to authenticated with check (id = auth.uid());
create policy "p_upd" on profiles for update to authenticated using (id = auth.uid());

create policy "po_read" on posts for select to authenticated using (true);
create policy "po_ins" on posts for insert to authenticated with check (user_id = auth.uid());
create policy "po_del" on posts for delete to authenticated using (user_id = auth.uid());

create policy "c_read" on comments for select to authenticated using (true);
create policy "c_ins" on comments for insert to authenticated with check (user_id = auth.uid());
create policy "c_del" on comments for delete to authenticated using (user_id = auth.uid());

create policy "l_read" on likes for select to authenticated using (true);
create policy "l_ins" on likes for insert to authenticated with check (user_id = auth.uid());
create policy "l_del" on likes for delete to authenticated using (user_id = auth.uid());

create policy "g_read" on groups for select to authenticated using (true);
create policy "g_ins" on groups for insert to authenticated with check (owner_id = auth.uid());

create policy "gm_read" on group_members for select to authenticated using (true);
create policy "gm_ins" on group_members for insert to authenticated with check (user_id = auth.uid());
create policy "gm_del" on group_members for delete to authenticated using (user_id = auth.uid());

create policy "m_read" on messages for select to authenticated using (
  sender_id = auth.uid() or receiver_id = auth.uid()
  or group_id in (select group_id from group_members where user_id = auth.uid()));
create policy "m_ins" on messages for insert to authenticated with check (
  sender_id = auth.uid()
  and (group_id is null or group_id in (select group_id from group_members where user_id = auth.uid())));

create policy "f_read" on files for select to authenticated using (true);
create policy "f_ins" on files for insert to authenticated with check (user_id = auth.uid());
create policy "f_del" on files for delete to authenticated using (user_id = auth.uid());

grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage, select on all sequences in schema public to authenticated;

-- Part 2: auto-create a profile when a user signs up
create or replace function public.handle_new_user() returns trigger language plpgsql security definer set search_path = public as $fn$ begin insert into public.profiles (id, username, full_name) values (new.id, 'user' || substr(md5(random()::text), 1, 6), new.raw_user_meta_data->>'full_name'); return new; end $fn$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users for each row execute function public.handle_new_user();

-- Part 3: file storage (bucket + policies). Run in the SAME project as the tables above.
insert into storage.buckets (id, name, public, file_size_limit)
values ('files', 'files', false, 10485760)
on conflict (id) do nothing;

create policy "files_read" on storage.objects for select to authenticated
using (bucket_id = 'files');

create policy "files_ins" on storage.objects for insert to authenticated
with check (bucket_id = 'files' and (storage.foldername(name))[1] = auth.uid()::text);

create policy "files_del" on storage.objects for delete to authenticated
using (bucket_id = 'files' and (storage.foldername(name))[1] = auth.uid()::text);
