// The pages of the PDF reports. Sizes are in points; y is the line the letters stand on.
import { ATTENDANCE_BANDS, MAX_MARK, PERFORMANCE_BANDS, SEPARATOR, WEEKS, analyse, figure, indexOf, longDay, percent, range,
  shortClass, shortDay } from './model.js';
import { CanvasSurface, PdfFile, measure } from './pdf.js';

const MARGIN = 28;
const BRAND = [31, 78, 121], RED = [183, 28, 28], MUTED = [97, 97, 97], TINT = [243, 246, 249], GRID = [217, 221, 226];
const BLACK = [0, 0, 0], WHITE = [255, 255, 255];
const MARK_TICKS = [0, 1, 2, 3, 4, 5];

/** What all PDF reports share: the heading with the logo, figures, bar charts and short lists. */
class Report {
  /** @param o { register, perWeek, limit, today, university, course, teacher, section, logo }; texts may be empty, logo null */
  constructor(o, width, height) {
    Object.assign(this, o, { width, height, right: width - MARGIN });
    this.figures = analyse(this.register, this.limit);
  }

  async pdf(title) {
    const file = new PdfFile(this.width, this.height, title);
    for (let p = 0; p < this.pages; p++) this.drawOn(file.page(), p);
    return file.bytes();
  }

  show(page, canvas, scale) { this.drawOn(new CanvasSurface(canvas, this.width, this.height, scale), page); }

  drawOn(surface, page) {
    this.on = surface;
    this.draw(page);
  }

  // Shared parts

  /** Takes the space down to 94 points. */
  drawHeading(title) {
    let x = MARGIN, y = MARGIN + 12;
    if (this.logo) {
      const scale = Math.min(54 / this.logo.width, 54 / this.logo.height);
      const w = this.logo.width * scale, h = this.logo.height * scale;
      this.on.picture(this.logo, x, MARGIN + (54 - h) / 2, w, h);
      x += w + 12;
    }
    if (this.university) {
      this.style(14, true);
      this.left(this.university, x, this.right, y);
      y += 16;
    }
    this.style(12, true, BRAND);
    this.left(title, x, this.right, y);
    this.style(9);
    this.left(`Course: ${this.course}`, x, this.right, y + 14);
    if (this.teacher) this.left(`Course teacher: ${this.teacher}`, x, this.right, y + 26);
    this.on.rect(MARGIN, 88, this.right - MARGIN, 2, BRAND);
  }

  drawFoot(page, note, signature) {
    const y = this.height - MARGIN;
    if (signature) {
      this.style(9);
      this.left("Teacher's signature: ______________________________        Date: ____________________", MARGIN, this.right, y - 20);
    }
    this.style(7.5, false, MUTED);
    this.left(note, MARGIN, this.right - 70, y);
    this.rightAligned(`Page ${page + 1} of ${this.pages}`, this.right, y);
  }

  /** Boxes side by side: [figure, what it means]. */
  drawTiles(top, tiles) {
    const gap = 8, w = (this.right - MARGIN - gap * (tiles.length - 1)) / tiles.length;
    tiles.forEach(([value, meaning], i) => {
      const x = MARGIN + i * (w + gap), h = 42, r = 4;
      this.on.shape([['M', x + r, top], ['L', x + w - r, top], ['Q', x + w, top, x + w, top + r], ['L', x + w, top + h - r],
        ['Q', x + w, top + h, x + w - r, top + h], ['L', x + r, top + h], ['Q', x, top + h, x, top + h - r], ['L', x, top + r],
        ['Q', x, top, x + r, top]], TINT);
      this.style(17, true);
      this.left(String(value), x + 6, x + w, top + 21);
      this.style(8, false, MUTED);
      this.left(meaning, x + 6, x + w, top + 34);
    });
  }

