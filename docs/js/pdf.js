// Two places to draw a report page on: a PDF file and a picture on the screen. Both have the same methods, sizes in points
// and y counted from the top, so what the teacher sees is what is in the file.

/** Widths of the letters from space to ~ in thousandths of the size, from the metrics of Helvetica (Arial has the same). */
const NORMAL = [278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, 278, 556, 556, 556, 556, 556, 556, 556, 556,
  556, 556, 278, 278, 584, 584, 584, 556, 1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556, 833, 722, 778, 667, 778, 722,
  667, 611, 722, 667, 944, 667, 667, 611, 278, 278, 278, 469, 556, 333, 556, 556, 500, 556, 556, 278, 556, 556, 222, 222, 500, 222, 833,
  556, 556, 556, 556, 333, 500, 278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584];
const BOLD = [278, 333, 474, 556, 556, 889, 722, 238, 333, 333, 389, 584, 278, 333, 278, 278, 556, 556, 556, 556, 556, 556, 556, 556,
  556, 556, 333, 333, 584, 584, 584, 611, 975, 722, 722, 722, 722, 667, 611, 778, 722, 278, 556, 722, 611, 833, 722, 778, 667, 778, 722,
  667, 611, 722, 667, 944, 667, 667, 611, 333, 278, 333, 584, 556, 333, 556, 611, 556, 611, 556, 333, 611, 611, 278, 278, 556, 278, 889,
  611, 611, 611, 611, 389, 556, 333, 611, 556, 778, 556, 556, 500, 389, 280, 389, 584];
/** Other signs that the PDF fonts have: [place in the font, width]. */
const SIGNS = { '…': [0x85, 1000], '·': [0xB7, 278], '–': [0x96, 556], '—': [0x97, 1000], '‘': [0x91, 222], '’': [0x92, 222],
  '“': [0x93, 333], '”': [0x94, 333], '•': [0x95, 350], '\u00A0': [0xA0, 278] };

/** [place, width] of a letter in the PDF fonts, or undefined for example for Urdu. */
function letter(c, bold) {
  const code = c.codePointAt(0), widths = bold ? BOLD : NORMAL;
  if (code >= 32 && code < 127) return [code, widths[code - 32]];
  if (SIGNS[c]) return SIGNS[c];
  if (code < 0xC0 || code > 0xFF) return undefined;
  const base = c.normalize('NFD').charCodeAt(0); // é is as wide as e
  return [code, base < 127 ? widths[base - 32] : 611];
}

const isPlain = text => Array.from(text).every(c => letter(c, false));

let ruler;
const fontOf = (size, bold) => `${bold ? 'bold ' : ''}${size}px Helvetica, Arial, sans-serif`;

export function measure(text, size, bold) {
  if (isPlain(text)) return Array.from(text).reduce((n, c) => n + letter(c, bold)[1], 0) * size / 1000;
  ruler ??= document.createElement('canvas').getContext('2d');
  ruler.font = fontOf(100, bold);
  return ruler.measureText(text).width * size / 100;
}

/** Colors are [red, green, blue] from 0 to 255. */
const css = ([r, g, b]) => `rgb(${r},${g},${b})`;

