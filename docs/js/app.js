// The screens of the app.
import { CLASSES, LEVELS, MAX_MARK, MAX_PER_WEEK, SECTIONS, SEPARATOR, TERMS, UserError, WEEKS, className, classOf, cleanName, emptyInfo,
  indexOf, longDay, percent, range, tidy, today, weekOf } from './model.js';
import { courseWorkbook, performanceWorkbook, templateWorkbook } from './excel.js';
import { readList } from './lists.js';
import { PRIVACY } from './privacy.js';
import { SectionReport, StudentReport } from './reports.js';
import * as data from './store.js';
import { store } from './store.js';
import { ask, canShare, chip, choose, closeAll, download, field, form, h, icon, isApple, isInstalled, makeFile, pick, pickFile, share,
  sheet, tell } from './ui.js';
import { wordReport } from './word.js';

const APP = 'AMS: Attendance Management System';
const main = document.querySelector('main'), header = document.querySelector('header'), nav = document.querySelector('nav');

/** What the teacher is looking at in the open course. `week` is the one of the Performance tab. */
const place = { course: 0, tab: 'attendance', section: 'A', index: 0, week: 1, query: '', byClass: false };

const TABS = { attendance: attendanceTab, performance: performanceTab, students: studentsTab, summary: summaryTab, setup: setupTab };

// ---- Drawing the page