  /**
   * Upright bars from zero.
   * @param box { x, y, w, h }
   * @param b { title, labels, values (null leaves a gap), ticks (from 0 to the highest), unit, limit (a dashed line),
   *            note (beside the title), compare (a short dark line on each bar for the whole class) }
   */
  drawBars(box, { title, labels, values, ticks, unit = '', limit = 0, note = '', compare = [] }) {
    const end = box.x + box.w, start = box.x + 24, top = box.y + 28, bottom = box.y + box.h - 13;
    const level = v => bottom - (bottom - top) * v / ticks.at(-1);
    this.style(9.5, true);
    this.left(title, box.x - 3, end, box.y + 9);
    this.style(7, false, MUTED);
    for (const t of ticks) {
      this.line(start, level(t), end, level(t));
      this.rightAligned(figure(t) + unit, start - 3, level(t) + 2.5);
    }
    const slot = (end - start) / Math.max(1, labels.length), bar = Math.min(22, slot - Math.min(2, slot * 0.25));
    const step = Math.max(1, Math.ceil((Math.max(0, ...labels.map(l => this.measure(l))) + 3) / slot));
    labels.forEach((label, i) => {
      const middle = start + slot * (i + 0.5), value = values[i];
      this.style(7, false, MUTED);
      if (i % step === 0) this.centered(label, middle, bottom + 9);
      if (value == null) return;
      const y = level(value);
      if (bottom - y > 0.5) {
        const r = Math.min(3, bar / 2, bottom - y), x1 = middle - bar / 2, x2 = middle + bar / 2;
        this.on.shape([['M', x1, bottom], ['L', x1, y + r], ['Q', x1, y, x1 + r, y], ['L', x2 - r, y], ['Q', x2, y, x2, y + r],
          ['L', x2, bottom]], BRAND); // round at the top only
      }
      let over = y;
      if (compare[i] != null) {
        const at = level(compare[i]);
        this.on.rect(middle - slot * 0.45, at - 1.6, slot * 0.9, 3.2, WHITE);
        this.on.rect(middle - slot * 0.45, at - 0.7, slot * 0.9, 1.4, BLACK);
        if (at < y + 1 && at > y - 12) over = at; // the figure is not across the dark line
      }
      if (slot >= 19) {
        this.style(7, true);
        this.centered(figure(value), middle, over - 3);
      }
    });
    if (limit > 0) this.line(start, level(limit), end, level(limit), RED, 0.9, [4, 3]);
    this.style(7.5, false, MUTED);
    this.rightAligned(note, end, box.y + 9);
  }

  /** Rows of [name, figure]; what does not fit is counted in the last line. */
  drawList(box, title, rows, empty, color) {
    const from = box.x - 3, end = box.x + box.w, room = Math.floor((box.h - 16) / 13);
    const shown = rows.length <= room ? rows.length : room - 1;
    let y = box.y + 26;
    this.style(9.5, true);
    this.left(title, from, end, box.y + 9);
    for (const [name, value] of rows.slice(0, shown)) {
      this.style(8.5);
      this.left(name, from, end - 52, y);
      this.style(8.5, true, color);
      this.rightAligned(value, end, y);
      this.line(box.x, y + 3.5, end, y + 3.5);
      y += 13;
    }
    this.style(8.5, false, MUTED);
    if (!rows.length) this.left(empty, from, end, y);
    if (shown < rows.length) this.left(`and ${rows.length - shown} more, see the next pages`, from, end, y);
  }

  // Text and lines

  style(size, bold = false, color = BLACK) { Object.assign(this, { size, bold, color }); }
  measure(s) { return measure(s, this.size, this.bold); }
  put(s, x, y) { this.on.text(s, x, y, this.size, this.bold, this.color); }
  centered(s, x, y) { this.put(s, x - this.measure(s) / 2, y); }
  rightAligned(s, x, y) { this.put(s, x - this.measure(s), y); }

  /** Text that is too long for its place ends with dots. */
  left(s, from, to, y) {
    const room = to - from - 4;
    let shown = s;
    if (this.measure(s) > room) {
      const kept = Array.from(s);
      while (kept.length && this.measure(kept.join('') + '…') > room) kept.pop();
      shown = kept.join('').trim() + '…';
    }
    this.put(shown, from + 3, y);
  }

  line(x1, y1, x2, y2, color = GRID, thick = 0.5, dashes = []) { this.on.line(x1, y1, x2, y2, color, thick, dashes); }
}

const ROWS = 25, COLUMNS = 24, TABLE_TOP = 98, HEAD = 63, ROW = 14, TOTAL = 40;
const FIXED = [['S.No.', 28], ['Student Name', 160], ['Enrolment No', 86], ['Roll No', 56]];
const parts = (count, each) => Math.max(1, Math.ceil(count / each));

/**
 * The report of one section, A4 landscape: a page with figures and charts, then the attendance sheet with a column for each
 * recorded class, then the performance sheet with a column for each marked week. Many students or classes continue on more pages;
 * the totals are beside the last columns.
 */
