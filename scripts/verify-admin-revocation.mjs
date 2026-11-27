#!/usr/bin/env node
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";

const api = process.env.API_URL;
const anon = process.env.ANON_KEY;
assert(api && anon, "Run with API_URL and ANON_KEY from `supabase status -o env`.");
const suffix = `${Date.now()}-${Math.random().toString(16).slice(2)}`;
const password = `Verify-${suffix}-Aa1!`;

async function signUp(kind) {
  const response = await fetch(`${api}/auth/v1/signup`, {
    method: "POST",
    headers: { apikey: anon, "Content-Type": "application/json" },
    body: JSON.stringify({ email: `${kind}-${suffix}@example.invalid`, password,
      data: { full_name: `${kind} verification`, phone_number: `+26097${Math.floor(Math.random()*8999999+1000000)}` } }),
  });
  const body = await response.json();
  assert.equal(response.status, 200, `${kind} signup failed: ${JSON.stringify(body)}`);
  return body;
}

const admin = await signUp("admin");
const target = await signUp("target");
try {
  execFileSync("docker", ["exec", "supabase_db_New_DHW_Inride", "psql", "-U", "postgres", "-d", "postgres",
    "-v", "ON_ERROR_STOP=1", "-c", `update public.profiles set role='admin' where id='${admin.user.id}'`], { stdio: "ignore" });
  const remove = await fetch(`${api}/rest/v1/rpc/admin_remove_person`, {
    method: "POST",
    headers: { apikey: anon, Authorization: `Bearer ${admin.access_token}`, "Content-Type": "application/json" },
    body: JSON.stringify({ p_user_id: target.user.id, p_reason: "automated revocation verification" }),
  });
  const removalBody = await remove.json();
  assert.equal(remove.status, 200, `admin removal failed: ${JSON.stringify(removalBody)}`);
  assert.equal(removalBody, true);
  const refresh = await fetch(`${api}/auth/v1/token?grant_type=refresh_token`, {
    method: "POST", headers: { apikey: anon, "Content-Type": "application/json" },
    body: JSON.stringify({ refresh_token: target.refresh_token }),
  });
  assert.equal(refresh.ok, false, "removed user's refresh token unexpectedly remained valid");
  console.log(`PASS admin removal RPC status=${remove.status}`);
  console.log(`PASS removed-user refresh rejected status=${refresh.status}`);
} finally {
  execFileSync("docker", ["exec", "supabase_db_New_DHW_Inride", "psql", "-U", "postgres", "-d", "postgres",
    "-c", `delete from auth.users where id='${admin.user.id}'`], { stdio: "ignore" });
}
