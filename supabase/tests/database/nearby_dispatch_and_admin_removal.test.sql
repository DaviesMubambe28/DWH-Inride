begin;
create extension if not exists pgtap with schema extensions;
create extension if not exists postgis with schema extensions;
select no_plan();
update private.pilot_service_settings set enabled=true,opens='00:00',closes='23:59:59.999999',
  weekdays=array[1,2,3,4,5,6,7],center_latitude=-15.3292,center_longitude=28.6821,
  radius_km=100,dispatch_radius_meters=400,support_phone='+260979000001',support_email='fixture@test.invalid',
  fare_policy_approved=true,cancellation_policy_approved=true;
insert into auth.users(id,raw_user_meta_data)
select ('81000000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid,
  jsonb_build_object('full_name','Verification user '||n,'phone_number','+260971'||lpad(n::text,6,'0'))
from generate_series(1,13) n;
update public.profiles set role='rider',approval_status='approved',is_online=true
where id between '81000000-0000-0000-0000-000000000002' and '81000000-0000-0000-0000-000000000008';
update public.profiles set role='rider',approval_status='approved',is_online=false
where id='81000000-0000-0000-0000-000000000009';
update public.profiles set role='admin' where id='81000000-0000-0000-0000-000000000010';

create temporary table verification_riders(rider_id uuid primary key,label text,expected_meters double precision,
  should_match boolean,latitude double precision,longitude double precision);
insert into verification_riders
select ('81000000-0000-0000-0000-'||lpad((ordinal+1)::text,12,'0'))::uuid,label,meters,meters<=400,
  extensions.st_y(projected::extensions.geometry),extensions.st_x(projected::extensions.geometry)
from (select label,meters,ordinal,extensions.st_project(
  extensions.st_setsrid(extensions.st_makepoint(28.6821,-15.3292),4326)::extensions.geography,
  meters,radians(0)) projected
  from (values ('0 m',0.0,1),('50 m',50.0,2),('100 m',100.0,3),('399 m',399.0,4),
    ('400 m',400.0,5),('401 m',401.0,6),('1 km',1000.0,7)) d(label,meters,ordinal)) positioned;
insert into private.pilot_rider_presence(rider_id,latitude,longitude)
select rider_id,latitude,longitude from verification_riders;
insert into private.pilot_rider_presence(rider_id,latitude,longitude)
select '81000000-0000-0000-0000-000000000009',latitude,longitude from verification_riders where expected_meters=50;

select diag(format('%s expected=%s m, PostGIS geography=%s m',label,expected_meters,
  round(extensions.st_distance(extensions.st_setsrid(extensions.st_makepoint(28.6821,-15.3292),4326)::extensions.geography,
  extensions.st_setsrid(extensions.st_makepoint(longitude,latitude),4326)::extensions.geography)::numeric,3)))
from verification_riders order by expected_meters;
select ok((select max(abs(expected_meters-extensions.st_distance(
  extensions.st_setsrid(extensions.st_makepoint(28.6821,-15.3292),4326)::extensions.geography,
  extensions.st_setsrid(extensions.st_makepoint(longitude,latitude),4326)::extensions.geography)))<0.02 from verification_riders),
  'seed distances are independently verified by PostGIS geography in metres');
select ok((select min(extensions.st_distance(
  extensions.st_setsrid(extensions.st_makepoint(28.6821,-15.3292),4326)::extensions.geography,
  extensions.st_setsrid(extensions.st_makepoint(latitude,longitude),4326)::extensions.geography))>1000000 from verification_riders),
  'swapping latitude and longitude is independently detected');

set local role service_role;
select public.create_routed_trip('81000000-0000-0000-0000-000000000001',-15.3292,28.6821,
  'Original bug pickup',-15.33,28.69,'Destination',4000,600,'cash');
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000002',true);
select is((select count(*) from public.rider_available_trips),1::bigint,'authenticated 0 m rider is included');
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000003',true);
select is((select count(*) from public.rider_available_trips),1::bigint,'authenticated 50 m rider is included');
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000004',true);
select is((select count(*) from public.rider_available_trips),1::bigint,'authenticated 100 m rider is included');
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000005',true);
select is((select count(*) from public.rider_available_trips),1::bigint,'authenticated 399 m rider is included');
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000006',true);
select is((select count(*) from public.rider_available_trips),1::bigint,'authenticated exactly 400 m rider is included');
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000007',true);
select is((select count(*) from public.rider_available_trips),0::bigint,'authenticated 401 m rider is excluded');
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000008',true);
select is((select count(*) from public.rider_available_trips),0::bigint,'authenticated 1 km rider is excluded');
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000003',true);
select is((select count(*) from public.trips where status='requesting'),1::bigint,
  'original 50 m rider receives underlying realtime trip insert through RLS');
select is((select count(*) from public.rider_available_trips),1::bigint,
  'original 50 m rider receives passenger request end-to-end in feed view');
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000009',true);
select is((select count(*) from public.rider_available_trips),0::bigint,'offline rider at 50 m is excluded');
reset role;
select ok(exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='trips'),
  'underlying trips table is in realtime publication');
