-- Desk Sessions world leaderboard (v53). Paste all of this into Supabase > SQL Editor > New query > Run.
-- One row per rider per board (their best). Players never touch the table directly: everything goes through the three functions below.

create table if not exists public.ds_scores (
  player_id  uuid        not null,
  name       text        not null,
  ride       text        not null check (ride in ('sk','bmx','sc')),
  spot       text        not null check (spot in ('all','home','work','streets','yard')),
  cat        text        not null check (cat in ('score','dist','combo')),
  value      bigint      not null check (value > 0),
  updated_at timestamptz not null default now(),
  primary key (player_id, ride, spot, cat)
);
create index if not exists ds_scores_board on public.ds_scores (ride, spot, cat, value desc, updated_at);
alter table public.ds_scores enable row level security;
revoke all on public.ds_scores from anon, authenticated;

-- keep a rider's best; ignore impossible values; clean the name
create or replace function public.ds_submit(p_player uuid, p_name text, p_ride text, p_spot text, p_cat text, p_value bigint)
returns void language plpgsql security definer set search_path = public as $$
declare cap bigint := case p_cat when 'score' then 50000000 when 'dist' then 500000 else 20000000 end;
begin
  if p_value is null or p_value <= 0 or p_value > cap then return; end if;
  if p_ride not in ('sk','bmx','sc') or p_spot not in ('all','home','work','streets','yard') or p_cat not in ('score','dist','combo') then return; end if;
  p_name := left(trim(regexp_replace(coalesce(p_name,''), '[^A-Za-z0-9 _.\-]', '', 'g')), 16);
  if length(p_name) < 3 then p_name := 'Rider'; end if;
  insert into ds_scores as s (player_id, name, ride, spot, cat, value, updated_at)
  values (p_player, p_name, p_ride, p_spot, p_cat, p_value, now())
  on conflict (player_id, ride, spot, cat) do update
    set name = excluded.name,
        value = greatest(s.value, excluded.value),
        updated_at = case when excluded.value > s.value then now() else s.updated_at end;
end $$;

create or replace function public.ds_rename(p_player uuid, p_name text)
returns void language plpgsql security definer set search_path = public as $$
begin
  p_name := left(trim(regexp_replace(coalesce(p_name,''), '[^A-Za-z0-9 _.\-]', '', 'g')), 16);
  if length(p_name) < 3 then return; end if;
  update ds_scores set name = p_name where player_id = p_player;
end $$;

-- a page of the board, plus your own place and the rider right above you
create or replace function public.ds_board(p_ride text, p_spot text, p_cat text, p_player uuid, p_limit int default 50, p_offset int default 0)
returns json language sql stable security definer set search_path = public as $$
  with r as (
    select player_id, name, value, row_number() over (order by value desc, updated_at asc) as rk
    from ds_scores where ride = p_ride and spot = p_spot and cat = p_cat
  ), m as (select * from r where player_id = p_player)
  select json_build_object(
    'total', (select count(*) from r),
    'rows',  (select coalesce(json_agg(json_build_object('rank', rk, 'name', name, 'v', value, 'me', player_id = p_player) order by rk), '[]'::json)
              from (select * from r order by rk limit least(greatest(p_limit,1),100) offset greatest(p_offset,0)) q),
    'me',    (select json_build_object('rank', rk, 'name', name, 'v', value) from m),
    'ahead', (select json_build_object('rank', r.rk, 'name', r.name, 'v', r.value) from r, m where r.rk = m.rk - 1)
  );
$$;

grant execute on function public.ds_submit(uuid,text,text,text,text,bigint) to anon, authenticated;
grant execute on function public.ds_rename(uuid,text) to anon, authenticated;
grant execute on function public.ds_board(text,text,text,uuid,int,int) to anon, authenticated;
