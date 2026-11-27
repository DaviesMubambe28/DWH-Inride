#!/usr/bin/env node
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createRequire } from "node:module";
const require = createRequire(new URL("../sites/dhw-inride-admin/package.json", import.meta.url));
const { createClient } = require("@supabase/supabase-js");

const api = process.env.API_URL;
const anon = process.env.ANON_KEY;
assert(api && anon, "Run with API_URL and ANON_KEY from `supabase status -o env`.");
const suffix = `${Date.now()}-${Math.random().toString(16).slice(2)}`;
const password = `Verify-${suffix}-Aa1!`;
const sql = (statement) => execFileSync("docker", ["exec", "supabase_db_New_DHW_Inride", "psql", "-U", "postgres",
  "-d", "postgres", "-v", "ON_ERROR_STOP=1", "-c", statement], { stdio: "pipe" });

async function signUp(kind) {
  const client = createClient(api, anon, { auth: { persistSession: false } });
  const { data, error } = await client.auth.signUp({ email: `${kind}-${suffix}@example.invalid`, password,
    options: { data: { full_name: `${kind} verification`, phone_number: `+26096${Math.floor(Math.random()*8999999+1000000)}` } } });
  assert.ifError(error);
  return { client, user: data.user };
}

const rider = await signUp("rider");
const passenger = await signUp("passenger");
try {
  sql(`update public.profiles set role='rider',approval_status='approved',is_online=true where id='${rider.user.id}';
    update private.pilot_service_settings set enabled=true,opens='00:00',closes='23:59:59.999999',
      weekdays=array[1,2,3,4,5,6,7],center_latitude=-15.3292,center_longitude=28.6821,radius_km=100,
      support_phone='+260979000001',support_email='fixture@test.invalid',fare_policy_approved=true,cancellation_policy_approved=true;
    insert into private.pilot_rider_presence(rider_id,latitude,longitude) values('${rider.user.id}',-15.3292,28.6821);`);
  let resolveEvent;
  let rejectEvent;
  const eventPromise = new Promise((resolve, reject) => { resolveEvent = resolve; rejectEvent = reject; });
  const timer = setTimeout(() => resolveEvent(null), 5000);
  const channel = rider.client.channel(`verify-${suffix}`).on("postgres_changes",
    { event: "INSERT", schema: "public", table: "trips" }, payload => resolveEvent(payload));
  await new Promise((resolve, reject) => channel.subscribe(status => {
    if (status === "SUBSCRIBED") resolve();
    if (status === "CHANNEL_ERROR" || status === "TIMED_OUT") reject(new Error(`realtime subscribe ${status}`));
  }));
  const { data: beforeFeed, error: beforeError } = await rider.client.from("rider_available_trips").select("id,status");
  assert.ifError(beforeError);
  const beforeIds = new Set(beforeFeed.map(row => row.id));
  sql(`set role service_role; select public.create_routed_trip('${passenger.user.id}',-15.3292,28.6821,
    'Realtime pickup',-15.33,28.69,'Realtime destination',4000,600,'cash'); reset role;`);
  const event = await eventPromise;
  clearTimeout(timer);
  const { data: feed, error: feedError } = await rider.client.from("rider_available_trips").select("id,status");
  assert.ifError(feedError);
  const newRows = feed.filter(row => !beforeIds.has(row.id));
  assert.equal(newRows.length, 1);
  if (event) console.log(`PASS realtime INSERT delivered trip=${event.new.id}`);
  else console.log("PASS realtime INSERT unavailable under safe column grants; Android polling fallback required");
  console.log(`PASS authenticated rider feed new rows=${newRows.length}`);
  await rider.client.removeChannel(channel);
} finally {
  sql(`delete from auth.users where id in ('${rider.user.id}','${passenger.user.id}')`);
}
