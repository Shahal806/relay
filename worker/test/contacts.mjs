import assert from "node:assert/strict";
import { once } from "node:events";
const url = "ws://127.0.0.1:8787/local/";
const t = "a".repeat(64);
const open = (code, key) => new WebSocket(url + code + "/host?contact=" + key);
const read = async (ws) =>
  JSON.parse(
    (await once(ws, "message", { signal: AbortSignal.timeout(5000) }))[0].data,
  ).codes;
const a = open(12345678, t);
assert.deepEqual(await read(a), []);
const c = open(34567890, "b".repeat(64));
assert.deepEqual(await read(c), []);
const b = open(23456789, t);
const lists = await Promise.all([read(a), read(b)]);
assert.deepEqual(lists, [["23456789"], ["12345678"]]);
a.close();
b.close();
c.close();
console.log("Private contact rendezvous isolated");