function show() {
  const id = Number(/^#course-(\d+)$/.exec(location.hash)?.[1] ?? 0), course = data.courseBy(id);
  if (course && place.course !== id) openCourse(course);
  if (!course) place.course = 0;
  const active = document.activeElement, was = active && main.contains(active) ? nameOf(active) : null;
  document.body.classList.toggle('in-course', Boolean(course));
  document.title = course ? `${course.name} - AMS` : APP;
  header.replaceChildren(...course ? [h('a.back', { href: '#', 'aria-label': 'My courses' }, '‹ Courses'), h('h1', null, course.name)]
    : [h('h1', null, 'AMS')]);
  nav.hidden = !course;
  if (course) {
    nav.replaceChildren(...Object.keys(TABS).map(t => h('button', { type: 'button', 'aria-current': t === place.tab ? 'page' : null,
      onclick: () => {
        place.tab = t;
        place.query = '';
        show();
        scrollTo(0, 0);
      } }, icon(t), t[0].toUpperCase() + t.slice(1))));
  }
  main.replaceChildren(...(course ? TABS[place.tab](course, course.register(place.section)) : home()).flat().filter(Boolean));
  if (was) [...main.querySelectorAll('button, select, input')].find(e => nameOf(e) === was)?.focus({ preventScroll: true });
}

const nameOf = e => e.tagName + (e.getAttribute('aria-label') ?? e.textContent);

function openCourse(course) {
  const first = course.usedSections[0];
  Object.assign(place, { course: course.id, tab: first ? 'attendance' : 'setup', query: '', byClass: false });
  openSection(course, store.settings.openSection[course.id] ?? first ?? 'A');
}

function openSection(course, section) {
  const r = course.register(section), last = r.takenClasses.at(-1);
  Object.assign(place, { section, query: '', index: r.nextClass(course.info.perWeek), week: last === undefined ? 1 : weekOf(last) });
}

/** Changes the marks of the open section and shows the result. */
function edit(change) {
  data.changeRegister(place.course, place.section, change);
  show();
}

const row = (...items) => h('div.row', null, items);
const counted = (n, word) => `${n} ${word}${n === 1 ? '' : 's'}`;

// ---- Welcome

function home() {
  const { teacher, university } = store.settings, { photo, logo } = store;
  return [
    isApple && !isInstalled && h('section.card.important', null, h('h2', null, 'First add AMS to your Home Screen'),
      h('p', null, 'In Safari, tap the Share button (on some iPhones first tap •••), then "Add to Home Screen". Then open AMS from its icon.'),
      h('p', null, 'Do this before you enter anything: what you type here in Safari does not move to the Home Screen app.')),
    h('section.card.title', null,
      logo && h('img.logo', { src: logo.url, alt: university || 'University logo' }),
      h('div', null, h('strong', null, APP), university && h('p', null, university)),
      h('img.app', { src: 'icons/icon-192.png', alt: '' })),
    h('section.card.welcome', null,
      h('button.photo', { type: 'button', 'aria-label': photo ? 'Your photo, change' : 'Add your photo', onclick: changePhoto },
        photo ? h('img', { src: photo.url, alt: '' }) : icon('person')),
      h('p', null, 'Welcome'),
      teacher && h('h2', null, teacher),
      row(chip(photo ? 'Change photo' : 'Add photo', changePhoto),
        chip(teacher ? 'Edit name' : 'Enter your name', editTeacher, { on: !teacher })),
      chip('University name and logo', changeUniversity)),
    h('h2.group', null, 'My courses'),
    h('section.card', null, chip('Add course', () => courseForm(null), { on: true }),
      !store.courses.length && h('p.quiet', null, 'Add each course you teach this semester.'),
      store.courses.toReversed().map(courseCard)), // the latest course first
    h('button.link', { type: 'button', onclick: () => {
      const d = sheet('Privacy policy', h('p.lines', null, PRIVACY), h('button.main', { type: 'button', onclick: () => d.close() }, 'Done'));
    } }, 'Privacy policy'),
  ];
}

function courseCard(c) {
  const { department, perWeek } = c.info, sections = c.usedSections;
  const students = sections.reduce((sum, s) => sum + c.register(s).students.length, 0);
  const lines = [c.details.filter(d => d !== department).join(SEPARATOR), department, `Classes Per Week: ${perWeek}`,
    sections.length ? `${sections.length === 1 ? 'Section' : 'Sections'} ${sections.join(', ')}${SEPARATOR}${counted(students, 'student')}`
      : 'No class lists yet'];
  return h('div.course', null,
    h('a', { href: `#course-${c.id}` }, h('strong', null, c.name), lines.filter(Boolean).map(l => h('small', null, l))),
    h('button.bin', { type: 'button', 'aria-label': `Delete ${c.name}`, onclick: () => askDelete(c) }, icon('trash')));
}

/** Always asks the teacher by name. */
async function askDelete(c) {
  const { teacher } = store.settings;
  const text = [teacher && `${teacher}, are you sure?\n`, c.name, ...c.details, '\nAll its sections, students, attendance and performance '
    + 'marks are deleted. This cannot be undone. If you need the record, share or save its Excel file first.'].filter(Boolean).join('\n');
  if (!await ask('Delete this course?', text, 'Delete', { danger: true })) return;
  await data.deleteCourse(c.id);
  location.hash = '';
  show();
}

function textForm(title, value, note, save, facts = {}) {
  const f = field(title, value, { autocapitalize: 'words', ...facts }, note);
  form(title, f.row, () => {
    save(f.input.value);
    show();
  }, { small: true });
}

const editTeacher = () => textForm('Your name', store.settings.teacher, 'Shown on this screen and in every Excel file and report.',
  data.setTeacher, { placeholder: 'For example Prof. Dr. Muhammad Mohsin Aman' });
const editEmail = then => textForm('Your email', store.settings.email, 'Reports are meant for this address, for all your courses.', v => {
  data.setEmail(v);
  if (store.settings.email) then?.();
}, { type: 'email', inputMode: 'email', autocapitalize: 'none', placeholder: 'name@university.edu' });

async function setPicture(which, file) {
  try {
    await data.setPicture(which, file);
    show();
  } catch (error) {
    if (!(error instanceof UserError)) throw error;
    tell('Picture not changed', error.message);
  }
}
const pickPicture = which => pickFile('image/*', file => setPicture(which, file));

function changePhoto() {
  if (!store.photo) pickPicture('photo');
  else choose('Your photo', [['Take or choose another photo', () => pickPicture('photo')], ['Remove photo', () => setPicture('photo', null)]]);
}

function changeUniversity() {
  choose('University', [
    ['Edit university name', () => textForm('University name', store.settings.university, 'Leave it empty to show no name.',
      data.setUniversity, { placeholder: 'The full name of your university' })],
    ['Choose logo', () => pickPicture('logo')],
    ...store.logo ? [['Show no logo', () => setPicture('logo', null)]] : []]);
}

/** Adds or edits a course. A new one starts with the semester, level and department of the latest. */
function courseForm(course) {
  const latest = store.courses.at(-1)?.info;
  const info = course?.info ?? { ...emptyInfo(), ...latest && { semester: latest.semester, level: latest.level, department: latest.department } };
  const [term = '', year = today().slice(0, 4)] = info.semester ? info.semester.split(' ') : [];
  const code = field('Course code', info.code, { placeholder: 'For example EE-457', autocapitalize: 'characters' });
  const title = field('Course title', info.title, { placeholder: 'For example Power System Protection', autocapitalize: 'words' });
  const terms = pick('Semester', TERMS, term), level = pick('Level', LEVELS, info.level);
  const years = field('Year of the semester', year, { inputMode: 'numeric', placeholder: 'For example 2027' });
  const batch = field('Batch', info.batch, { placeholder: 'For example 2022 or 2022-2023' });
  const department = field('Department', info.department, { placeholder: 'For example Electrical Engineering', autocapitalize: 'words' });
  const perWeek = pick('Classes Per Week', range(1, MAX_PER_WEEK), info.perWeek);
  form(course ? 'Edit course' : 'Add course',
    [code.row, title.row, terms.row, years.row, batch.row, level.row, department.row, perWeek.row], () => {
      const next = { code: code.input.value, title: title.input.value, batch: batch.input.value, department: department.input.value,
        semester: terms.value && `${terms.value} ${tidy(years.input.value)}`, level: level.value, perWeek: perWeek.value };
      if (course) {
        data.editCourse(course.id, next);
        openSection(data.courseBy(course.id), place.section);
        show();
      } else location.hash = `#course-${data.addCourse(next)}`;
    });
}

// ---- Parts of several tabs

const sectionPicker = course => h('div.segments', { role: 'group', 'aria-label': 'Section' }, SECTIONS.map(s => chip(s, () => {
  openSection(course, s);
  data.setOpenSection(course.id, s);
  show();
}, { on: s === place.section, label: `Section ${s}`, choice: true })));

/** ‹ Week › with a list of all weeks. */
function weekPicker(week, nameOfWeek, go) {
  const list = h('select', { 'aria-label': 'Week', onchange: () => go(Number(list.value)) },
    range(1, WEEKS).map(w => h('option', { value: String(w), selected: w === week }, nameOfWeek(w))));
  return [chip('‹', () => go(week - 1), { label: 'Previous week', disabled: week === 1 }), list,
    chip('›', () => go(week + 1), { label: 'Next week', disabled: week === WEEKS })];
}

/** The search box and the students it finds. Only the list is drawn again, so the keyboard stays open. */
function studentList(r, drawStudent) {
  if (!r.students.length) return [h('p.quiet', null, 'No students yet. Upload the class list in Setup.')];
  const list = h('div.list');
  const fill = () => {
    const found = r.students.filter(s => s.matches(place.query));
    list.replaceChildren(...found.length ? found.map(drawStudent) : [h('p.quiet', null, 'No student found.')]);
  };
  fill();
  return [h('input.search', { type: 'search', value: place.query, placeholder: 'Search name or roll number', 'aria-label': 'Search',
    autocomplete: 'off', autocapitalize: 'none', spellcheck: 'false', oninput: event => {
      place.query = event.target.value;
      fill();
    } }), list];
}

const names = s => [h('strong', null, s.name), h('small', null, s.numbers)];
const recordButton = (course, s, ...more) => h('button.names', { type: 'button', onclick: () => showRecord(course, s) }, names(s), more);

/** Everything recorded about one student, the missed classes first. */
function showRecord(course, s) {
  const r = course.register(place.section), { section } = place;
  const lines = (title, list) => list.length > 0 && [h('h3', null, title), h('dl', null, list.map(([a, b]) => [h('dt', null, a), h('dd', null, b)]))];
  const classes = (title, mark) => {
    const found = r.takenClasses.filter(i => s.marks[i] === mark);
    return lines(`${title}: ${found.length}`, found.map(i => [className(i, course.info.perWeek), r.dates[i] ? longDay(r.dates[i]) : '']));
  };
  const d = sheet('Student record', [h('p', null, names(s)),
    h('p', null, s.marked ? `Present ${s.present} of ${s.marked} classes (${s.percentText})` : 'No classes marked yet'),
    (s.marked > 0 || s.performanceWeeks > 0) && chip('PDF report', () => {
      d.close();
      make('students', course, section, s);
    }),
    classes('Absent', 'A'), classes('Present', 'P'), classes('Not marked, does not count', undefined),
    lines(`Performance: ${s.performanceTotal} of ${s.performanceOutOf} (average ${s.performanceAverage})`,
      Object.entries(s.performance).map(([w, mark]) => [`Week ${w}`, String(mark)]))],
  h('button.main', { type: 'button', onclick: () => d.close() }, 'Done'));
}

// ---- Attendance

function attendanceTab(course, r) {
  const { perWeek } = course.info, { index } = place, week = weekOf(index), classNo = classOf(index);
  const locked = r.isLocked(index), taken = r.isTaken(index), blank = r.count(undefined, index);
  const tick = i => r.isLocked(i) ? ' 🔒' : r.isTaken(i) ? ' ✓' : '';
  const counts = i => `${r.count('P', i)} present, ${r.count('A', i)} absent` + (r.count(undefined, i) ? `, ${r.count(undefined, i)} not marked` : '');
  const go = i => {
    place.index = i;
    show();
  };
  const weekName = w => {
    if (perWeek === 1) return `Week ${w}${tick(indexOf(w, 1))}`;
    const n = range(1, perWeek).filter(c => r.isTaken(indexOf(w, c))).length;
    return `Week ${w}${n ? ` (${n} taken)` : ''}`;
  };
  const day = r.dates[index] ?? today();
  // Not drawn again after a change, because that would close the calendar of the iPhone.
  const calendar = h('input', { type: 'date', value: day, disabled: locked, 'aria-label': 'Date', onchange: () => {
    if (/^\d{4}-\d\d-\d\d$/.test(calendar.value)) data.changeRegister(course.id, place.section, x => x.setDate(index, calendar.value));
    else calendar.value = data.courseBy(course.id).register(place.section).dates[index] ?? today();
  } });
  const mark = (s, value) => chip(value === 'P' ? 'Present' : 'Absent', () => edit(x => x.take(s.id, index, value)), {
    on: (taken ? s.marks[index] : 'P') === value, color: value === 'P' ? 'good' : 'bad', disabled: locked, choice: true,
    label: `${s.name}, ${value === 'P' ? 'Present' : 'Absent'}` });
  const where = `Section ${place.section}, ${className(index, perWeek)}: `;

  return [
    h('section.controls', null, sectionPicker(course),
      h('div.row.week', null, weekPicker(week, weekName, w => go(indexOf(w, classNo))), calendar),
      perWeek > 1 && h('div.classes', { className: `classes c${perWeek}` }, range(1, perWeek).map(c =>
        chip(`Class ${c}${tick(indexOf(week, c))}`, () => go(indexOf(week, c)), { on: c === classNo, choice: true }))),
      !locked && r.students.length > 0 && [
        row((!taken || blank > 0) && chip(taken ? 'Mark rest present' : 'Save attendance', () => edit(x => x.markRestPresent(index)),
          { on: true, color: 'good' }),
        taken && chip('Clear this class', async () => {
          if (await ask(`Clear ${className(index, perWeek)}?`, 'This class will count as not taken.', 'Clear', { danger: true })) edit(x => x.clear(index));
        }),
        perWeek > 1 && chip('Copy attendance', () => choose('Copy attendance from', range(1, perWeek).filter(c => c !== classNo).map(c => {
          const from = indexOf(week, c);
          return [`Class ${c}:  ${r.isTaken(from) ? counts(from) : 'not taken yet'}`, () => copy(from), !r.isTaken(from)];
        })))),
        chip('Save and lock attendance', lock, { on: true })]),
    h('p.status', { role: 'status' }, where + (taken ? `${counts(index)} ${locked ? '(saved and locked, cannot be edited)' : '(saved)'}`
      : 'not saved yet. Everyone is present unless you mark them absent.')),
    studentList(r, s => h('div.student', null, recordButton(course, s), h('div.marks', null, mark(s, 'P'), mark(s, 'A')))),
  ];

  async function copy(from) {
    if (!taken || await ask(`Replace ${className(index, perWeek)}?`, `Its marks are replaced with the marks of Class ${classOf(from)}. `
      + 'The date stays the same.', 'Replace', { danger: true })) edit(x => x.copy(from, index));
  }

  async function lock() {
    const date = calendar.value || day;
    const now = taken ? counts(index) : `All ${r.students.length} students present`;
    if (await ask('Save and lock attendance?', `Section ${place.section}, ${className(index, perWeek)}\n${longDay(date)}\n${now}\n\n`
      + 'The attendance cannot be edited after it is submitted. Please check it first.', 'Save and lock')) {
      edit(x => {
        x.setDate(index, date);
        x.lock(index);
      });
    }
  }
}

// ---- Performance: one mark a week for each student, 0 until the teacher gives another

function performanceTab(course, r) {
  const { week, section } = place, locked = r.isPerformanceLocked(week), marked = r.performanceCount(week), blank = r.students.length - marked;
  const above = r.students.filter(s => s.performance[week] > 0).length;
  return [
    h('section.controls', null, sectionPicker(course),
      h('div.row.week', null, weekPicker(week,
        w => `Week ${w}${r.isPerformanceLocked(w) ? ' 🔒' : r.performanceCount(w) ? ' (marked)' : ''}`, w => {
          place.week = w;
          show();
        })),
      r.students.length > 0 && [
        row(!locked && blank > 0 && chip(marked ? 'Give the rest 0' : 'Save marks', () => edit(x => x.markRestZero(week)), { on: true, color: 'good' }),
          !locked && marked > 0 && chip('Clear this week', async () => {
            if (await ask(`Clear the marks of Week ${week}?`, 'This week will not count in the total. Attendance is not changed.', 'Clear',
              { danger: true })) edit(x => x.clearPerformance(week));
          }),
          chip('Report', () => choose('Performance report', [['PDF report', () => make('performancePdf', course, section)],
            ['Excel file', () => make('performanceExcel', course, section)], ['Word report', () => make('performanceWord', course, section)]]),
          { disabled: !r.markedWeeks.length })),
        !locked && chip('Save and lock performance', async () => {
          const now = marked ? `${counted(marked, 'student')} marked${blank ? `, ${blank} not marked` : ''}` : `All ${blank} students have 0`;
          if (await ask('Save and lock performance?', `Section ${section}, Week ${week}\n${now}\n\nThe performance marks cannot be edited after `
            + 'they are submitted. Please check them first.', 'Save and lock')) edit(x => x.lockPerformance(week));
        }, { on: true })]),
    h('p.status', { role: 'status' }, `Section ${section}, Week ${week}: ` + (marked ? `${above} above 0${blank ? `, ${blank} not marked` : ''} `
      + (locked ? '(saved and locked, cannot be edited)' : '(saved)') : 'not saved yet. Everyone has 0 unless you give another mark.')),
    studentList(r, s => h('div.student.wide', null,
      recordButton(course, s, s.performanceWeeks > 0 && h('small', null, `Total ${s.performanceTotal} / ${s.performanceOutOf}`)),
      h('div.marks', null, range(0, MAX_MARK).map(m => chip(String(m), () => edit(x => x.takePerformance(s.id, week, m)), {
        on: (marked ? s.performance[week] : 0) === m, color: 'good', disabled: locked, choice: true, label: `${s.name}, mark ${m}` }))))),
  ];
}

// ---- Students

function studentsTab(course, r) {
  return [
    h('section.controls', null, sectionPicker(course),
      row(chip('Upload Excel', () => upload(course, place.section)), chip('Add student', () => studentForm(null))),
      hasReport(r) && chip('Report of all students (PDF)', () => make('students', course, place.section))),
    h('p.status', null, `Section ${place.section}: ${counted(r.students.length, 'student')}. Tap one to edit or remove.`),
    studentList(r, s => h('div.student', null, h('button.names', { type: 'button', onclick: () => studentForm(s) }, names(s)))),
  ];
}

function studentForm(s) {
  const name = field('Name', s?.name ?? '', { autocapitalize: 'words' });
  const enrolment = field('Enrolment No', s?.enrolment ?? '', { autocapitalize: 'characters' }, 'No enrolment number yet? Type the roll number here too.');
  const roll = field('Roll No (optional)', s?.roll ?? '', { autocapitalize: 'characters' });
  const d = form(s ? 'Edit student' : 'Add student', [name.row, enrolment.row, roll.row, s && h('button.choice.danger', { type: 'button',
    onclick: async () => {
      if (!await ask(`Remove ${s.name}?`, 'All attendance and performance marks of this student are removed too, also the locked ones.',
        'Remove', { danger: true })) return;
      d.close();
      edit(r => r.remove(s.id));
    } }, 'Remove student')], () => {
    const v = [name, enrolment, roll].map(f => f.input.value);
    edit(r => s ? r.edit(s.id, ...v) : r.add(...v));
  });
}

function upload(course, section) {
  pickFile('.xlsx,.xls,.csv,.txt,.tsv,text/csv,text/plain,application/vnd.ms-excel,'
    + 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', async file => {
    try {
      if (file.size > 5_000_000) throw new UserError('This file is too large for a class list.');
      const bytes = await file.arrayBuffer().catch(() => {
        throw new UserError('The file could not be opened. Copy it to this phone and try again.');
      });
      await offer(await readList(new Uint8Array(bytes)), course, section);
    } catch (error) {
      if (!(error instanceof UserError)) throw error;
      tell('List not imported', error.message);
    }
  });
}

