import assert from "node:assert/strict";
import test from "node:test";
import { createNaverHandler } from "./handler.ts";

const origin = "https://gains-and-guide.vercel.app";
const project = "https://project.invalid";
const identity = { provider: "custom:naver", id: "fallback", identity_data: { sub: "subject" } };

async function run({
  method = "POST", headers = {}, body = { provider_token: "fake-naver" },
  identities = [identity], id = "subject", nickname = "  운동\u200B  친구 ", authStatus = 200,
} = {}) {
  const calls = [];
  const handler = createNaverHandler(project, "fake-anon", async (url, opts) => {
    calls.push([String(url), opts.headers, opts.redirect]);
    if (calls.length === 1) {
      return Response.json({ id: "account", identities, user_metadata: { sub: "subject" } }, { status: authStatus });
    }
    return Response.json({ resultcode: "00", response: { id, nickname, email: "ignored@example.invalid" } });
  });
  const response = await handler(new Request(project, {
    method, headers: { origin, authorization: "Bearer fake-session", "content-type": "application/json", ...headers },
    body: method === "POST" ? JSON.stringify(body) : undefined,
  }));
  assert.equal(response.headers.get("cache-control"), "no-store");
  assert.equal(response.headers.get("access-control-allow-origin"), origin);
  return [response.status, response.status === 204 ? null : await response.json(), calls];
}

test("only sends each credential to its own endpoint and returns only a cleaned nickname", async () => {
  assert.deepEqual(await run(), [200, { nickname: "운동 친구" }, [
    [project + "/auth/v1/user", { authorization: "Bearer fake-session", apikey: "fake-anon" }, "error"],
    ["https://openapi.naver.com/v1/nid/me", { authorization: "Bearer fake-naver" }, "error"],
  ]]);
  assert.equal((await run({ identities: [{ ...identity, identity_data: {} }], id: "fallback" }))[0], 200);
});

test("invalid requests and preflight make no upstream calls", async () => {
  assert.deepEqual(await run({ method: "OPTIONS" }), [204, null, []]);
  for (const [options, status] of [
    [{ headers: { origin: "https://untrusted.invalid" } }, 403],
    [{ headers: { authorization: "" } }, 401], [{ method: "GET" }, 405],
    [{ body: { provider_token: "a\nb" } }, 400], [{ body: { provider_token: "a", id: "subject" } }, 400],
  ]) assert.deepEqual(await run(options), [status, { nickname: null }, []]);
});

test("failed authentication or no linked Naver identity stops before Naver", async () => {
  for (const [options, status] of [
    [{ authStatus: 401 }, 401], [{ identities: [{ ...identity, provider: "google" }] }, 403],
  ]) {
    const [code, result, calls] = await run(options);
    assert.deepEqual([code, result, calls.length], [status, { nickname: null }, 1]);
  }
});

test("does not substitute another identifier for an existing OIDC subject", async () => {
  for (const id of ["other", "fallback", "account"]) {
    assert.deepEqual((await run({ id })).slice(0, 2), [403, { nickname: null }]);
  }
});

test("filters missing names, emails and IDs, truncates by code point", async () => {
  for (const nickname of [null, " ", "subject", "account", "x@example.invalid"]) {
    assert.deepEqual((await run({ nickname })).slice(0, 2), [204, null]);
  }
  assert.deepEqual((await run({ nickname: "🌱".repeat(40) }))[1], { nickname: "🌱".repeat(32) });
});
