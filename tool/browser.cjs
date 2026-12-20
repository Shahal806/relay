// Run against a disposable test deployment. Supply RELAY_TEST_ORIGIN if needed.
const { chromium } = require("playwright-core");
const { randomBytes, createHash } = require("node:crypto");
const { mkdtempSync, writeFileSync, readFileSync, rmSync } = require("node:fs");
const { join } = require("node:path");
const { tmpdir } = require("node:os");
const assert = require("node:assert/strict");
const origin = process.env.RELAY_TEST_ORIGIN || "http://127.0.0.1:8787";
const sleep = (n) => new Promise((resolve) => setTimeout(resolve, n));
const hash = (b) => createHash("sha256").update(b).digest("hex");
(async () => {
  const browser = await chromium.launch({
    channel: "chrome",
    headless: true,
    args: ["--enable-unsafe-swiftshader", "--use-fake-device-for-media-stream"],
  });
  const pages = [],
    errors = [],
    dir = mkdtempSync(join(tmpdir(), "relay-check-"));
  const snapshot = (p) => p.locator("body").ariaSnapshot();
  const button = (p, name) => p.getByRole("button", { name, exact: true });
  async function click(p, name) {
    const b = button(p, name);
    await b.waitFor();
    await b.click({ force: true });
    await sleep(550);
  }
  async function load(p, url) {
    await p.goto(url);
    await p
      .locator("flt-semantics-placeholder")
      .first()
      .evaluate((e) => e.click());
    await sleep(500);
  }
  async function page(url) {
    const ctx = await browser.newContext({
      permissions: ["clipboard-read", "clipboard-write", "microphone"],
      viewport: { width: 1280, height: 860 },
    });
    const p = await ctx.newPage();
    p.setDefaultTimeout(25000);
    pages.push(p);
    p.on("pageerror", (e) => errors.push(e.message));
    await load(p, url);
    return p;
  }
  async function pair(a, b) {
    await click(a, "Copy link");
    const invitation = await a.evaluate(() => navigator.clipboard.readText());
    assert.ok(invitation.startsWith(origin + "/#"));
    if (b) {
      await b.goto("about:blank");
      await load(b, invitation);
    } else b = await page(invitation);
    await Promise.all(pages.map((p) => button(p, "Codes match").waitFor()));
    const pins = await Promise.all(
      pages.map(
        async (p) => (await snapshot(p)).match(/[A-F0-9]{4} [A-F0-9]{4}/)?.[0],
      ),
    );
    assert.ok(pins[0] && pins[0] === pins[1]);
    await click(a, "Codes match");
    await click(b, "Codes match");
    console.log("Verified matching codes and accepted the invitation");
    return b;
  }
  async function offer(a, b, files) {
    const chooser = a.waitForEvent("filechooser");
    await click(a, "Files");
    await (await chooser).setFiles(files);
    await click(a, "Send now");
    await button(b, "Accept").waitFor();
  }
  async function accept(p) {
    const d = p.waitForEvent("download", { timeout: 90000 });
    await click(p, "Accept");
    const result = await d;
    await sleep(800);
    return {
      data: readFileSync(await result.path()),
      name: result.suggestedFilename(),
    };
  }
  try {
    const a = await page(origin + "/");
    const b = await pair(a);
    const scenario = process.argv[2] || "selected";
    if (scenario === "trust") {
      for (const p of pages) {
        await click(p, "Remember device");
        await click(p, "Save permissions");
      }
      await click(a, "Disconnect");
      await sleep(900);
      if (!(await snapshot(b)).includes("Copy link"))
        await click(b, "Try again");
      await sleep(800);
      await click(a, "Devices");
      await click(a, "Reconnect");
      await button(a, "Permissions").waitFor();
      await button(b, "Permissions").waitFor();
      console.log("Reconnected both verified device identities");
    } else if (scenario === "note") {
      await click(a, "Note");
      await a.keyboard.type("Example note 42");
      await click(a, "Add to transfer");
      await click(a, "Send now");
      await click(b, "Accept");
      await button(b, "Done").waitFor();
      await click(b, "Copy");
      assert.equal(
        await b.evaluate(() => navigator.clipboard.readText()),
        "Example note 42",
      );
      await click(b, "Done");
      console.log("Note received and read");
    } else if (scenario === "voice") {
      await click(a, "Voice");
      await click(a, "Record");
      await sleep(1400);
      await click(a, "Stop");
      await click(a, "Add");
      await click(a, "Send now");
      await click(b, "Accept");
      await click(b, "Play");
      await sleep(1200);
      await click(b, "Done");
      console.log("Recorded, sent and opened voice recording");
    } else {
      const source = randomBytes(Number(process.env.RELAY_BYTES || 2097152)),
        file = join(dir, "sample.bin"),
        other = join(dir, "decline.txt");
      writeFileSync(file, source);
      writeFileSync(other, "no");
      await offer(a, b, [file, other]);
      if (scenario === "decline") {
        await click(b, "Decline");
        await button(a, "Files").waitFor();
        assert.doesNotMatch(await snapshot(a), /Sending sample/);
        console.log("Decline acknowledged");
      } else if (scenario === "archive") {
        const { data, name } = await accept(b);
        assert.equal(name, "Relay.zip");
        assert.equal(data.readUInt32LE(0), 0x04034b50);
        assert.ok(data.includes(source));
        assert.ok(data.includes(Buffer.from("decline.txt")));
        console.log("ZIP contains both files");
      } else {
        await b.getByRole("checkbox").nth(1).click({ force: true });
        await sleep(500);
        const downloads = [];
        b.on("download", (d) => downloads.push(d));
        if (scenario === "resume") {
          await click(b, "Accept");
          await b.waitForFunction(async () => {
            if (
              !(await indexedDB.databases()).some(
                (x) => x.name === "relay-parts",
              )
            )
              return false;
            const db = await new Promise((r) => {
              let q = indexedDB.open("relay-parts");
              q.onsuccess = () => r(q.result);
            });
            const n = await new Promise((r) => {
              let q = db.transaction("chunks").objectStore("chunks").count();
              q.onsuccess = () => r(q.result);
            });
            db.close();
            return n >= 2;
          });
          await b.goto("about:blank");
          await a.goto("about:blank");
          await load(a, origin + "/");
          await pair(a, b);
          await offer(a, b, [file]);
        }
        const { data, name } = await accept(b);
        assert.equal(name, "sample.bin");
        assert.equal(hash(data), hash(source));
        assert.equal(downloads.length, 1);
        console.log("Only approved bytes received", data.length, hash(data));
      }
    }
    assert.deepEqual(errors, []);
    console.log("PASS", scenario);
  } catch (e) {
    console.error(e.message, errors);
    for (const p of pages) console.error((await snapshot(p)).slice(-550));
    process.exitCode = 1;
  } finally {
    await browser.close();
    rmSync(dir, { recursive: true, force: true });
  }
})();
