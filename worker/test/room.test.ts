import test from "node:test";
import assert from "node:assert/strict";
import { admit, parse, limit, credentials } from "../src/policy.ts";
test("room expires, refuses replay, missing host and third peer", () => {
  assert.equal(admit([], "host", 0, 0), true);
  assert.equal(admit([], "guest", 0, 0), false);
  assert.equal(admit(["host"], "guest", 0, 299999), true);
  assert.equal(admit(["host"], "guest", 0, 300000), false);
  assert.equal(admit(["host", "guest"], "guest", 0, 1), false);
  assert.equal(admit(["host"], "host", 0, 1), false);
});
test("only allow bounded signaling, never files", () => {
  assert.equal(parse('{"type":"file"}'), null);
  assert.equal(parse("{"), null);
  assert.equal(
    parse('{"type":"offer","sdp":"' + "a".repeat(70000) + '"}'),
    null,
  );
  assert.deepEqual(parse('{"type":"offer","sdp":"hello","extra":"secret"}'), {
    type: "offer",
    sdp: "hello",
  });
  assert.equal(limit(60, 60), false);
});
test("no billing escalation on failures or quota, no master key in responses", async () => {
  for (const status of [429, 500]) {
    const reply = await credentials(
      "secret",
      "123456",
      "127.0.0.1",
      async () => new Response("secret", { status }),
    );
    assert.deepEqual(reply, []);
  }
  assert.deepEqual(
    await credentials("secret", "123456", "127.0.0.1", async () => {
      throw Error();
    }),
    [],
  );
  const servers = [
    { urls: ["turn:x"], credential: "temporary", username: "user" },
  ];
  assert.deepEqual(
    await credentials("secret", "123456", "127.0.0.1", async () =>
      Response.json({ iceServers: servers, token: "secret" }),
    ),
    servers,
  );
});
