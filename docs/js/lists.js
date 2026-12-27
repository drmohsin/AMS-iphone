// Reads a class list (name, enrolment number and, if present, roll number) from an Excel or CSV file.
import { UserError } from './model.js';
import { all, parseXml, unpack } from './zip.js';

/** @returns {{rows: {name, enrolment, roll}[], problems: string[], notes: string[]}} */
export async function readList(bytes) {
  if (bytes[0] === 0x50 && bytes[1] === 0x4B) {
    const lists = (await readSheets(bytes)).map(readLines);
    return lists.find(l => l.rows.length) ?? lists[0] ?? readLines([]);
  }
  if (bytes[0] === 0xD0 && bytes[1] === 0xCF) {
    throw new UserError('This is an old Excel file (.xls) or has a password. In Excel choose File > Save As > '
      + 'Excel Workbook (.xlsx), then upload that file.');
  }
  const text = decode(bytes);
  return readLines(parseCsv(text, separatorOf(text)));
}

export function readLines(lines) {
  const result = { rows: [], problems: [], notes: [] };
  const seen = new Set();
  let columns = { name: 0, enrolment: 1, roll: -1 }, start = 0;
  // Class lists often have a title above the headings.
  for (let i = 0; i < Math.min(15, lines.length); i++) {
    const found = heading(lines[i]);
    if (found) {
      columns = found;
      start = i + 1;
      break;
    }
  }
  for (let i = start; i < lines.length; i++) {
    const name = cell(lines[i], columns.name), roll = cell(lines[i], columns.roll);
    const enrolment = cell(lines[i], columns.enrolment) || roll; // some students have no enrolment number yet
    const place = `Row ${i + 1}: `;
    if (!name && !enrolment) continue; // blank, or for example a line of totals
    if (!enrolment) {
      result.problems.push(`${place}no enrolment or roll number for ${name}`);
    } else if (/^\d(\.\d+)?E\+\d+$/i.test(enrolment)) {
      result.problems.push(`${place}Excel shortened the number to ${enrolment}. Format the column as Text or Number and save again`);
    } else if (seen.has(enrolment.toUpperCase())) {
      result.problems.push(`${place}number ${enrolment} is in the file twice`);
    } else {
      seen.add(enrolment.toUpperCase());
      result.rows.push({ name, enrolment, roll });
      if (!name) result.notes.push(`${place}no name for ${enrolment}`);
    }
  }
  return result;
}

function heading(line) {
  let name = -1, enrolment = -1, roll = -1;
  for (let i = 0; i < line.length; i++) {
    const h = cell(line, i).toLowerCase().replace(/[^a-z]+/g, ' ').trim();
    if (roll < 0 && /^(.* )?roll( .*)?$/.test(h)) roll = i;
    else if (enrolment < 0 && /^(.* )?(id|ids|enrol\w*|reg|registration)( .*)?$/.test(h)) enrolment = i;
    else if (name < 0 && /^(.* )?(name|names|student|students)$/.test(h)) name = i;
  }
  if (enrolment < 0) enrolment = roll;
  return name >= 0 && enrolment >= 0 ? { name, enrolment, roll } : null;
}

function cell(line, column) {
  let v = (line[column] ?? '').trim();
  // Undo the ="00123" form that the CSV of the Android app uses to protect numbers from Excel.
  if (/^="[\s\S]*"$/.test(v) && v.length > 3) v = v.slice(2, -1).replaceAll('""', '"');
  return v.replace(/\s+/g, ' ').trim();
}

function decode(bytes) {
  if (bytes[0] === 0xFF && bytes[1] === 0xFE) return new TextDecoder('utf-16le').decode(bytes);
  if (bytes[0] === 0xFE && bytes[1] === 0xFF) return new TextDecoder('utf-16be').decode(bytes);
  try {
    return new TextDecoder('utf-8', { fatal: true }).decode(bytes);
  } catch {
    return new TextDecoder('windows-1252').decode(bytes); // Excel's plain "CSV" option
  }
}

/** Excel uses ; or tab instead of a comma in some regions. The first line with text decides. */
function separatorOf(text) {
  const line = text.split(/\r\n|\r|\n/).find(l => l.trim()) ?? '';
  let best = ',', most = 0;
  for (const c of [',', ';', '\t']) {
    const n = parseCsv(line, c)[0]?.length ?? 0;
    if (n > most) [most, best] = [n, c];
  }
  return best;
}

