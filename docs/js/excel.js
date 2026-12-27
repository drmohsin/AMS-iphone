// Makes real Excel workbooks: for each section a sheet with one column per class and one for performance.
import { MAX_MARK, WEEKS, indexOf, longDay, range, shortDay } from './model.js';
import { pack, xmlText } from './zip.js';

export const XML = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';
const MAIN = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const DOC_REL = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
export const PACKAGE = 'http://schemas.openxmlformats.org/package/2006/';

// Positions in the cellXfs list of the styles. TYPED: Excel keeps what is typed, so a long number is not shortened.
// WEEK_START: the first class of a week, with a darker line on its left.
const PLAIN = 0, BOLD = 1, CENTER = 2, PERCENT = 3, WEEK_HEAD = 4, TYPED = 5, WEEK_START = 6, CLASS_HEAD = 7;

const COLUMN_HEADS = ['S.No.', 'Student Name', 'Enrolment No', 'Roll No'];

function border(left, color) {
  return '<border>' + ['left', 'right', 'top', 'bottom'].map(side => {
    const first = side === 'left';
    return `<${side} style="${first ? left : 'thin'}"><color rgb="${first ? color : 'FFBFBFBF'}"/></${side}>`;
  }).join('') + '<diagonal/></border>';
}

function style({ number = 0, font = 0, edge = 0, middle = false, wrap = false } = {}) {
  return `<xf numFmtId="${number}" fontId="${font}" fillId="0" borderId="${edge}" xfId="0" applyNumberFormat="1" applyFont="1" applyBorder="1"`
    + (middle ? ` applyAlignment="1"><alignment horizontal="center"${wrap ? ' wrapText="1"' : ''}/></xf>` : '/>');
}

const STYLES = XML + `<styleSheet xmlns="${MAIN}"><numFmts count="1"><numFmt numFmtId="164" formatCode="0.0%"/></numFmts>`
  + '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
  + '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
  + '<borders count="3"><border><left/><right/><top/><bottom/><diagonal/></border>' + border('thin', 'FFBFBFBF')
  + border('medium', 'FF7F7F7F') + '</borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
  + '<cellXfs count="8">' + style() + style({ font: 1 }) + style({ edge: 1, middle: true }) + style({ number: 164 })
  + style({ font: 1, edge: 2, middle: true, wrap: true }) + style({ number: 49 }) + style({ edge: 2, middle: true })
  + style({ font: 1, edge: 1, middle: true, wrap: true }) + '</cellXfs></styleSheet>';

/** All sections of a course; null if it has no students. */
export function courseWorkbook(course, teacher) {
  const sheets = [];
  for (const s of course.usedSections) {
    const r = course.register(s);
    sheets.push([`Section ${s}`, attendanceSheet(course, teacher, s, r)]);
    if (r.markedWeeks.length) sheets.push([`Section ${s} Performance`, performanceSheet(course, teacher, s, r)]);
  }
  return sheets.length ? workbook(sheets) : null;
}

export function performanceWorkbook(course, section, teacher) {
  return workbook([[`Section ${section} Performance`, performanceSheet(course, teacher, section, course.register(section))]]);
}

/** An empty class list for the teacher to fill in and upload. */
export function templateWorkbook() {
  let out = startSheet('<pane ySplit="4" topLeftCell="A5" activePane="bottomLeft" state="frozen"/>',
    [[1, 1, 7], [2, 2, 20], [3, 3, 14], [4, 4, 40]]);
  out += titles(['Class list of one section: one row for each student']);
  out += new Row(2).text('Each student needs a name and an Enrolment No or a Roll No (or both). Use one file for each section.', PLAIN).end;
  const head = new Row(4);
  for (const h of ['S.No.', 'Enrolment No', 'Roll No', 'Student Name']) head.text(h, BOLD);
  out += head.end;
  for (const n of range(1, 60)) out += new Row(n + 4).number(n, PLAIN).empty(TYPED).empty(TYPED).empty(TYPED).end;
  return workbook([['Class list', out + '</sheetData></worksheet>']]);
}

function workbook(sheets) {
  const type = (part, kind) => `<Override PartName="${part}" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.${kind}+xml"/>`;
  const link = (id, kind, target) => `<Relationship Id="${id}" Type="${DOC_REL}/${kind}" Target="${target}"/>`;
  const part = n => `worksheets/sheet${n}.xml`;
  const each = f => sheets.map(([name], i) => f(i + 1, name)).join('');
  return pack([
    ['[Content_Types].xml', XML + `<Types xmlns="${PACKAGE}content-types"><Default Extension="rels" ContentType="application/vnd`
      + '.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>'
      + type('/xl/workbook.xml', 'sheet.main') + type('/xl/styles.xml', 'styles') + each(n => type('/xl/' + part(n), 'worksheet')) + '</Types>'],
    ...sheets.map(([, xml], i) => ['xl/' + part(i + 1), xml]),
    ['_rels/.rels', XML + `<Relationships xmlns="${PACKAGE}relationships">` + link('rId1', 'officeDocument', 'xl/workbook.xml') + '</Relationships>'],
    ['xl/workbook.xml', XML + `<workbook xmlns="${MAIN}" xmlns:r="${DOC_REL}"><sheets>`
      + each((n, name) => `<sheet name="${xmlText(name)}" sheetId="${n}" r:id="rId${n}"/>`) + '</sheets></workbook>'],
    ['xl/_rels/workbook.xml.rels', XML + `<Relationships xmlns="${PACKAGE}relationships">` + link('rId0', 'styles', 'styles.xml')
      + each(n => link(`rId${n}`, 'worksheet', part(n))) + '</Relationships>'],
    ['xl/styles.xml', STYLES],
  ]);
}