export class SectionReport extends Report {
  /** @param o also withAttendance: false makes a report about performance only */
  constructor(o) {
    super(o, 842, 595);
    this.attendance = o.withAttendance && this.figures.classes.length > 0;
    this.performance = this.figures.weeks.length > 0;
    this.studentParts = parts(this.register.students.length, ROWS);
    this.sheets = [this.attendance && this.attendanceSheet(), this.performance && this.performanceSheet()].filter(Boolean);
    this.pages = 1 + this.sheets.reduce((sum, s) => sum + this.pageCount(s), 0);
  }

  pageCount(sheet) { return this.studentParts * parts(sheet.heads.length, COLUMNS); }

  draw(page) {
    if (page === 0) {
      this.drawOverview();
      return;
    }
    let at = page - 1;
    for (const sheet of this.sheets) {
      if (at < this.pageCount(sheet)) {
        this.drawSheet(sheet, at, page);
        return;
      }
      at -= this.pageCount(sheet);
    }
  }

  // Figures and charts

  drawOverview() {
    const a = this.figures;
    const name = this.attendance && this.performance ? 'Attendance and performance report'
      : this.attendance ? 'Attendance report' : 'Class performance report';
    this.drawHeading(name + SEPARATOR + this.section);
    const tiles = [[this.register.students.length, 'Students']];
    if (this.attendance) tiles.push([a.classes.length, 'Classes taken'], [percent(a.attendance), 'Overall attendance'],
      [a.low.length, `Students below ${this.limit}%`]);
    if (this.performance) tiles.push([a.weeks.length, 'Weeks with marks'], [`${figure(a.performance)} / ${MAX_MARK}`, 'Average performance']);
    this.drawTiles(100, tiles);
    let top = 158;
    if (this.attendance) {
      this.drawCharts(top, 186, true, true);
      top += 198;
    }
    if (this.performance) this.drawCharts(top, 186, false, true);
    this.drawFoot(0, `W = week${this.perWeek === 1 ? '' : ', C = class'}  ·  Only recorded classes and weeks count  ·  Made on `
      + longDay(this.today), false);
  }

  /** One row: over time, how the students are spread, and the names to look at. */
  drawCharts(y, h, ofAttendance, withList) {
    const a = this.figures, spread = withList ? 210 : 260, names = withList ? 200 : 0;
    const time = { x: MARGIN, y, w: this.right - MARGIN - spread - 18 - (withList ? names + 18 : 0), h };
    const bands = { x: time.x + time.w + 18, y, w: spread, h }, list = { x: this.right - names, y, w: names, h };
    if (ofAttendance) {
      this.drawBars(time, { title: this.perWeek === 1 ? 'Students present in each week' : 'Students present in each class',
        labels: a.classes.map(i => shortClass(i, this.perWeek)), values: a.classPercent, ticks: [0, 25, 50, 75, 100], unit: '%',
        limit: this.limit, note: `- - -  limit ${this.limit}%` });
      this.drawBars(bands, spreadBars('Number of students by attendance', ATTENDANCE_BANDS, a.inAttendanceBand));
      if (withList) this.drawList(list, `Students below ${this.limit}%`, a.low.map(s => [s.name, s.percentText]), 'None', RED);
    } else {
      this.drawBars(time, { title: 'Average performance mark in each week', labels: a.weeks.map(w => `W${w}`), values: a.weekAverage,
        ticks: MARK_TICKS });
      this.drawBars(bands, spreadBars('Number of students by average mark', PERFORMANCE_BANDS, a.inPerformanceBand));
      if (withList) this.drawList(list, 'Highest average marks (first 10)',
        a.best.slice(0, 10).map(s => [s.name, `${s.performanceAverage} / ${MAX_MARK}`]), 'No marks above 0 yet', BLACK);
    }
  }

  /** The two charts as a picture for the Word report; null if there is nothing to draw. */
  async chartPicture(ofAttendance) {
    if (!(ofAttendance ? this.attendance : this.performance)) return null;
    const width = this.width - 2 * MARGIN, height = 200, canvas = document.createElement('canvas');
    this.on = new CanvasSurface(canvas, width, height, 2.5);
    this.on.c.translate(-MARGIN, 0);
    this.drawCharts(0, height, ofAttendance, false);
    return { png: await pictureBytes(canvas, 'image/png'), width, height };
  }

  // Tables. All students for the first columns come first, then all students for the next columns. A cell is [text, is red].

