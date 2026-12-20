// Store verified blobs in a single ZIP without copying the payload into a JS array.
(() => {
  const table = Uint32Array.from({ length: 256 }, (_, i) => {
    for (let bit = 0; bit < 8; bit++) i = (i >>> 1) ^ (i & 1 ? 0xedb88320 : 0);
    return i >>> 0;
  });
  async function crc(blob) {
    let n = -1;
    const reader = blob.stream().getReader();
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      for (const b of value) n = (n >>> 8) ^ table[(n ^ b) & 255];
    }
    return (n ^ -1) >>> 0;
  }
  function fields(...values) {
    const bytes = [];
    for (const [size, num] of values) {
      let x = num;
      for (let i = 0; i < size; i++) {
        bytes.push(x % 256);
        x = Math.floor(x / 256);
      }
    }
    return Uint8Array.from(bytes);
  }
  window.relayZip = async (entries) => {
    const body = [],
      directory = [];
    let pos = 0,
      central = 0;
    for (const [path, file] of entries) {
      const name = new TextEncoder().encode(path);
      const large = file.size >= 0xffffffff;
      const far = pos >= 0xffffffff;
      const size = large ? 0xffffffff : file.size;
      const version = large || far ? 45 : 20;
      const common = fields(
        [2, version],
        [2, 0x800],
        [2, 0],
        [2, 0],
        [2, 33],
        [4, await crc(file)],
        [4, size],
        [4, size],
        [2, name.length],
      );
      const sizes = large
        ? [
            [8, file.size],
            [8, file.size],
          ]
        : [];
      const local = large
        ? fields([2, 1], [2, 16], ...sizes)
        : new Uint8Array();
      const extra =
        large || far
          ? fields(
              [2, 1],
              [2, (large ? 16 : 0) + (far ? 8 : 0)],
              ...sizes,
              ...(far ? [[8, pos]] : []),
            )
          : new Uint8Array();
      body.push(
        fields([4, 0x04034b50]),
        common,
        fields([2, local.length]),
        name,
        local,
        file,
      );
      directory.push(
        fields([4, 0x02014b50], [2, version]),
        common,
        fields(
          [2, extra.length],
          [2, 0],
          [2, 0],
          [2, 0],
          [4, 0],
          [4, far ? 0xffffffff : pos],
        ),
        name,
        extra,
      );
      pos += 30 + local.length + name.length + file.size;
      central += 46 + extra.length + name.length;
    }
    const count = entries.length;
    if (pos >= 0xffffffff)
      directory.push(
        fields(
          [4, 0x06064b50],
          [8, 44],
          [2, 45],
          [2, 45],
          [4, 0],
          [4, 0],
          [8, count],
          [8, count],
          [8, central],
          [8, pos],
          [4, 0x07064b50],
          [4, 0],
          [8, pos + central],
          [4, 1],
        ),
      );
    return new Blob(
      [
        ...body,
        ...directory,
        fields(
          [4, 0x06054b50],
          [2, 0],
          [2, 0],
          [2, count],
          [2, count],
          [4, central],
          [4, Math.min(0xffffffff, pos)],
          [2, 0],
        ),
      ],
      { type: "application/zip" },
    );
  };
})();
