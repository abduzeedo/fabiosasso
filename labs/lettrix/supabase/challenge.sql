alter table lettrix.rounds add column challenge boolean not null default false;
create index rounds_challenge_day on lettrix.rounds(day,player,score desc) where challenge;
create function public.lettrix_daily_rankings(p_player text,p_round uuid default null,
  p_tag text default null,p_score integer default null,p_words integer default null,p_day date default null,p_daily boolean default false)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare today date := (now() at time zone 'UTC')::date;
begin
  if p_round is not null then
    if p_day is null or p_day not between today-1 and today then raise exception 'Invalid date'; end if;
    insert into lettrix.rounds(player,round_id,tag,score,words,day,daily,challenge)
      values(p_player,p_round,p_tag,p_score,p_words,p_day,p_daily,true)
      on conflict do nothing;
  end if;
  return (with best as (
    select distinct on (player) player,tag,score,words,daily,posted
    from lettrix.rounds where challenge and day=today
    order by player,score desc,posted,round_id
  ), ranked as (
    select row_number() over(order by score desc,posted,player) as rank,
      tag,score,words,daily,player=p_player as mine from best
  ) select coalesce(jsonb_agg(to_jsonb(r) order by rank),'[]'::jsonb)
      from ranked r where rank<=50 or mine);
end $$;
revoke execute on function public.lettrix_daily_rankings from public,anon,authenticated;
grant usage on schema lettrix to service_role;
grant select,insert on lettrix.rounds to service_role;
grant execute on function public.lettrix_daily_rankings to service_role;