  attendanceSheet() {
    const { classes } = this.figures, r = this.register;
    return {
      title: `Attendance sheet  ·  ${this.section}  ·  ${r.students.length} students  ·  ${classes.length} classes taken`,
      note: 'W = week, C = class, P = present, A = absent, - = not marked (does not count)',
      heads: classes.map(i => shortClass(i, this.perWeek) + (r.dates[i] ? `, ${shortDay(r.dates[i])}` : '')),
      totalNames: ['Present', 'Classes', '%'],
      cell: (s, column) => [s.marks[classes[column]] ?? '-', s.marks[classes[column]] === 'A'],
      totals: s => [[s.present], [s.marked], [s.percentText.replace('%', '') || '-', s.isBelow(this.limit)]],
    };
  }

  performanceSheet() {
    const { weeks } = this.figures;
    return {
      title: `Performance sheet  ·  ${this.section}  ·  ${this.register.students.length} students  ·  `
        + (weeks.length === 1 ? '1 week marked' : `${weeks.length} weeks marked`),
      note: `Marks from 0 to ${MAX_MARK} in each week, - = not marked (does not count)`,
      heads: weeks.map(w => `Week ${w}`),
      totalNames: ['Total', 'Out of', 'Average'],
      cell: (s, column) => [s.performance[weeks[column]] ?? '-'],
      totals: s => [[s.performanceTotal], [s.performanceOutOf], [s.performanceAverage || '-']],
    };
  }

  drawSheet(sheet, part, page) {
    this.drawHeading(sheet.title);
    const firstStudent = part % this.studentParts * ROWS, firstColumn = Math.floor(part / this.studentParts) * COLUMNS;
    const students = this.register.students.slice(firstStudent, firstStudent + ROWS);
    const shown = range(firstColumn, Math.min(firstColumn + COLUMNS, sheet.heads.length) - 1);
    const last = firstColumn + COLUMNS >= sheet.heads.length, totalNames = last ? sheet.totalNames : [];

    const edges = [MARGIN];
    const column = width => edges.push(edges.at(-1) + width);
    for (const [, width] of FIXED) column(width);
    const each = Math.min(24, (this.right - edges.at(-1) - TOTAL * totalNames.length) / Math.max(1, shown.length));
    shown.forEach(() => column(each));
    totalNames.forEach(() => column(TOTAL));
    const end = edges.at(-1), firstTotal = FIXED.length + shown.length, middle = i => (edges[i] + edges[i + 1]) / 2;

    const body = TABLE_TOP + HEAD, headLine = body - 6;
    students.forEach((_, r) => { if (r % 2) this.on.rect(MARGIN, body + ROW * r, end - MARGIN, ROW, TINT); });
    this.on.rect(MARGIN, TABLE_TOP, end - MARGIN, HEAD, BRAND);
    for (const r of range(0, students.length)) this.line(MARGIN, body + ROW * r, end, body + ROW * r);
    for (const x of edges) this.line(x, body, x, body + ROW * students.length);

    this.style(8, true, WHITE);
    FIXED.forEach(([name], i) => this.left(name, edges[i], edges[i + 1], headLine));
    totalNames.forEach((name, i) => this.centered(name, middle(firstTotal + i), headLine));
    shown.forEach((c, i) => this.on.text(sheet.heads[c], middle(FIXED.length + i) + 3, headLine, 7, true, WHITE, true));

    students.forEach((s, r) => {
      const y = body + ROW * r + 10;
      this.style(8);
      [String(firstStudent + r + 1), s.name, s.hasEnrolment ? s.enrolment : '', s.roll]
        .forEach((text, i) => this.left(text, edges[i], edges[i + 1], y));
      const put = ([text, red], i) => {
        this.style(8, red, red ? RED : BLACK);
        this.centered(String(text), middle(i), y);
      };
      shown.forEach((c, i) => put(sheet.cell(s, c), FIXED.length + i));
      if (last) sheet.totals(s).forEach((cell, i) => put(cell, firstTotal + i));
    });
    this.drawFoot(page, `${sheet.note}  ·  Made on ${longDay(this.today)}`, true);
  }
}

/** Whole numbers with room for the figure above the highest bar. */
function spreadBars(title, labels, values) {
  let step = Math.floor((Math.max(4, ...values) + 3) / 4);
  if (step > 5) step = Math.ceil(step / 5) * 5;
  return { title, labels, values, ticks: [0, 1, 2, 3, 4].map(i => i * step) };
}

const GRID_TOP = 222, GRID_ROW = 17, WEEK_COLUMN = 70;