/** Shows what was found before anything is added. */
async function offer({ rows, problems, notes }, course, section) {
  const lines = rows.slice(0, 3).map(r => `${r.name || '(no name)'}\n${r.enrolment}${r.roll && r.roll !== r.enrolment ? SEPARATOR + r.roll : ''}\n`);
  if (rows.length > 3) lines.push(`and ${rows.length - 3} more\n`);
  if (notes.length) lines.push('Please complete later in the Students tab:', ...notes.slice(0, 5), '');
  if (problems.length) lines.push(`Rows that will be skipped: ${problems.length}`, ...problems.slice(0, 5));
  const text = lines.join('\n').trim();
  if (!rows.length) {
    await tell('No students found', `The file needs the columns Student Name and Enrolment No (Roll No is optional).\n\n${text}`);
    return;
  }
  if (!await ask(`Import ${counted(rows.length, 'student')} into Section ${section}?`, text, 'Import')) return;
  const added = data.changeRegister(course.id, section, r => r.merge(rows));
  show();
  tell('List imported', `${added} added, ${rows.length - added} already in the list.`);
}

// ---- Summary

const hasReport = r => r.takenClasses.length > 0 || r.markedWeeks.length > 0;

function summaryTab(course, r) {
  const { limit } = store.settings, { perWeek } = course.info, { section } = place, none = !hasReport(r);
  const view = (text, byClass) => chip(text, () => {
    place.byClass = byClass;
    show();
  }, { on: place.byClass === byClass, choice: true });
  const share = (text, low) => h(`span.percent${low ? '.low' : ''}`, null, text || '–', low && h('small', null, 'Low'));
  return [
    h('section.controls', null, sectionPicker(course),
      row(chip('Excel file', () => make('excel', course, section), { disabled: !course.usedSections.length }),
        chip('PDF report', () => make('pdf', course, section), { disabled: none }),
        chip('Word report', () => make('word', course, section), { disabled: none })),
      chip('Send Report', () => store.settings.email ? sendForm(course, section) : editEmail(() => sendForm(course, section)),
        { on: true, color: 'good', disabled: none }),
      h('div.segments', { role: 'group', 'aria-label': 'Show' }, view('By student', false), view('By class', true))),
    ...place.byClass ? [
      h('p.status', null, 'Tap a class to see or change its marks.'),
      h('div.list', null, range(0, CLASSES - 1).filter(i => classOf(i) <= perWeek).map(i => {
        const taken = r.isTaken(i), present = r.count('P', i), absent = r.count('A', i);
        return h('button.student', { type: 'button', onclick: () => {
          Object.assign(place, { tab: 'attendance', index: i });
          show();
          scrollTo(0, 0);
        } }, h('span.names', null, h('strong', null, className(i, perWeek) + (taken && r.dates[i] ? SEPARATOR + longDay(r.dates[i]) : '')),
          h('small', null, taken ? `${present} present, ${absent} absent` : 'Not taken yet')),
        share(taken ? percent(100 * present / (present + absent)) : '', false));
      }))] : [
      h('p.status', null, `Section ${section}: ${r.takenClasses.length} of ${WEEKS * perWeek} classes taken, `
        + `${counted(r.students.filter(s => s.isBelow(limit)).length, 'student')} below ${limit}%. Tap a student to see every class. `,
      h('button.link', { type: 'button', onclick: () => textForm('Low attendance limit', String(limit),
        'Percent, 0 to 100. Students below it are shown in red.', data.setLimit, { inputMode: 'numeric' }) }, 'Change limit')),
      studentList(r, s => h('div.student', null, recordButton(course, s,
        h('small', null, s.marked ? `Present ${s.present} of ${s.marked} classes` : 'No classes marked yet'),
        s.performanceWeeks > 0 && h('small', null, `Performance ${s.performanceTotal} of ${s.performanceOutOf}`)),
      share(s.percentText, s.isBelow(limit))))],
  ];
}

