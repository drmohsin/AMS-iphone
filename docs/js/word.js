// The report of one section as a real Word document: A4 landscape with tables that can be edited.
import { MAX_MARK, SEPARATOR, analyse, figure, longDay, percent, shortClass } from './model.js';
import { PACKAGE, XML } from './excel.js';
import { pack, xmlText } from './zip.js';

const W = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const REL = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const DRAWING = 'http://schemas.openxmlformats.org/drawingml/2006/';
const BRAND = '1F4E79', RED = 'B71C1C', GRAY = '616161';
/** In twentieths of a point. */
const TEXT_WIDTH = 14570;

/**
 * @param o { university, course, teacher, section, today, limit, perWeek, withAttendance, logo, attendanceCharts, performanceCharts };
 *          each picture is { png, width, height } or missing; without attendance it is a report about performance only
 */
export function wordReport(o, register) {
  const a = analyse(register, o.limit);
  const attendance = o.withAttendance && a.classes.length > 0, performance = a.weeks.length > 0;
  const d = new Document();
  if (o.logo) {
    const scale = Math.min(56 / o.logo.width, 56 / o.logo.height);
    d.picture(o.logo.png, o.logo.width * scale, o.logo.height * scale, 'University logo');
  }
  if (o.university) d.paragraph(o.university, 28, { bold: true });
  d.paragraph(attendance && performance ? 'Attendance and performance report' : attendance ? 'Attendance report'
    : 'Class performance report', 36, { bold: true, color: BRAND, after: 60 });
  d.paragraph(`Course: ${o.course}`, 22);
  if (o.teacher) d.paragraph(`Course teacher: ${o.teacher}`, 22);
  d.paragraph([o.section, `${register.students.length} students`, `Made on ${longDay(o.today)}`].join(SEPARATOR), 22, { after: 160 });

  d.heading('Overview');
  const facts = [['Measure', 'Value'], ['Students', register.students.length]];
  if (attendance) facts.push(['Classes taken', a.classes.length], ['Overall attendance', percent(a.attendance)],
    [`Students below ${o.limit}%`, a.low.length]);
  if (performance) facts.push(['Weeks with performance marks', a.weeks.length],
    ['Average performance', `${figure(a.performance)} of ${MAX_MARK}`]);
  d.table(facts, [4200, 2200], { centerFrom: 1 });
  if (attendance) writeAttendance(d, o, register, a);
  if (performance) writePerformance(d, o, register, a);
  d.paragraph("Teacher's signature: ______________________________          Date: ____________________", 22, { before: 480 });
  return d.pack();
}

const enrolmentOf = s => s.hasEnrolment ? s.enrolment : '';

function writeAttendance(d, o, register, a) {
  d.heading('Attendance', true);
  if (o.attendanceCharts) d.wide(o.attendanceCharts, 'Attendance charts');
  d.paragraph(`Students below ${o.limit}%`, 24, { bold: true, color: BRAND, before: 160, after: 60, keepNext: true });
  if (!a.low.length) d.paragraph('None.', 22, { after: 120 });
  else d.table([['Student Name', 'Enrolment No', 'Roll No', 'Present', 'Classes', '%'],
    ...a.low.map(s => [s.name, enrolmentOf(s), s.roll, s.present, s.marked, s.percentText])],
  [4600, 2300, 1700, 1100, 1100, 1100], { centerFrom: 3 });

  d.heading('Attendance of each student', true);
  const rows = register.students.map((s, n) => [n + 1, s.name, enrolmentOf(s), s.roll, s.present, s.marked, s.percentText || '-',
    a.classes.filter(i => s.marks[i] === 'A').map(i => shortClass(i, o.perWeek)).join(', ')]);
  d.table([['S.No.', 'Student Name', 'Enrolment No', 'Roll No', 'Present', 'Classes', '%', 'Absent in'], ...rows],
    [750, 3500, 2000, 1450, 950, 950, 950, 4020],
    { centerFrom: 4, leftAgain: 7, isRed: (row, column) => column === 6 && register.students[row - 1].isBelow(o.limit) });
  d.paragraph(`W = week${o.perWeek === 1 ? '' : ', C = class'}. Classes without a mark do not count.`, 18, { color: GRAY });
}