/** One upright A4 page for each student: attendance in every class and the performance mark of every week. */
export class StudentReport extends Report {
  /** @param o also students: those who get a page, all from the register */
  constructor(o) {
    super(o, 595, 842);
    this.pages = this.students.length;
    this.weekAverage = range(1, WEEKS).map(w => this.figures.weekAverage[this.figures.weeks.indexOf(w)] ?? null);
  }

  draw(page) {
    const s = this.students[page], x = MARGIN - 3, { right, limit } = this;
    this.drawHeading(`Student report  ·  ${this.section}`);
    this.style(16, true);
    this.left(s.name, x, right, 114);
    this.style(10, false, MUTED);
    this.left([s.hasEnrolment && `Enrolment No: ${s.enrolment}`, s.roll && `Roll No: ${s.roll}`].filter(Boolean).join('     '), x, right, 130);
    this.drawTiles(140, [[s.percentText || '-', 'Attendance'], [`${s.present} of ${s.marked}`, 'Classes present'], [s.absent, 'Classes absent'],
      [s.performanceWeeks ? `${s.performanceTotal} / ${s.performanceOutOf}` : '-', 'Performance total'],
      [s.performanceWeeks ? `${s.performanceAverage} / ${MAX_MARK}` : '-', 'Average mark']]);
    const low = s.isBelow(limit);
    this.style(9, low, low ? RED : MUTED);
    this.left((!s.marked ? 'No classes marked yet.' : `Attendance ${low ? 'is below' : 'meets'} the limit of ${limit}%.`)
      + `  Whole section: attendance ${percent(this.figures.attendance)}, average mark ${figure(this.figures.performance)}`, x, right, 198);
    this.drawGrid(s);
    this.drawBars({ x: MARGIN, y: 540, w: right - MARGIN, h: 208 }, {
      title: `Class performance in each week (0 to ${MAX_MARK})`, labels: range(1, WEEKS).map(w => `W${w}`),
      values: range(1, WEEKS).map(w => s.performance[w] ?? null), ticks: MARK_TICKS, compare: this.weekAverage,
      note: this.figures.weeks.length ? 'Bar = student,  black line = section average' : 'No performance marks yet' });
    this.drawFoot(page, `- = not marked (does not count)  ·  Made on ${longDay(this.today)}`, true);
  }

  drawGrid(s) {
    const { right, perWeek, register } = this, width = right - MARGIN;
    const first = MARGIN + WEEK_COLUMN, each = (right - first) / perWeek, middle = c => first + each * (c - 0.5);
    this.style(9.5, true);
    this.left('Attendance in each class', MARGIN - 3, right, GRID_TOP - 6);
    this.on.rect(MARGIN, GRID_TOP, width, GRID_ROW, BRAND);
    this.style(8.5, true, WHITE);
    this.left('Week', MARGIN, first, GRID_TOP + 12);
    for (const c of range(1, perWeek)) this.centered(perWeek === 1 ? 'Attendance' : `Class ${c}`, middle(c), GRID_TOP + 12);
    for (const w of range(1, WEEKS)) {
      const y = GRID_TOP + GRID_ROW * w;
      if (w % 2 === 0) this.on.rect(MARGIN, y, width, GRID_ROW, TINT);
      this.style(8.5);
      this.left(`Week ${w}`, MARGIN, first, y + 12);
      for (const c of range(1, perWeek)) {
        const i = indexOf(w, c), mark = s.marks[i];
        if (!register.isTaken(i)) continue;
        const word = !mark ? '-' : perWeek > 4 ? mark : mark === 'P' ? 'Present' : 'Absent';
        this.style(8.5, mark === 'A', mark === 'A' ? RED : BLACK);
        this.centered(word + (register.dates[i] ? `, ${shortDay(register.dates[i])}` : ''), middle(c), y + 12);
      }
    }
    const top = GRID_TOP + GRID_ROW, bottom = GRID_TOP + GRID_ROW * (WEEKS + 1);
    for (const w of range(1, WEEKS + 1)) this.line(MARGIN, GRID_TOP + GRID_ROW * w, right, GRID_TOP + GRID_ROW * w);
    this.line(MARGIN, top, MARGIN, bottom);
    for (const c of range(0, perWeek)) this.line(first + each * c, top, first + each * c, bottom);
  }
}

export async function pictureBytes(canvas, type) {
  const blob = await new Promise(done => canvas.toBlob(done, type, 0.9));
  if (!blob) throw new Error('no picture');
  return new Uint8Array(await blob.arrayBuffer());
}