/** Understands quoted fields with commas, quotes and line breaks. */
export function parseCsv(text, separator) {
  const rows = [];
  let row = [], field = '', quoted = false;
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (quoted) {
      if (c !== '"') field += c;
      else if (text[i + 1] === '"') {
        field += '"';
        i++;
      } else quoted = false;
    } else if (c === '"' && !field.trim()) {
      field = '';
      quoted = true;
    } else if (c === separator) {
      row.push(field);
      field = '';
    } else if (c === '\n' || c === '\r') {
      if (c === '\r' && text[i + 1] === '\n') i++;
      rows.push([...row, field]);
      row = [];
      field = '';
    } else field += c;
  }
  if (field || row.length) rows.push([...row, field]);
  return rows;
}

// ---- Excel workbooks (.xlsx)

const MAX_ROWS = 5000;
const MAX_COLUMNS = 200;

/** The cell texts of all sheets in the order Excel shows them. Row 1 of a sheet is item 0. */
export async function readSheets(bytes) {
  try {
    const parts = await unpack(bytes, 20_000_000,
      n => /^xl\/(workbook|sharedStrings|worksheets\/[^/]+)\.xml$|^xl\/_rels\/workbook\.xml\.rels$/.test(n));
    const strings = parts['xl/sharedStrings.xml'];
    const shared = strings ? all(parseXml(strings), 'si').map(textOf) : [];
    const targets = {};
    for (const r of all(parseXml(parts['xl/_rels/workbook.xml.rels']), 'Relationship')) {
      const target = r.attributes.Target ?? '';
      targets[r.attributes.Id] = target.startsWith('/') ? target.slice(1) : 'xl/' + target;
    }
    const sheets = [];
    for (const list of all(parseXml(parts['xl/workbook.xml']), 'sheets')) {
      for (const sheet of all(list, 'sheet')) {
        const link = Object.entries(sheet.attributes).find(([k]) => k.endsWith(':id'))?.[1];
        const part = parts[targets[link]];
        if (part) sheets.push(rowsOf(parseXml(part), shared));
      }
    }
    return sheets;
  } catch {
    throw new UserError('This Excel file could not be read. Open it in Excel, save it again as Excel Workbook (.xlsx) '
      + 'without a password, and try again.');
  }
}

function rowsOf(sheet, shared) {
  const rows = [];
  for (const r of all(sheet, 'sheetData').flatMap(d => all(d, 'row'))) {
    const index = r.attributes.r ? Number(r.attributes.r) - 1 : rows.length;
    if (!Number.isInteger(index) || index < 0) throw new Error('damaged');
    if (index >= MAX_ROWS) break;
    while (rows.length <= index) rows.push([]);
    const row = rows[index];
    for (const c of all(r, 'c')) {
      const column = c.attributes.r ? columnOf(c.attributes.r) : row.length;
      if (column < 0 || column >= MAX_COLUMNS) break;
      while (row.length <= column) row.push('');
      row[column] = valueOf(c, shared);
    }
  }
  return rows;
}

function columnOf(ref) {
  let n = 0;
  for (const c of /^[A-Z]{0,4}/.exec(ref.toUpperCase())[0]) n = n * 26 + c.charCodeAt(0) - 64;
  return n - 1;
}

function valueOf(c, shared) {
  const type = c.attributes.t ?? '';
  if (type === 'inlineStr') return textOf(c);
  const raw = all(c, 'v')[0]?.text;
  if (raw === undefined || type === 'e') return '';
  if (type === 's') {
    const text = shared[Number(raw)];
    if (text === undefined) throw new Error('damaged');
    return text;
  }
  if (type === 'str' || type === 'b' || type === 'd') return raw;
  return fullNumber(raw.trim());
}

/** Excel stores a long number as 2.0210000123E10; this shows it in full. */
export function fullNumber(raw) {
  const m = /^(-?)(\d+)(?:\.(\d+))?(?:E([+-]?\d{1,3}))?$/i.exec(raw);
  if (!m) return raw;
  const fraction = m[3] ?? '';
  let digits = m[2] + fraction, point = m[2].length + Number(m[4] ?? 0);
  if (point <= 0) {
    digits = '0'.repeat(1 - point) + digits;
    point = 1;
  }
  digits = digits.padEnd(point, '0');
  const whole = digits.slice(0, point).replace(/^0+(?=\d)/, ''), rest = digits.slice(point).replace(/0+$/, '');
  return m[1] + whole + (rest && '.' + rest);
}

/** All text inside, joined; a cell can hold several differently formatted pieces. */
function textOf(node) {
  return node.children.map(n => n.name === 'rPh' ? '' : n.name === 't' ? n.text : textOf(n)).join('');
}