// ---- Sheets

function startSheet(split, widths) {
  return XML + `<worksheet xmlns="${MAIN}"><sheetViews><sheetView workbookViewId="0">${split}</sheetView></sheetViews><cols>`
    + widths.filter(([from, to]) => to >= from)
      .map(([from, to, chars]) => `<col min="${from}" max="${to}" width="${chars}" customWidth="1"/>`).join('') + '</cols><sheetData>';
}

const BOTH_FROZEN = '<pane xSplit="4" ySplit="5" topLeftCell="E6" activePane="bottomRight" state="frozen"/>';
const titles = lines => lines.map((line, i) => new Row(i + 1).text(line, BOLD).end).join('');

function attendanceSheet(course, teacher, section, r) {
  const { perWeek } = course.info;
  const classes = range(1, perWeek);
  const weeks = range(1, WEEKS).filter(w => classes.some(c => r.isTaken(indexOf(w, c))));
  const marks = weeks.length * perWeek;
  let out = startSheet(BOTH_FROZEN, [[1, 1, 6], [2, 2, 36], [3, 3, 17], [4, 4, 12], [5, 4 + marks, 9], [5 + marks, 7 + marks, 12]]);
  out += titles([`Course: ${course.about}`, `Course teacher: ${teacher}`, `Section ${section}    P = present, A = absent, - = not marked`]);

  const weekRow = new Row(4);
  weekRow.column = 4;
  let merged = '';
  for (const w of weeks) {
    const first = weekRow.column;
    weekRow.text(`Week ${w}`, WEEK_HEAD);
    for (let c = 1; c < perWeek; c++) weekRow.empty(CENTER);
    if (perWeek > 1) merged += `<mergeCell ref="${columnName(first)}4:${columnName(weekRow.column - 1)}4"/>`;
  }
  out += weekRow.end;

  const head = new Row(5);
  for (const h of COLUMN_HEADS) head.text(h, BOLD);
  for (const w of weeks) for (const c of classes) head.text(classTitle(r, indexOf(w, c), c, perWeek), c === 1 ? WEEK_HEAD : CLASS_HEAD);
  for (const h of ['Present', 'Classes', 'Percentage']) head.text(h, BOLD);
  if (marks) head.height = perWeek > 1 ? 48 : 32;
  out += head.end;

  r.students.forEach((s, n) => {
    const row = new Row(n + 6).student(n + 1, s);
    for (const w of weeks) for (const c of classes) row.text(s.marks[indexOf(w, c)] ?? '-', c === 1 ? WEEK_START : CENTER);
    row.number(s.present, PLAIN).number(s.marked, PLAIN);
    if (s.marked) row.number(s.present / s.marked, PERCENT);
    out += row.end;
  });
  return out + '</sheetData>' + (merged && `<mergeCells count="${weeks.length}">${merged}</mergeCells>`) + '</worksheet>';
}

function performanceSheet(course, teacher, section, r) {
  const weeks = r.markedWeeks;
  let out = startSheet(BOTH_FROZEN, [[1, 1, 6], [2, 2, 36], [3, 3, 17], [4, 4, 12], [5, 7 + weeks.length, 10]]);
  out += titles([`Course: ${course.about}`, `Course teacher: ${teacher}`,
    `Section ${section}    Weekly class performance, 0 to ${MAX_MARK}, - = not marked (does not count)`]);
  const head = new Row(5);
  for (const h of COLUMN_HEADS) head.text(h, BOLD);
  for (const w of weeks) head.text(`Week ${w}`, CLASS_HEAD);
  for (const h of ['Total', 'Out of', 'Average']) head.text(h, BOLD);
  out += head.end;
  r.students.forEach((s, n) => {
    const row = new Row(n + 6).student(n + 1, s);
    for (const w of weeks) {
      const mark = s.performance[w];
      if (mark === undefined) row.text('-', CENTER);
      else row.number(mark, CENTER);
    }
    row.number(s.performanceTotal, PLAIN).number(s.performanceOutOf, PLAIN);
    if (s.performanceWeeks) row.number(s.performanceAverage, PLAIN);
    out += row.end;
  });
  return out + '</sheetData></worksheet>';
}

function classTitle(r, index, classNo, perWeek) {
  const day = r.isTaken(index) ? r.dates[index] : null;
  const date = day ? `${shortDay(day)}\n${longDay(day).slice(-4)}` : '';
  return perWeek === 1 ? date : `Class ${classNo}\n${date}`.trim();
}

class Row {
  constructor(line) {
    this.line = line;
    this.column = 0;
    /** In points; 0 leaves it to Excel. */
    this.height = 0;
    this.cells = '';
  }
  begin(style) { return `<c r="${columnName(this.column++)}${this.line}" s="${style}"`; }
  text(v, style) {
    this.cells += `${this.begin(style)} t="inlineStr"><is><t xml:space="preserve">${xmlText(v)}</t></is></c>`;
    return this;
  }
  number(v, style) {
    this.cells += `${this.begin(style)}><v>${v}</v></c>`;
    return this;
  }
  empty(style) {
    this.cells += this.begin(style) + '/>';
    return this;
  }
  student(serial, s) {
    return this.number(serial, PLAIN).text(s.name, PLAIN).text(s.hasEnrolment ? s.enrolment : '', PLAIN).text(s.roll, PLAIN);
  }
  get end() {
    return `<row r="${this.line}"${this.height ? ` ht="${this.height}" customHeight="1"` : ''}>${this.cells}</row>`;
  }
}

export function columnName(index) {
  let name = '';
  for (let i = index + 1; i > 0; i = Math.floor((i - 1) / 26)) name = String.fromCharCode(65 + (i - 1) % 26) + name;
  return name;
}