// ---- Setup

function setupTab(course) {
  const { info } = course, value = (name, v) => [h('dt', null, name), h(v ? 'dd' : 'dd.quiet', null, v || 'Not entered')];
  return [
    h('h2.group', null, 'Course'),
    h('section.card', null, h('dl.facts', null, value('Course title', info.title), value('Course code', info.code),
      value('Classes Per Week', String(info.perWeek)), value('Semester', info.semester), value('Batch', info.batch), value('Level', info.level),
      value('Department', info.department)), chip('Edit course', () => courseForm(course))),
    h('h2.group', null, 'Sections'),
    h('section.card', null, SECTIONS.map(s => {
      const r = course.register(s), n = r.students.length;
      return h('div.section', null, h('div', null, h('strong', null, `Section ${s}`), h('small', null, n ? counted(n, 'student') : 'No students'),
        n > 0 && h('small', null, `${r.takenClasses.length} classes taken`)),
      n > 0 && chip('Remove', async () => {
        if (!await ask(`Remove the list of Section ${s}?`, 'Its students and all their attendance and performance marks are deleted. '
          + 'This cannot be undone.', 'Remove', { danger: true })) return;
        data.removeList(course.id, s);
        openSection(data.courseBy(course.id), place.section);
        show();
      }, { label: `Remove list of Section ${s}` }),
      chip('Upload Excel', () => upload(course, s), { label: `Upload Excel list for Section ${s}` }));
    }),
    chip('Download template', () => deliver('Class list template', makeFile('Class list template.xlsx', templateWorkbook()))),
    h('p.quiet', null, 'Upload the Excel class list of each section you teach. No list yet? Download the template and fill it in.')),
    h('h2.group', null, 'Reports'),
    h('section.card', null, h('dl.facts', null, value('Your email', store.settings.email)),
      chip(store.settings.email ? 'Edit email' : 'Enter email', () => editEmail())),
    h('button.choice.danger', { type: 'button', onclick: () => askDelete(course) }, 'Delete this course'),
  ];
}

