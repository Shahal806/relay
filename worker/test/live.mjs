import assert from "node:assert/strict";
import { once } from "node:events";
const code = Math.floor(10000000 + Math.random() * 90000000);
const base = "ws://127.0.0.1:8787/room/" + code + "/";
const host = new WebSocket(base + "host");
const read = async (ws) =>
  JSON.parse(
    (await once(ws, "message", { signal: AbortSignal.timeout(6000) }))[0].data,
  );
assert.equal((await read(host)).type, "waiting");
const guest = new WebSocket(base + "guest");
await Promise.all(
  [host, guest].map(async (ws) =>
    assert.equal((await read(ws)).type, "paired"),
  ),
);
const third = new WebSocket(base + "guest");
await once(third, "error", { signal: AbortSignal.timeout(5000) });
host.send(JSON.stringify({ type: "offer", sdp: "test" }));
assert.equal((await read(guest)).sdp, "test");
guest.send(JSON.stringify({ type: "turn" }));
assert.deepEqual((await read(guest)).iceServers, []);
guest.close();
await once(host, "close", { signal: AbortSignal.timeout(5000) });
console.log(
  "Live room passed: admission, third peer denied, signaling, no secret fallback, close",
);
