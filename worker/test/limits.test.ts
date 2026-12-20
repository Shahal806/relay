import test from "node:test";
import assert from "node:assert/strict";
import { freeCredentials } from "../src/policy.ts";
const plan = {
  current_plan: "FREE",
  current_period_usage_gb: 3,
  limit_before_avarage_gb: 10,
  is_overage_available: false,
};
test("deny a paid, billable, unknown, exhausted or unreachable plan before issuing any credentials", async () => {
  for (const reply of [
    { ...plan, current_plan: "STARTUP" },
    { ...plan, is_overage_available: true },
    { ...plan, current_period_usage_gb: 10 },
    { ...plan, current_period_usage_gb: 12, limit_before_avarage_gb: 15 },
    { ...plan, limit_before_avarage_gb: 2 },
    { ...plan, current_period_usage_gb: null },
    {},
    null,
  ]) {
    let issued = false;
    const response = await freeCredentials(
      "key",
      "12345678",
      "127.0.0.1",
      async (url) => {
        if (!String(url).endsWith("/usage/current")) issued = true;
        if (!reply) throw Error("offline");
        return Response.json(reply);
      },
    );
    assert.equal(issued, false);
    assert.deepEqual(response, []);
  }
});
test("provider enforces concurrent quota while the worker allows only active free accounts", async () => {
  let grants = 0,
    checks = 0;
  const provider: typeof fetch = async (url, init) => {
    if (String(url).endsWith("/usage/current")) {
      checks++;
      return Response.json(plan);
    }
    assert.ok(String(url).endsWith("/credentials/ice"));
    assert.equal(init?.method, "POST");
    return ++grants === 1
      ? Response.json({
          iceServers: [
            {
              urls: ["turn:test"],
              username: "temporary",
              credential: "issued",
            },
          ],
        })
      : new Response(null, { status: 429 });
  };
  const issued = await Promise.all(
    ["a", "b"].map((room) =>
      freeCredentials("key", room, "127.0.0.1", provider),
    ),
  );
  assert.deepEqual(
    issued.map((s) => s.length),
    [1, 0],
  );
  assert.deepEqual(
    await freeCredentials(undefined, "a", "127.0.0.1", provider),
    [],
  );
  assert.equal(checks, 2);
  assert.equal(grants, 2);
});