// ---- Reports

const REPORTS = { excel: ['Excel file', 'xlsx'], pdf: ['Report', 'pdf'], word: ['Report', 'docx'], students: ['Student reports', 'pdf'],
  performancePdf: ['Performance', 'pdf'], performanceWord: ['Performance', 'docx'], performanceExcel: ['Performance', 'xlsx'] };

/**
 * @param student only this one, for the report of all students
 * @returns { file, report }; the report can be shown page by page
 */
async function build(kind, course, section, student) {
  const { teacher, university, limit } = store.settings, { logo } = store, register = course.register(section), day = today();
  if (kind === 'excel') return { file: makeFile(`${course.fileName}.xlsx`, courseWorkbook(course, teacher)) };
  const [title, ending] = REPORTS[kind];
  const name = `${course.fileName}, Section ${section}, ${student ? `Student report ${cleanName(student.roll || student.enrolment)}` : title}, `
    + `${longDay(day)}.${ending}`;
  if (kind === 'performanceExcel') return { file: makeFile(name, performanceWorkbook(course, section, teacher)) };
  const o = { register, perWeek: course.info.perWeek, limit, today: day, university, teacher, logo, course: course.about,
    section: `Section ${section}`, withAttendance: kind === 'pdf' || kind === 'word' };
  const report = kind === 'students' ? new StudentReport({ ...o, students: student ? [student] : register.students }) : new SectionReport(o);
  if (ending === 'pdf') return { file: makeFile(name, await report.pdf(name.slice(0, -4))), report };
  return { file: makeFile(name, wordReport({ ...o, attendanceCharts: await report.chartPicture(true),
    performanceCharts: await report.chartPicture(false) }, register)) };
}

