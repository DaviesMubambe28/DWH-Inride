begin;
create extension if not exists postgis with schema extensions;

alter table public.profiles add column if not exists removed_at timestamptz;
alter table private.pilot_service_settings
  add column if not exists dispatch_radius_meters integer not null default 400
  check (dispatch_radius_meters between 50 and 5000);
create table if not exists private.admin_person_removals (
  user_id uuid primary key references public.profiles(id),
  removed_by uuid not null references public.profiles(id),
  reason text not null check (char_length(reason) between 3 and 500),
  removed_at timestamptz not null default now()
);
revoke all on private.admin_person_removals from public, anon, authenticated;

create or replace function private.pilot_distance_meters(
  p_lat_a double precision, p_lng_a double precision,
  p_lat_b double precision, p_lng_b double precision
) returns double precision
language sql immutable set search_path = '' as $$
  select 6371008.8 * 2 * asin(sqrt(least(1.0, greatest(0.0,
    power(sin(radians(p_lat_b - p_lat_a) / 2), 2)
    + cos(radians(p_lat_a)) * cos(radians(p_lat_b))
    * power(sin(radians(p_lng_b - p_lng_a) / 2), 2)
  ))))
$$;
revoke all on function private.pilot_distance_meters(double precision, double precision, double precision, double precision)
  from public, anon, authenticated;
grant execute on function private.pilot_distance_meters(double precision, double precision, double precision, double precision)
  to authenticated;

-- Dispatch is intentionally local: a rider receives only requests whose pickup
-- is no more than 400 metres from their latest fresh availability position.
drop view if exists public.rider_available_trips;
create view public.rider_available_trips
with (security_barrier = true)
as
select t.id, t.status, t.pickup_lat, t.pickup_lng, t.dropoff_lat, t.dropoff_lng, t.created_at
from public.trips t
join private.pilot_rider_presence presence on presence.rider_id = (select auth.uid())
cross join private.pilot_service_settings settings
where t.status = 'requesting'
  and t.rider_id is null
  and (select private.is_online_approved_rider())
  and extensions.st_dwithin(
    extensions.st_setsrid(extensions.st_makepoint(presence.longitude,presence.latitude),4326)::extensions.geography,
    extensions.st_setsrid(extensions.st_makepoint(t.pickup_lng,t.pickup_lat),4326)::extensions.geography,
    settings.dispatch_radius_meters
  );
revoke all on public.rider_available_trips from public, anon;
grant select on public.rider_available_trips to authenticated;

create or replace function public.admin_remove_person(p_user_id uuid, p_reason text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := (select auth.uid());
  deadline timestamptz;
begin
  if actor is null or not private.is_admin() then
    raise exception 'admin access required' using errcode = '42501';
  end if;
  if p_user_id is null or p_user_id = actor then
    raise exception 'an admin cannot remove their own access' using errcode = '22023';
  end if;
  if p_reason is null or char_length(btrim(p_reason)) not between 3 and 500 then
    raise exception 'removal reason must be between 3 and 500 characters' using errcode = '22023';
  end if;
  perform 1 from public.profiles where id = p_user_id and removed_at is null for update;
  if not found then return false; end if;
  if exists (
    select 1 from public.trips
    where (passenger_id = p_user_id or rider_id = p_user_id)
      and status in ('requesting', 'accepted', 'arrived', 'in_progress')
  ) then
    raise exception 'finish or cancel active trips before removing this person' using errcode = '55000';
  end if;

  update public.profiles set is_online = false, removed_at = coalesce(removed_at, now()) where id = p_user_id;
  delete from public.device_push_tokens where user_id = p_user_id;
  delete from private.pilot_rider_presence where rider_id = p_user_id;
  update private.push_outbox set state = 'cancelled', fcm_token = '', lease = null, leased_until = null
    where recipient_id = p_user_id and state in ('pending', 'sending');
  select greatest(now() + account_retention, now() + trip_retention,
    now() + coalesce(location_retention, account_retention))
    into deadline from private.retention_policy where id;
  insert into private.account_closures(user_id, erase_after)
    values (p_user_id, deadline)
    on conflict (user_id) do nothing;
  insert into private.admin_person_removals(user_id, removed_by, reason)
    values (p_user_id, actor, btrim(p_reason))
    on conflict (user_id) do nothing;
  delete from auth.users where id = p_user_id;
  return true;
end $$;
revoke all on function public.admin_remove_person(uuid, text) from public, anon;
grant execute on function public.admin_remove_person(uuid, text) to authenticated;

create or replace function public.pilot_dispatch_radius_meters()
returns integer language sql stable security definer set search_path = '' as $$
  select dispatch_radius_meters from private.pilot_service_settings where singleton
$$;
revoke all on function public.pilot_dispatch_radius_meters() from public;
grant execute on function public.pilot_dispatch_radius_meters() to anon, authenticated, service_role;

commit;
