// Test-only browser peer for integration_test/interoperability_test.dart.
const { chromium } = require("playwright-core");
const { createServer } = require("node:http");
const { createHash } = require("node:crypto");
const { mkdtempSync, writeFileSync, readFileSync, rmSync } = require("node:fs");
const { tmpdir } = require("node:os");
const { join } = require("node:path");
const assert = require("node:assert/strict");
(async () => {
  const dir = mkdtempSync(join(tmpdir(), "relay-cross-"));
  const browser = await chromium.launch({
    channel: "chrome",
    args: [
      "--enable-unsafe-swiftshader",
      "--disable-features=WebRtcHideLocalIpsWithMdns",
    ],
  });
  let server;
  try {
    const p = await browser.newPage({
      permissions: ["clipboard-read", "clipboard-write"],
      viewport: { width: 1280, height: 900 },
    });
    p.setDefaultTimeout(120000);
    const button = (name) => p.getByRole("button", { name, exact: true });
    const click = async (name) => {
      await button(name).click({ force: true });
      await p.waitForTimeout(500);
    };
    const base = "http://127.0.0.1:8787";
    const chunk = Buffer.alloc(1024 * 1024);
    for (let i = 0; i < chunk.length; i++) chunk[i] = i % 251;
    const fixture = Buffer.concat(Array(32).fill(chunk));
    const digest = createHash("sha256").update(fixture).digest("hex");
    let finish;
    const done = new Promise((resolve) => (finish = resolve));
    const timeout = setTimeout(() => {
      console.error("Browser peer timed out");
      process.exit(1);
    }, 22 * 60000);
    server = createServer(async (req, res) => {
      try {
        if (req.method !== "POST" || req.headers.origin)
          throw Error("Only the local test client is permitted");
        let text = "";
        for await (const data of req) text += data;
        if (req.url === "/invitation") {
          await p.goto(base + "/");
          await p
            .locator("flt-semantics-placeholder")
            .first()
            .evaluate((e) => e.click());
          await button("Copy link").waitFor();
          await click("Copy link");
          const value = await p.evaluate(() => navigator.clipboard.readText());
          assert.ok(value.startsWith(base + "/#"));
          res.end(value);
          return;
        }
        if (req.url === "/compare") {
          await button("Codes match").waitFor();
          const prompt = await p.locator("body").ariaSnapshot();
          if (!/^[A-F0-9]{4} [A-F0-9]{4}$/.test(text) || !prompt.includes(text))
            throw Error("Security code mismatch");
          await click("Codes match");
          res.end("match");
          return;
        }
        if (req.url === "/verified" && text === digest) {
          res.end("ok");
          finish();
          return;
        }
        throw Error("Invalid browser driver request");
      } catch (e) {
        res.statusCode = 400;
        res.end("failed");
        console.error(e.message);
      }
    });
    await new Promise((resolve) => server.listen(9812, "127.0.0.1", resolve));
    console.log("Browser peer listening");
    await button("Accept").waitFor({ timeout: 20 * 60000 });
    assert.equal(await p.getByRole("checkbox").count(), 2);
    await p.getByRole("checkbox").nth(1).click({ force: true });
    await p.waitForTimeout(600);
    const download = p.waitForEvent("download", { timeout: 240000 });
    await click("Accept");
    const received = await download;
    assert.equal(received.suggestedFilename(), "original.bin");
    assert.equal(
      createHash("sha256")
        .update(readFileSync(await received.path()))
        .digest("hex"),
      digest,
    );
    console.log("PASS native bytes in Chrome", digest);
    const file = join(dir, "reverse.bin"),
      privateFile = join(dir, "private.bin");
    writeFileSync(file, fixture);
    writeFileSync(privateFile, "never send");
    await p.waitForTimeout(1100);
    const chooser = p.waitForEvent("filechooser");
    await click("Files");
    await (await chooser).setFiles([file, privateFile]);
    await click("Send now");
    await done;
    console.log("PASS received acknowledgement from native peer", digest);
    clearTimeout(timeout);
  } finally {
    server?.close();
    await browser.close();
    rmSync(dir, { recursive: true, force: true });
  }
})().catch((e) => {
  console.error(e.message);
  process.exit(1);
});
