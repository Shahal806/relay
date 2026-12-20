// Store each committed window independently. A tab crash cannot tear earlier windows.
(() => {
  let folder, db;
  const urls = new Map(),
    blobs = new Map();
  function remember(blob) {
    const url = URL.createObjectURL(blob);
    blobs.set(url, blob);
    return url;
  }
  window.relayRelease = (url) => {
    blobs.delete(url);
    if (url.startsWith("blob:")) URL.revokeObjectURL(url);
  };
  window.relaySlice = async (url, start, end) =>
    new Uint8Array(await blobs.get(url).slice(start, end).arrayBuffer());
  const request = (req) =>
    new Promise((resolve, reject) => {
      req.onsuccess = () => resolve(req.result);
      req.onerror = () => reject(req.error);
    });
  async function open() {
    if (db) return db;
    const req = indexedDB.open("relay-parts", 1);
    req.onupgradeneeded = () => req.result.createObjectStore("chunks");
    db = await request(req);
    return db;
  }
  function txn(write = false) {
    const t = db.transaction("chunks", write ? "readwrite" : "readonly");
    return [
      t.objectStore("chunks"),
      new Promise((resolve, reject) => {
        t.oncomplete = resolve;
        t.onabort = () => reject(t.error);
      }),
    ];
  }
  const range = (key) =>
    IDBKeyRange.bound([key, 0], [key, Number.MAX_SAFE_INTEGER]);
  const downloads = new Map();
  function download(id) {
    const entry = downloads.get(id);
    if (!entry) throw Error("Download no longer available");
    const a = document.createElement("a");
    a.href = entry.url;
    a.download = entry.name;
    a.click();
    return entry.name;
  }
  function keep(blob, name) {
    const id = crypto.randomUUID();
    downloads.set(id, { name, url: URL.createObjectURL(blob) });
    return download(id);
  }
  function snapshot(key) {
    const file = blobs.get(urls.get(key));
    if (!file) throw Error("Verified file unavailable. Resume this transfer.");
    return file;
  }
  const sizes = new Map();
  async function chunks(key) {
    const [store, done] = txn();
    const list = await request(store.getAll(range(key)));
    await done;
    return list;
  }
  async function clear(key) {
    const [store, done] = txn(true);
    store.delete(range(key));
    await done;
    sizes.set(key, 0);
    if (urls.has(key)) window.relayRelease(urls.get(key));
    urls.delete(key);
  }
  window.relayFiles = async function (op, key, arg, bytes) {
    if (op === "downloads")
      return JSON.stringify([...downloads].map(([id, f]) => [id, f.name]));
    if (op === "again") return download(key);
    if (op === "dismiss") {
      const item = downloads.get(key);
      if (item) URL.revokeObjectURL(item.url);
      downloads.delete(key);
      return "";
    }
    if (op === "pick")
      return new Promise((resolve) => {
        const input = document.createElement("input");
        input.type = "file";
        input.multiple = true;
        if (key === "folder") input.webkitdirectory = true;
        input.oncancel = () => resolve("[]");
        input.onchange = () =>
          resolve(
            JSON.stringify(
              [...input.files].map((f) => ({
                url: remember(f),
                size: f.size,
                name: f.webkitRelativePath || f.name,
              })),
            ),
          );
        input.click();
      });
    if (op === "space") {
      try {
        const { usage, quota } = await navigator.storage.estimate();
        return String(quota - usage);
      } catch {
        return "";
      }
    }
    if (op === "directory") {
      if (!window.showDirectoryPicker || !navigator.locks) return "";
      try {
        folder = await showDirectoryPicker({ mode: "readwrite" });
        return "ok";
      } catch {
        return "";
      }
    }
    await open();
    if (op === "remove") {
      await clear(key);
      return "";
    }
    if (op === "start") {
      if (+arg === 0) await clear(key);
      else if (new Blob(await chunks(key)).size !== +arg)
        throw Error("Checkpoint mismatch");
      sizes.set(key, +arg);
      return "";
    }
    if (op === "add") {
      const offset = sizes.get(key);
      const [store, done] = txn(true);
      store.add(new Blob([bytes]), [key, offset]);
      await done;
      sizes.set(key, offset + bytes.length);
      return "";
    }
    if (op === "batch") {
      const entries = [];
      for (const [id, name] of JSON.parse(arg))
        entries.push([name, snapshot(id)]);
      return keep(await window.relayZip(entries), "Relay.zip");
    }
    const blob =
      op === "write" || op === "save"
        ? snapshot(key)
        : new Blob(await chunks(key));
    if (op === "length") return String(blob.size);
    if (op === "url") {
      if (urls.has(key)) window.relayRelease(urls.get(key));
      const url = remember(blob);
      urls.set(key, url);
      return JSON.stringify([url, blob.size]);
    }
    const path = arg.split("/"),
      name = path.pop();
    if (op === "write" && folder) {
      const root = folder;
      return navigator.locks.request("relay-directory-write", async () => {
        let dir = root;
        for (const piece of path)
          dir = await dir.getDirectoryHandle(piece, { create: true });
        let leaf = name;
        for (let i = 1; ; i++) {
          try {
            await dir.getFileHandle(leaf);
            leaf = i + "-" + name;
          } catch (e) {
            if (e.name === "NotFoundError") break;
            throw e;
          }
        }
        const file = await dir.getFileHandle(leaf, { create: true });
        await blob.stream().pipeTo(await file.createWritable());
        return leaf;
      });
    }
    return keep(blob, name);
  };
})();