export class CanvasSurface {
  /** @param scale pixels for each point */
  constructor(canvas, width, height, scale) {
    canvas.width = Math.round(width * scale);
    canvas.height = Math.round(height * scale);
    this.c = canvas.getContext('2d');
    this.c.fillStyle = '#fff';
    this.c.fillRect(0, 0, canvas.width, canvas.height);
    this.c.scale(scale, scale);
  }
  rect(x, y, w, h, color) {
    this.c.fillStyle = css(color);
    this.c.fillRect(x, y, w, h);
  }
  /** @param path steps: ['M', x, y], ['L', x, y] or ['Q', cx, cy, x, y] */
  shape(path, color) {
    this.c.beginPath();
    for (const [kind, ...p] of path) this.c[{ M: 'moveTo', L: 'lineTo', Q: 'quadraticCurveTo' }[kind]](...p);
    this.c.fillStyle = css(color);
    this.c.fill();
  }
  line(x1, y1, x2, y2, color, thick, dashes) {
    this.c.beginPath();
    this.c.moveTo(x1, y1);
    this.c.lineTo(x2, y2);
    this.c.strokeStyle = css(color);
    this.c.lineWidth = thick;
    this.c.setLineDash(dashes);
    this.c.stroke();
  }
  /** @param upright reads from bottom to top */
  text(text, x, y, size, bold, color, upright = false) {
    this.c.save();
    this.c.translate(x, y);
    if (upright) this.c.rotate(-Math.PI / 2);
    this.c.font = fontOf(size, bold);
    this.c.fillStyle = css(color);
    this.c.fillText(text, 0, 0);
    this.c.restore();
  }
  picture(p, x, y, w, h) { this.c.drawImage(p.image, x, y, w, h); }
}

const latin = text => Uint8Array.from(text, c => c.charCodeAt(0));
const n = v => String(Math.round(v * 1000) / 1000);

export class PdfFile {
  constructor(width, height, title) {
    Object.assign(this, { width, height, title });
    /** Each is a text, or [facts, bytes] for a stream. The first four are the catalog, the pages and the fonts. */
    this.objects = ['', '', '', ''];
    this.pages = [];
    this.pictures = new Map();
  }
  add(object) { return this.objects.push(object); }

  page() {
    const page = new PdfPage(this);
    this.pages.push(page);
    return page;
  }

  /** The number of a picture that is used on several pages. */
  once(key, make) {
    if (!this.pictures.has(key)) this.pictures.set(key, this.add(make()));
    return this.pictures.get(key);
  }

  async bytes() {
    const names = [...this.pictures.values()].map(i => `/P${i} ${i} 0 R`).join(' ');
    const kids = [];
    for (const page of this.pages) {
      const content = this.add(['/Filter /FlateDecode', await deflate(latin(page.out.join('\n')))]);
      kids.push(this.add(`<< /Type /Page /Parent 2 0 R /Contents ${content} 0 R >>`));
    }
    const font = name => `<< /Type /Font /Subtype /Type1 /BaseFont /${name} /Encoding /WinAnsiEncoding >>`;
    this.objects[0] = '<< /Type /Catalog /Pages 2 0 R >>';
    this.objects[1] = `<< /Type /Pages /Count ${kids.length} /Kids [${kids.map(k => `${k} 0 R`).join(' ')}] `
      + `/MediaBox [0 0 ${this.width} ${this.height}] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> /XObject << ${names} >> >> >>`;
    this.objects[2] = font('Helvetica');
    this.objects[3] = font('Helvetica-Bold');
    const title = Array.from({ length: this.title.length }, (_, i) => this.title.charCodeAt(i).toString(16).padStart(4, '0')).join('');
    const info = this.add(`<< /Title <FEFF${title}> /Creator (AMS: Attendance Management System) >>`);

    const parts = [latin('%PDF-1.5\n%\u00E2\u00E3\u00CF\u00D3\n')], places = [];
    let at = parts[0].length;
    const put = bytes => {
      parts.push(bytes);
      at += bytes.length;
    };
    this.objects.forEach((object, i) => {
      places.push(at);
      if (typeof object === 'string') {
        put(latin(`${i + 1} 0 obj\n${object}\nendobj\n`));
      } else {
        put(latin(`${i + 1} 0 obj\n<< ${object[0]} /Length ${object[1].length} >>\nstream\n`));
        put(object[1]);
        put(latin('\nendstream\nendobj\n'));
      }
    });
    const start = at, count = this.objects.length + 1;
    put(latin(`xref\n0 ${count}\n0000000000 65535 f \n${places.map(p => `${String(p).padStart(10, '0')} 00000 n \n`).join('')}`
      + `trailer\n<< /Size ${count} /Root 1 0 R /Info ${info} 0 R >>\nstartxref\n${start}\n%%EOF\n`));
    return new Uint8Array(await new Blob(parts).arrayBuffer());
  }
}

