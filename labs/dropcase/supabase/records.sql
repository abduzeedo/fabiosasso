create schema if not exists lettrix;
revoke all on schema lettrix from public,anon,authenticated;
create table lettrix.rounds (
  player text not null,
  round_id uuid not null,
  tag text not null check(tag ~ '^[A-Z0-9_]{1,12}$'),
  score integer not null check(score > 0),
  words integer not null check(words > 0),
  day date not null,
  daily boolean not null,
  posted timestamptz not null default now(),
  primary key (player,round_id)
);
alter table lettrix.rounds enable row level security;
create index on lettrix.rounds(day,player,score desc);
create index on lettrix.rounds(player,score desc);
create function public.lettrix_rankings(p_player text,p_today boolean,p_round uuid default null,
  p_tag text default null,p_score integer default null,p_words integer default null,p_day date default null,p_daily boolean default false)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare today date := (now() at time zone 'UTC')::date;
begin
  if p_round is not null then
    if p_day is null or p_day not between today-1 and today then raise exception 'Invalid date'; end if;
    insert into lettrix.rounds(player,round_id,tag,score,words,day,daily)
      values(p_player,p_round,p_tag,p_score,p_words,p_day,p_daily)
      on conflict do nothing;
  end if;
  return (with best as (
    select distinct on (player) player,tag,score,words,daily,posted
    from lettrix.rounds where not p_today or day=today
    order by player,score desc,posted,round_id
  ), ranked as (
    select row_number() over(order by score desc,posted,player) as rank,
      tag,score,words,daily,player=p_player as mine from best
  ) select coalesce(jsonb_agg(to_jsonb(r) order by rank),'[]'::jsonb)
      from ranked r where rank<=50 or mine);
end $$;
revoke execute on function public.lettrix_rankings from public,anon,authenticated;
grant usage on schema lettrix to service_role;
grant select,insert on lettrix.rounds to service_role;
grant execute on function public.lettrix_rankings to service_role;
