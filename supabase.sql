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

-- Shared live games. Moves are synchronized through the game row and polled by both browsers.
create table if not exists public.online_games (
  id uuid primary key default gen_random_uuid(),
  challenge_id uuid not null unique references public.challenges(id) on delete cascade,
  white_player uuid not null references public.profiles(id) on delete cascade,
  black_player uuid not null references public.profiles(id) on delete cascade,
  fen text not null default 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
  turn text not null default 'w' check (turn in ('w','b')),
  ply integer not null default 0 check (ply >= 0),
  san_moves text[] not null default '{}',
  last_san text,
  status text not null default 'active' check (status in ('active','finished')),
  result text check (result is null or result in ('1-0','0-1','1/2-1/2')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (white_player <> black_player)
);

alter table public.online_games enable row level security;
revoke all on public.online_games from anon;
grant select, insert, update on public.online_games to authenticated;

drop policy if exists "Players can view their online games" on public.online_games;
create policy "Players can view their online games" on public.online_games
for select to authenticated using (auth.uid() = white_player or auth.uid() = black_player);

drop policy if exists "Challenge recipient starts accepted game" on public.online_games;
create policy "Challenge recipient starts accepted game" on public.online_games
for insert to authenticated with check (
  auth.uid() = black_player and ply = 0 and turn = 'w' and status = 'active'
  and exists (
    select 1 from public.challenges c
    where c.id = challenge_id and c.status = 'accepted'
      and c.sender = white_player and c.recipient = black_player
  )
);

drop policy if exists "Players can submit online game moves" on public.online_games;
create policy "Players can submit online game moves" on public.online_games
for update to authenticated
using (auth.uid() = white_player or auth.uid() = black_player)
with check (auth.uid() = white_player or auth.uid() = black_player);

create or replace function public.guard_online_game_move()
returns trigger language plpgsql set search_path = '' as $$
begin
  if old.status <> 'active' then
    raise exception 'This game is already finished';
  end if;
  if auth.uid() is distinct from (case old.turn
    when 'w' then old.white_player else old.black_player end) then
    raise exception 'It is not your turn';
  end if;
  if new.id <> old.id or new.challenge_id <> old.challenge_id
     or new.white_player <> old.white_player or new.black_player <> old.black_player then
    raise exception 'Game participants cannot be changed';
  end if;
  if new.ply <> old.ply + 1 or new.turn <> (case old.turn when 'w' then 'b' else 'w' end)
     or new.fen = '' or new.last_san is null
     or cardinality(new.san_moves) <> old.ply + 1
     or new.san_moves[cardinality(new.san_moves)] <> new.last_san
     or (old.ply > 0 and new.san_moves[1:old.ply] is distinct from old.san_moves) then
    raise exception 'Invalid move update';
  end if;
  if new.status = 'finished' and new.result is null then
    raise exception 'A finished game needs a result';
  end if;
  if new.status = 'active' and new.result is not null then
    raise exception 'An active game cannot have a result';
  end if;
  new.updated_at := pg_catalog.now();
  return new;
end;
$$;

drop trigger if exists online_game_move_guard on public.online_games;
create trigger online_game_move_guard before update on public.online_games
for each row execute function public.guard_online_game_move();

create index if not exists online_games_white_status on public.online_games(white_player,status,updated_at desc);
create index if not exists online_games_black_status on public.online_games(black_player,status,updated_at desc);