async function deflate(bytes) {
  return new Uint8Array(await new Response(new Blob([bytes]).stream().pipeThrough(new CompressionStream('deflate'))).arrayBuffer());
}

class PdfPage {
  constructor(file) {
    this.file = file;
    this.out = [`1 0 0 -1 0 ${file.height} cm`]; // y counts from the top
  }
  color(c, operator) { return c.map(v => n(v / 255)).join(' ') + ' ' + operator; }
  rect(x, y, w, h, color) { this.out.push(this.color(color, 'rg'), `${n(x)} ${n(y)} ${n(w)} ${n(h)} re f`); }
  shape(path, color) {
    this.out.push(this.color(color, 'rg'));
    let x = 0, y = 0;
    for (const [kind, ...p] of path) {
      if (kind === 'Q') { // PDF knows only curves with two control points
        const [cx, cy, x2, y2] = p;
        this.out.push([x + (cx - x) * 2 / 3, y + (cy - y) * 2 / 3, x2 + (cx - x2) * 2 / 3, y2 + (cy - y2) * 2 / 3, x2, y2].map(n).join(' ') + ' c');
      } else this.out.push(`${n(p[0])} ${n(p[1])} ${kind === 'M' ? 'm' : 'l'}`);
      [x, y] = p.slice(-2);
    }
    this.out.push('f');
  }
  line(x1, y1, x2, y2, color, thick, dashes) {
    this.out.push(this.color(color, 'RG'), `${n(thick)} w [${dashes.join(' ')}] 0 d ${n(x1)} ${n(y1)} m ${n(x2)} ${n(y2)} l S`);
  }
  text(text, x, y, size, bold, color, upright = false) {
    if (!text) return;
    this.out.push(this.color(color, 'rg'));
    if (!isPlain(text)) {
      this.drawn(text, x, y, size, bold);
      return;
    }
    const codes = Array.from(text, c => letter(c, bold)[0].toString(16).padStart(2, '0')).join('');
    this.out.push(`BT /F${bold ? 2 : 1} ${n(size)} Tf ${upright ? '0 -1 -1 0' : '1 0 0 -1'} ${n(x)} ${n(y)} Tm <${codes}> Tj ET`);
  }
  picture(p, x, y, w, h) {
    this.place(this.file.once(p, () => [`/Type /XObject /Subtype /Image /Width ${p.width} /Height ${p.height} /ColorSpace /DeviceRGB `
      + '/BitsPerComponent 8 /Filter /DCTDecode', p.jpeg]), x, y, w, h);
  }
  place(picture, x, y, w, h) { this.out.push(`q ${n(w)} 0 0 ${n(-h)} ${n(x)} ${n(y + h)} cm /P${picture} Do Q`); }

  /** The PDF fonts have only western letters, so other names are kept as a sharp one-color picture. */
  drawn(text, x, y, size, bold) {
    const scale = 8, width = Math.ceil((measure(text, size, bold) + 4) * scale), height = Math.ceil(size * 2 * scale);
    const picture = this.file.once(`${size} ${bold} ${text}`, () => {
      const canvas = document.createElement('canvas');
      canvas.width = width;
      canvas.height = height;
      const c = canvas.getContext('2d');
      c.font = fontOf(size * scale, bold);
      c.fillText(text, 2 * scale, size * 1.4 * scale);
      const pixels = c.getImageData(0, 0, width, height).data;
      const line = Math.ceil(width / 8), bits = new Uint8Array(line * height).fill(255); // 0 is painted
      for (let i = 0; i < width * height; i++) {
        if (pixels[i * 4 + 3] > 127) bits[Math.floor(i / width) * line + (i % width >> 3)] &= ~(128 >> (i % width & 7));
      }
      return [`/Type /XObject /Subtype /Image /Width ${width} /Height ${height} /ImageMask true /BitsPerComponent 1`, bits];
    });
    this.place(picture, x - 2, y - size * 1.4, width / scale, height / scale);
  }
}