let busy = false;
/** Runs one piece of work at a time and tells the teacher if it fails. */
async function working(work) {
  if (busy) return;
  busy = true;
  document.body.classList.add('busy');
  await new Promise(done => setTimeout(done, 30)); // lets the message appear
  try {
    await work();
  } catch (error) {
    console.error(error);
    tell('Report not made', 'Something went wrong while making the file. Your marks are safe. Please try again.');
  } finally {
    busy = false;
    document.body.classList.remove('busy');
  }
}

const make = (kind, course, section, student) => working(async () => {
  const { file, report } = await build(kind, course, section, student);
  deliver(report ? 'PDF report' : file.name.endsWith('docx') ? 'Word report' : 'Excel file', file, report);
});

/** Shows a finished file. Sharing needs its own tap, so it cannot start by itself. */
function deliver(title, file, report) {
  const shareable = canShare([file]);
  const buttons = [h('button', { type: 'button', onclick: () => d.close() }, 'Done')];
  if (!isApple || !shareable) buttons.push(h(`button${isApple || !shareable ? '.main' : ''}`, { type: 'button', onclick: () => download(file) }, 'Download'));
  if (shareable) buttons.push(h('button.main', { type: 'button', onclick: () => share([file], title) }, isApple ? 'Share or save' : 'Share'));
  const d = sheet(title, [h('p.quiet', null, file.name), report ? preview(report) : h('p', null, 'The file is ready.'),
    isApple && shareable && h('p.quiet', null, 'Tap "Share or save", then choose Save to Files, Mail, Print or another app.')], buttons);
}

