// Excel and Word files are ZIP files. This writes them without compression and reads both kinds.

const TABLE = Uint32Array.from({ length: 256 }, (_, n) => {
  for (let k = 0; k < 8; k++) n = n & 1 ? 0xEDB88320 ^ (n >>> 1) : n >>> 1;
  return n;
});

export function crc32(bytes) {
  let c = 0xFFFFFFFF;
  for (const b of bytes) c = TABLE[(c ^ b) & 0xFF] ^ (c >>> 8);
  return (c ^ 0xFFFFFFFF) >>> 0;
}

const utf8 = new TextEncoder();

/** Joins numbers written as [value, bytes] and byte arrays. */
function join(...items) {
  const parts = items.map(item => {
    if (item instanceof Uint8Array) return item;
    const [value, size] = item;
    return Uint8Array.from({ length: size }, (_, i) => Math.floor(value / 2 ** (8 * i)) % 256);
  });
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of parts) {
    out.set(p, at);
    at += p.length;
  }
  return out;
}

/** @param files [name, text or bytes] */
export function pack(files) {
  const out = [], directory = [];
  let at = 0;
  for (const [file, content] of files) {
    const name = utf8.encode(file);
    const data = typeof content === 'string' ? utf8.encode(content) : content;
    // Version, UTF-8 names, not compressed, no time, 1 January 1980.
    const facts = join([20, 2], [0x0800, 2], [0, 2], [0, 2], [0x21, 2], [crc32(data), 4], [data.length, 4], [data.length, 4],
      [name.length, 2], [0, 2]);
    const local = join([0x04034B50, 4], facts, name, data);
    directory.push(join([0x02014B50, 4], [20, 2], facts, [0, 2], [0, 2], [0, 2], [0, 4], [at, 4], name));
    out.push(local);
    at += local.length;
  }
  const list = join(...directory);
  return join(...out, list, [0x06054B50, 4], [0, 2], [0, 2], [files.length, 2], [files.length, 2], [list.length, 4], [at, 4], [0, 2]);
}

const damaged = () => new Error('damaged');

/** The parts whose names are wanted, together at most `limit` bytes. */
export async function unpack(bytes, limit, wanted) {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const u16 = at => view.getUint16(at, true), u32 = at => view.getUint32(at, true); // outside the file they throw
  let end = bytes.length - 22;
  while (end >= 0 && u32(end) !== 0x06054B50) end--;
  if (end < 0) throw damaged();
  let at = u32(end + 16), room = limit;
  const parts = {};
  for (let n = u16(end + 10); n > 0; n--) {
    if (u32(at) !== 0x02014B50) throw damaged();
    const method = u16(at + 10), packed = u32(at + 20), size = u32(at + 24), nameLength = u16(at + 28);
    const local = u32(at + 42);
    const name = new TextDecoder().decode(bytes.subarray(at + 46, at + 46 + nameLength));
    at += 46 + nameLength + u16(at + 30) + u16(at + 32);
    if (!wanted(name)) continue;
    room -= size;
    if (room < 0) throw damaged();
    const start = local + 30 + u16(local + 26) + u16(local + 28);
    if (start + packed > bytes.length) throw damaged();
    const content = bytes.subarray(start, start + packed);
    if (method === 0) parts[name] = content;
    else if (method === 8) parts[name] = await inflate(content, size);
    else throw damaged();
  }
  return parts;
}

/** Stops as soon as there is more than the file said. */
async function inflate(packed, size) {
  const reader = new Blob([packed]).stream().pipeThrough(new DecompressionStream('deflate-raw')).getReader();
  const out = new Uint8Array(size);
  let at = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    if (at + value.length > size) {
      reader.cancel().catch(() => {});
      throw damaged();
    }
    out.set(value, at);
    at += value.length;
  }
  if (at !== size) throw damaged();
  return out;
}

// ---- XML

/** Text that is safe inside XML: control characters are not allowed there at all. */
export function xmlText(v) {
  return String(v).replace(/[^\t\n\r\u0020-\uFFFD\u{10000}-\u{10FFFF}]/gu, '').replace(/[&<>"]/g, c => ESCAPES[c]);
}
const ESCAPES = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' };
const NAMES = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'" };

function plain(v) {
  return v.replace(/&(?:#x([0-9a-f]+)|#(\d+)|(\w+));/gi, (all, hex, number, name) => {
    if (name) return NAMES[name] ?? all;
    const code = hex ? parseInt(hex, 16) : Number(number);
    return code <= 0x10FFFF ? String.fromCodePoint(code) : '';
  });
}

/** A small tree of an XML file: { name, attributes, children, text }; names are without their prefix. */
export function parseXml(bytes) {
  const source = new TextDecoder().decode(bytes);
  const top = { name: '', attributes: {}, children: [], text: '' };
  const open = [top];
  const pattern = /<!--[\s\S]*?-->|<!\[CDATA\[([\s\S]*?)\]\]>|<\?[\s\S]*?\?>|<!(?:[^>]*)>|<\/([^\s>]+)\s*>|<([^\s/>]+)((?:[^>"']|"[^"]*"|'[^']*')*?)(\/?)>|([^<]+)/g;
  let end = 0;
  for (const m of source.matchAll(pattern)) {
    if (m.index !== end) throw damaged();
    end = m.index + m[0].length;
    const node = open.at(-1);
    if (m[1] !== undefined) {
      node.text += m[1];
    } else if (m[2]) {
      if (open.length < 2 || node.tag !== m[2]) throw damaged();
      open.pop();
    } else if (m[3]) {
      const child = { tag: m[3], name: m[3].split(':').at(-1), attributes: {}, children: [], text: '' };
      for (const a of m[4].matchAll(/([^\s=]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/g)) child.attributes[a[1]] = plain(a[2] ?? a[3]);
      node.children.push(child);
      if (!m[5]) open.push(child);
    } else if (m[6]) {
      node.text += plain(m[6]);
    }
  }
  if (end !== source.length || open.length !== 1 || top.children.length !== 1) throw damaged();
  return top.children[0];
}
export const all = (node, name) => node.children.filter(c => c.name === name);