select is(public.pilot_dispatch_radius_meters(),400,'UI reads the database radius used by dispatch');

set local role authenticated;
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000001',true);
select throws_ok($$select public.admin_remove_person('81000000-0000-0000-0000-000000000011','abuse review')$$,
  '42501',null,'non-admin cannot remove a person');
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000010',true);
select throws_ok($$select public.admin_remove_person('81000000-0000-0000-0000-000000000010','self removal')$$,
  '22023',null,'admin cannot remove self');
select throws_ok($$select public.admin_remove_person('81000000-0000-0000-0000-000000000011','x')$$,
  '22023',null,'removal requires a durable reason');
select throws_ok($$select public.admin_remove_person('81000000-0000-0000-0000-000000000001','active trip')$$,
  '55000',null,'person with active trip cannot be removed');
select ok(public.admin_remove_person('81000000-0000-0000-0000-000000000011','confirmed duplicate account'),
  'real admin removes inactive person');
select is(public.admin_remove_person('81000000-0000-0000-0000-000000000011','repeat request'),false,'double removal returns false');
select is(public.admin_remove_person('ffffffff-ffff-ffff-ffff-ffffffffffff','not found'),false,'nonexistent person returns false');
reset role;
select is((select count(*) from auth.users where id='81000000-0000-0000-0000-000000000011'),0::bigint,
  'Auth identity and refresh-token owner are deleted');
select is((select count(*) from private.account_closures where user_id='81000000-0000-0000-0000-000000000011'),1::bigint,
  'retention closure exists');
select is((select removed_by from private.admin_person_removals where user_id='81000000-0000-0000-0000-000000000011'),
  '81000000-0000-0000-0000-000000000010'::uuid,'audit identifies actor and target');
select is((select reason from private.admin_person_removals where user_id='81000000-0000-0000-0000-000000000011'),
  'confirmed duplicate account','audit records reason');
select ok((select removed_at between transaction_timestamp()-interval '1 second' and clock_timestamp()+interval '1 second'
  from private.admin_person_removals where user_id='81000000-0000-0000-0000-000000000011'),'audit records timestamp');
select ok((select erase_after>=requested_at+interval '1 year' from private.account_closures
  where user_id='81000000-0000-0000-0000-000000000011'),'retention minimum is preserved');
select ok((select auth_user_id is null and removed_at is not null from public.profiles
  where id='81000000-0000-0000-0000-000000000011'),'retained profile is a non-login tombstone');
select ok((select count(*)>=6 from pg_constraint where contype='f' and confrelid='public.profiles'::regclass),
  'profile foreign keys remain enforced for trips payments ratings and audit records');
set local role authenticated;
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000011',true);
select is((select count(*) from public.profiles),0::bigint,'cached removed-user JWT is denied by restrictive RLS');
reset role;
select * from finish();
rollback;