/** One page at a time, because the iPhone has little memory for pictures. */
function preview(report) {
  let page = 0;
  const canvas = h('canvas', { role: 'img' }), frame = h('div.page', null, canvas), number = h('span');
  const turn = step => {
    page += step;
    report.show(page, canvas, 1800 / Math.max(report.width, report.height));
    canvas.setAttribute('aria-label', `Page ${page + 1} of the report`);
    number.textContent = `Page ${page + 1} of ${report.pages}`;
    back.disabled = page === 0;
    next.disabled = page === report.pages - 1;
  };
  const back = chip('‹', () => turn(-1), { label: 'Previous page' }), next = chip('›', () => turn(1), { label: 'Next page' });
  const zoom = chip('Larger', () => { zoom.textContent = frame.classList.toggle('large') ? 'Smaller' : 'Larger'; });
  turn(0);
  return h('div.preview', null, h('div.row', null, back, number, next, zoom), frame);
}

/** The files for the email; what was unticked stays so until the app is closed. */
const chosen = { pdf: true, word: true, excel: true, students: false };

function sendForm(course, section) {
  const tick = (kind, text) => h('label.tick', null, h('input', { type: 'checkbox', checked: chosen[kind],
    onchange: event => { chosen[kind] = event.target.checked; } }), text);
  form('Send Report', [h('p', null, `Section ${section}, to ${store.settings.email}`), tick('pdf', 'PDF report with charts'), tick('word', 'Word report'),
    tick('excel', 'Excel file of the course'), tick('students', 'Report of each student (PDF)')], () => {
    const kinds = Object.keys(chosen).filter(k => chosen[k]);
    if (!kinds.length) throw new UserError('Choose at least one file.');
    working(async () => {
      const files = [];
      for (const kind of kinds) files.push((await build(kind, course, section)).file);
      sendFiles(files, `${course.name}, Section ${section}: report of ${longDay(today())}`);
    });
  }, { button: 'Continue', small: true });
}

