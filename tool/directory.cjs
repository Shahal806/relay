const { chromium } = require("playwright-core");
const assert = require("node:assert/strict");
(async () => {
  const chrome = await chromium.launch({ channel: "chrome" });
  try {
    const p = await chrome.newPage();
    await p.goto(process.env.RELAY_TEST_ORIGIN || "http://127.0.0.1:8787/");
    const values = await p.evaluate(async () => {
      const call = window.relayFiles;
      const files = new Map([["note.txt", "original"]]);
      window.showDirectoryPicker = async () => ({
        getFileHandle: async (name, options = {}) => {
          const existed = files.has(name);
          await new Promise((resolve) => setTimeout(resolve, 30));
          if (!options.create && !existed)
            throw new DOMException("missing", "NotFoundError");
          files.set(name, files.get(name) || "");
          return {
            createWritable: async () =>
              new WritableStream({
                write: (bytes) =>
                  files.set(name, new TextDecoder().decode(bytes)),
              }),
          };
        },
      });
      await call("directory");
      for (const key of ["one", "two"]) {
        await call("start", key, "0");
        await call("add", key, "", new TextEncoder().encode(key));
        await call("url", key);
      }
      await Promise.all(
        ["one", "two"].map((key) => call("write", key, "note.txt")),
      );
      return [...files.values()].sort();
    });
    assert.deepEqual(values, ["one", "original", "two"]);
    console.log(
      "PASS same-name concurrent saves preserve both files and the original",
    );
  } finally {
    await chrome.close();
  }
})();
