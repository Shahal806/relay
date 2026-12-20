import test from "node:test";
import assert from "node:assert/strict";
import { parse, credentials } from "../src/policy.ts";
test("route metadata survives reordered forwarding signals", () => {
  for (const msg of [
    { type: "ready" },
    { type: "offer", sdp: "s" },
    { type: "answer", sdp: "s" },
    { type: "ice", candidate: "c", mid: null, index: 0 },
  ]) {
    const frame = { ...msg, generation: 1 };
    assert.deepEqual(parse(JSON.stringify(frame)), frame);
  }
  assert.equal(parse('{"type":"ready","generation":2}'), null);
});
test("two requests at the last free allocation never escalate or retry", async () => {
  let calls = 0;
  const provider = async () =>
    ++calls === 1
      ? Response.json({
          iceServers: [
            { urls: ["turn:test"], credential: "temporary", username: "demo" },
          ],
        })
      : new Response(null, { status: 429 });
  const result = await Promise.all(
    ["a", "b"].map((room) => credentials("key", room, "127.0.0.1", provider)),
  );
  assert.equal(calls, 2);
  assert.deepEqual(
    result.map((s) => s.length),
    [1, 0],
  );
  assert.deepEqual(
    await credentials(undefined, "c", "127.0.0.1", provider),
    [],
  );
  assert.equal(calls, 2);
});
