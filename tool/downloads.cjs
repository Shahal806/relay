const { chromium } = require("playwright-core");
const assert = require("node:assert/strict");
(async () => {
  const chrome = await chromium.launch({ channel: "chrome" });
  try {
    const p = await chrome.newPage();
    await p.goto(process.env.RELAY_TEST_ORIGIN || "http://127.0.0.1:8787/");
    const outcome = await p.evaluate(async () => {
      const call = window.relayFiles;
      const captured = [];
      HTMLAnchorElement.prototype.click = function () {
        captured.push(this.href);
      };
      for (const [key, body] of [
        ["one", "first"],
        ["two", "second"],
      ]) {
        await call("start", key, "0");
        await call("add", key, "", new TextEncoder().encode(body));
        await call("url", key);
      }
      const db = await new Promise((resolve) => {
        const r = indexedDB.open("relay-parts");
        r.onsuccess = () => resolve(r.result);
      });
      const t = db.transaction("chunks", "readwrite");
      t.objectStore("chunks").delete(["one", 0]);
      await new Promise((resolve) => (t.oncomplete = resolve));
      await call(
        "batch",
        "",
        JSON.stringify([
          ["one", "a.txt"],
          ["two", "b.txt"],
        ]),
      );
      const text = await (await fetch(captured[0])).text();
      await call("remove", "one");
      await call("remove", "two");
      const files = JSON.parse(await call("downloads"));
      await call("again", files[0][0]);
      const retry = await (await fetch(captured[1])).text();
      await call("dismiss", files[0][0]);
      return [
        text.includes("first"),
        text.includes("second"),
        retry === text,
        await call("downloads"),
      ];
    });
    assert.deepEqual(outcome, [true, true, true, "[]"]);
    console.log(
      "PASS preserved verified batch after eviction, repeat download and dismiss",
    );
  } finally {
    await chrome.close();
  }
})();