function writePerformance(d, o, register, a) {
  d.heading('Class performance', true);
  if (o.performanceCharts) d.wide(o.performanceCharts, 'Performance charts');
  d.heading('Performance of each student');
  const rows = register.students.map((s, n) => [n + 1, s.name, s.roll || s.enrolment, ...a.weeks.map(w => s.performance[w] ?? '-'),
    s.performanceTotal, s.performanceOutOf, s.performanceAverage || '-']);
  const each = Math.min(510, Math.floor((TEXT_WIDTH - 6920) / a.weeks.length)); // 16 weeks just fit
  d.table([['S.No.', 'Student Name', 'Roll No', ...a.weeks.map(w => `W${w}`), 'Total', 'Out of', 'Average'], ...rows],
    [620, 2600, 1350, ...a.weeks.map(() => each), 750, 750, 850], { centerFrom: 3 });
  d.paragraph(`Marks are from 0 to ${MAX_MARK}. Weeks without a mark (-) do not count.`, 18, { color: GRAY });
}

const run = (text, halfPoints, bold = false, color = '000000') => `<w:r><w:rPr>${bold ? '<w:b/>' : ''}<w:color w:val="${color}"/>`
  + `<w:sz w:val="${halfPoints}"/></w:rPr><w:t xml:space="preserve">${xmlText(text)}</w:t></w:r>`;

class Document {
  constructor() {
    this.body = '';
    this.pictures = [];
  }

  heading(text, newPage = false) {
    this.body += `<w:p><w:pPr><w:pStyle w:val="Heading1"/>${newPage ? '<w:pageBreakBefore/>' : ''}</w:pPr>`
      + `<w:r><w:t xml:space="preserve">${xmlText(text)}</w:t></w:r></w:p>`;
  }

  paragraph(text, halfPoints, { bold = false, color, before = 0, after = 0, keepNext = false } = {}) {
    this.body += `<w:p><w:pPr>${keepNext ? '<w:keepNext/>' : ''}<w:spacing w:before="${before}" w:after="${after}"/></w:pPr>`
      + run(text, halfPoints, bold, color) + '</w:p>';
  }

  /** The first row is the head and is repeated on every page. */
  table(rows, widths, { centerFrom, leftAgain = -1, isRed = () => false }) {
    let out = `<w:tbl><w:tblPr><w:tblW w:w="${widths.reduce((a, b) => a + b)}" w:type="dxa"/><w:tblBorders>`
      + ['top', 'left', 'bottom', 'right', 'insideH', 'insideV'].map(side =>
        `<w:${side} w:val="single" w:sz="4" w:space="0" w:color="BFBFBF"/>`).join('')
      + '</w:tblBorders><w:tblLayout w:type="fixed"/><w:tblCellMar><w:left w:w="40" w:type="dxa"/><w:right w:w="40" w:type="dxa"/>'
      + '</w:tblCellMar></w:tblPr><w:tblGrid>' + widths.map(w => `<w:gridCol w:w="${w}"/>`).join('') + '</w:tblGrid>';
    rows.forEach((row, i) => {
      const head = i === 0, fill = head ? BRAND : i % 2 === 0 ? 'F3F6F9' : '';
      out += `<w:tr><w:trPr><w:cantSplit/>${head ? '<w:tblHeader/>' : ''}</w:trPr>`;
      widths.forEach((width, c) => {
        const red = !head && isRed(i, c);
        out += `<w:tc><w:tcPr><w:tcW w:w="${width}" w:type="dxa"/>${fill && `<w:shd w:val="clear" w:color="auto" w:fill="${fill}"/>`}`
          + '<w:vAlign w:val="center"/></w:tcPr><w:p><w:pPr><w:spacing w:before="30" w:after="30"/>'
          + (c >= centerFrom && c !== leftAgain ? '<w:jc w:val="center"/>' : '') + '</w:pPr>'
          + run(row[c], 19, head || red, head ? 'FFFFFF' : red ? RED : '000000') + '</w:p></w:tc>';
      });
      out += '</w:tr>';
    });
    this.body += out + '</w:tbl><w:p><w:pPr><w:spacing w:after="60"/></w:pPr></w:p>';
  }

