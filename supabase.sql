-- In Supabase: SQL Editor -> New query -> paste all -> Run.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text not null unique check (username ~ '^[A-Za-z0-9_]{3,20}$'),
  created_at timestamptz not null default now()
);

create or replace function public.new_profile()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles(id, username)
  values (new.id, new.raw_user_meta_data->>'username');
  return new;
end;
$$;

drop trigger if exists auth_user_profile on auth.users;
create trigger auth_user_profile after insert on auth.users
for each row execute procedure public.new_profile();

create table if not exists public.friend_requests (
  id uuid primary key default gen_random_uuid(),
  sender uuid not null references public.profiles(id) on delete cascade,
  recipient uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending' check(status in ('pending','accepted','declined')),
  created_at timestamptz not null default now(),
  check(sender <> recipient),
  unique(sender, recipient)
);

create table if not exists public.challenges (
  id uuid primary key default gen_random_uuid(),
  sender uuid not null references public.profiles(id) on delete cascade,
  recipient uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending' check(status in ('pending','accepted','declined')),
  created_at timestamptz not null default now(),
  check(sender <> recipient)
);

alter table public.profiles enable row level security;
alter table public.friend_requests enable row level security;
alter table public.challenges enable row level security;

revoke all on public.profiles, public.friend_requests, public.challenges from anon;
grant select on public.profiles to authenticated;
grant select, insert, update, delete on public.friend_requests to authenticated;
grant select, insert, update on public.challenges to authenticated;

drop policy if exists "Signed in users can find usernames" on public.profiles;
create policy "Signed in users can find usernames" on public.profiles
for select to authenticated using (true);

drop policy if exists "Friend requests visible to participants" on public.friend_requests;
create policy "Friend requests visible to participants" on public.friend_requests
for select to authenticated using (auth.uid() = sender or auth.uid() = recipient);
drop policy if exists "Send own friend request" on public.friend_requests;
create policy "Send own friend request" on public.friend_requests
for insert to authenticated with check (auth.uid() = sender and status = 'pending');
drop policy if exists "Recipient answers friend request" on public.friend_requests;
create policy "Recipient answers friend request" on public.friend_requests
for update to authenticated using (auth.uid() = recipient and status = 'pending')
with check (auth.uid() = recipient and status in ('accepted','declined'));
drop policy if exists "Sender cancels pending friend request" on public.friend_requests;
create policy "Sender cancels pending friend request" on public.friend_requests
for delete to authenticated using (auth.uid() = sender and status = 'pending');

drop policy if exists "Challenges visible to participants" on public.challenges;
create policy "Challenges visible to participants" on public.challenges
for select to authenticated using (auth.uid() = sender or auth.uid() = recipient);
drop policy if exists "Send challenge to accepted friend" on public.challenges;
create policy "Send challenge to accepted friend" on public.challenges
for insert to authenticated with check (
  auth.uid() = sender and status = 'pending' and exists (
    select 1 from public.friend_requests f
    where f.status = 'accepted' and
      ((f.sender = sender and f.recipient = recipient) or
       (f.sender = recipient and f.recipient = sender))
  )
);
drop policy if exists "Recipient answers challenge" on public.challenges;
create policy "Recipient answers challenge" on public.challenges
for update to authenticated using (auth.uid() = recipient and status = 'pending')
with check (auth.uid() = recipient and status in ('accepted','declined'));

create index if not exists friend_requests_recipient_status on public.friend_requests(recipient,status);
create index if not exists friend_requests_sender_status on public.friend_requests(sender,status);
create index if not exists challenges_recipient_status on public.challenges(recipient,status);
create index if not exists challenges_sender_status on public.challenges(sender,status);
