-- Run after challenge.sql. The Edge Function authenticates the current identity.
begin;
grant delete on lettrix.rounds to service_role;
create or replace function public.lettrix_delete_scores(p_player text)
returns jsonb language sql security invoker set search_path = '' as $$
  delete from lettrix.rounds where player = p_player and p_player ~ '^[a-f0-9]{64}$';
  select '[]'::jsonb;
$$;
revoke execute on function public.lettrix_delete_scores(text) from public, anon, authenticated;
grant execute on function public.lettrix_delete_scores(text) to service_role;
commit;