function sendFiles(files, subject) {
  const { email } = store.settings, shareable = canShare(files);
  const copy = chip('Copy email address', async () => {
    try {
      await navigator.clipboard.writeText(email);
      copy.textContent = 'Address copied ✓';
    } catch {
      copy.textContent = 'Not copied, please type it';
    }
  });
  const d = sheet('Send Report', [h('p', null, h('strong', null, email)), copy,
    h('ol', null, shareable ? ['Tap "Copy email address".', 'Tap "Share" and choose Mail, Gmail or another email app.', 'Paste the address into "To" and send.']
      .map(t => h('li', null, t)) : ['Tap "Download" to save the files.', 'Write an email to this address, attach the files and send it.'].map(t => h('li', null, t))),
    h('ul.files', null, files.map(f => h('li', null, f.name)))],
  [h('button', { type: 'button', onclick: () => d.close() }, 'Done'),
    h('button.main', { type: 'button', onclick: () => shareable ? share(files, subject) : files.forEach(download) }, shareable ? 'Share' : 'Download')]);
}

// ---- Start

async function start() {
  const problem = (title, text) => main.replaceChildren(h('section.card', null, h('h2', null, title), h('p', null, text)));
  if (!('DecompressionStream' in window) || !HTMLDialogElement.prototype.showModal || ![].toReversed) {
    problem('Please update your iPhone', 'AMS needs iOS 16.4 or newer. Open Settings > General > Software Update.');
    return;
  }
  let damaged;
  try {
    damaged = await data.open('ams', {
      notSaved: () => tell('Not saved', 'The last change could not be saved. Check that the phone has free storage, then make the change again.'),
      changed: show,
    });
  } catch {
    problem('AMS cannot save on this device', 'The browser does not allow it to keep data. Turn off Private Browsing and open AMS again.');
    return;
  }
  addEventListener('hashchange', () => {
    closeAll();
    show();
    scrollTo(0, 0);
  });
  show();
  if (damaged.length) tell('Some data could not be read', `Not deleted, but not shown: ${damaged.join(', ')}.`);
}

/** Keeps the app on the phone, so that it opens without internet. */
async function keepOffline() {
  if (!('serviceWorker' in navigator)) return;
  const registration = await navigator.serviceWorker.register('sw.js');
  const offer = () => {
    if (!registration.waiting || !navigator.serviceWorker.controller || document.querySelector('.update')) return;
    document.body.append(h('div.update', { role: 'status' }, 'A new version of AMS is ready.', chip('Update', () => {
      navigator.serviceWorker.addEventListener('controllerchange', () => location.reload());
      registration.waiting.postMessage('update');
    }, { on: true })));
  };
  offer();
  registration.addEventListener('updatefound', () => registration.installing?.addEventListener('statechange', offer));
}

start();
keepOffline().catch(() => {}); // the app still works while there is internet