  wide(p, description) { this.picture(p.png, 728, 728 * p.height / p.width, description); }

  picture(png, width, height, description) {
    const n = this.pictures.push(png);
    const size = `cx="${Math.round(width * 12700)}" cy="${Math.round(height * 12700)}"`;
    this.body += '<w:p><w:pPr><w:spacing w:after="80"/></w:pPr><w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0">'
      + `<wp:extent ${size}/><wp:docPr id="${n}" name="Picture ${n}" descr="${description}"/><a:graphic>`
      + `<a:graphicData uri="${DRAWING}picture"><pic:pic><pic:nvPicPr><pic:cNvPr id="${n}" name="Picture ${n}"/><pic:cNvPicPr/></pic:nvPicPr>`
      + `<pic:blipFill><a:blip r:embed="rId${n + 1}"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>`
      + `<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext ${size}/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>`
      + '</pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>';
  }

  pack() {
    const link = (id, kind, target) => `<Relationship Id="${id}" Type="${REL}/${kind}" Target="${target}"/>`;
    const links = inside => `${XML}<Relationships xmlns="${PACKAGE}relationships">${inside}</Relationships>`;
    const type = (part, kind) => `<Override PartName="/word/${part}.xml" ContentType="application/vnd.openxmlformats-officedocument`
      + `.wordprocessingml.${kind}+xml"/>`;
    const field = name => `<w:fldSimple w:instr="${name}">${run('1', 18, false, GRAY)}</w:fldSimple>`;
    return pack([
      ['[Content_Types].xml', `${XML}<Types xmlns="${PACKAGE}content-types"><Default Extension="rels" ContentType="application/vnd`
        + '.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>'
        + '<Default Extension="png" ContentType="image/png"/>' + type('document', 'document.main') + type('styles', 'styles')
        + type('footer1', 'footer') + '</Types>'],
      ...this.pictures.map((png, i) => [`word/media/image${i + 1}.png`, png]),
      ['_rels/.rels', links(link('rId1', 'officeDocument', 'word/document.xml'))],
      ['word/_rels/document.xml.rels', links(link('rId0', 'styles', 'styles.xml') + link('rId1', 'footer', 'footer1.xml')
        + this.pictures.map((_, i) => link(`rId${i + 2}`, 'image', `media/image${i + 1}.png`)).join(''))],
      ['word/document.xml', `${XML}<w:document xmlns:w="${W}" xmlns:r="${REL}" xmlns:wp="${DRAWING}wordprocessingDrawing" `
        + `xmlns:a="${DRAWING}main" xmlns:pic="${DRAWING}picture"><w:body>${this.body}<w:sectPr>`
        + '<w:footerReference w:type="default" r:id="rId1"/><w:pgSz w:w="16838" w:h="11906" w:orient="landscape"/>'
        + '<w:pgMar w:top="1000" w:right="1134" w:bottom="1000" w:left="1134" w:header="500" w:footer="500" w:gutter="0"/>'
        + '</w:sectPr></w:body></w:document>'],
      ['word/footer1.xml', `${XML}<w:ftr xmlns:w="${W}"><w:p><w:pPr><w:jc w:val="right"/></w:pPr>${run('Page ', 18, false, GRAY)}`
        + `${field('PAGE')}${run(' of ', 18, false, GRAY)}${field('NUMPAGES')}</w:p></w:ftr>`],
      ['word/styles.xml', `${XML}<w:styles xmlns:w="${W}"><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" `
        + 'w:hAnsi="Calibri" w:eastAsia="Calibri" w:cs="Calibri"/><w:sz w:val="22"/></w:rPr></w:rPrDefault></w:docDefaults>'
        + '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>'
        + '<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/>'
        + '<w:next w:val="Normal"/><w:pPr><w:keepNext/><w:spacing w:before="200" w:after="120"/><w:outlineLvl w:val="0"/></w:pPr>'
        + `<w:rPr><w:b/><w:color w:val="${BRAND}"/><w:sz w:val="30"/></w:rPr></w:style></w:styles>`],
    ]);
  }
}
