// Students, marks and courses. The rules are the same as in the Android and iPhone apps.

/** A mistake that is shown to the teacher as it is. */
export class UserError extends Error {}

export const WEEKS = 16;
export const MAX_PER_WEEK = 6;
export const CLASSES = WEEKS * MAX_PER_WEEK;
export const MAX_MARK = 5;
export const SECTIONS = ['A', 'B', 'C', 'D', 'E', 'F'];
export const TERMS = ['Spring', 'Summer', 'Fall', 'Winter'];
export const LEVELS = ['Bachelors', 'Masters', 'PhD'];
export const SEPARATOR = '  ·  ';

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

export const range = (from, to) => Array.from({ length: Math.max(0, to - from + 1) }, (_, i) => from + i);
export const tidy = s => String(s ?? '').trim();
const key = number => tidy(number).toUpperCase();

// ---- Days are kept as "2027-01-05", so that travelling to another time zone never changes them.

export function today(d = new Date()) {
  const two = n => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())}`;
}
/** For example "5 Jan". */
export function shortDay(day) {
  const [, m, d] = day.split('-').map(Number);
  return `${d} ${MONTHS[m - 1]}`;
}
/** For example "5 Jan 2027". */
export const longDay = day => `${shortDay(day)} ${day.slice(0, 4)}`;

// ---- Figures

/** One decimal at most; "-" for null. */
export function figure(v) {
  return v == null ? '-' : v.toFixed(1).replace(/\.0$/, '');
}
export const percent = v => v == null ? '-' : figure(v) + '%';

// ---- Classes. An index counts all classes of the semester, with room for 6 in each week.

export const indexOf = (week, classNo) => (week - 1) * MAX_PER_WEEK + classNo - 1;
export const weekOf = index => Math.floor(index / MAX_PER_WEEK) + 1;
export const classOf = index => index % MAX_PER_WEEK + 1;
export const className = (index, perWeek) => `Week ${weekOf(index)}` + (perWeek === 1 ? '' : `, Class ${classOf(index)}`);
/** For example "W3 C2", or "W3" with one class a week. */
export const shortClass = (index, perWeek) => `W${weekOf(index)}` + (perWeek === 1 ? '' : ` C${classOf(index)}`);

// ---- One student

export class Student {
  constructor(name, enrolment, roll) {
    this.id = crypto.randomUUID();
    this.name = tidy(name);
    /** The enrolment number, or the roll number if there is none yet. */
    this.enrolment = tidy(enrolment);
    this.roll = tidy(roll);
    /** "P" or "A" by class index; a missing entry is not marked and does not count. */
    this.marks = {};
    /** 0 to 5 by week. */
    this.performance = {};
  }
  get hasEnrolment() { return this.enrolment !== this.roll; }
  get numbers() { return !this.roll || !this.hasEnrolment ? this.enrolment : this.roll + SEPARATOR + this.enrolment; }
  get marked() { return Object.keys(this.marks).length; }
  get present() { return Object.values(this.marks).filter(m => m === 'P').length; }
  get absent() { return this.marked - this.present; }
  get percentText() { return this.marked ? percent(100 * this.present / this.marked) : ''; }
  isBelow(limit) { return this.marked > 0 && this.present * 100 < limit * this.marked; }
  get performanceWeeks() { return Object.keys(this.performance).length; }
  get performanceTotal() { return Object.values(this.performance).reduce((a, b) => a + b, 0); }
  get performanceOutOf() { return this.performanceWeeks * MAX_MARK; }
  get performanceAverage() { return this.performanceWeeks ? (this.performanceTotal / this.performanceWeeks).toFixed(1) : ''; }
  /** Every word must be in the name or one of the numbers. */
  matches(query) {
    const all = `${this.name}\n${this.enrolment}\n${this.roll}`.toLowerCase();
    return query.toLowerCase().split(/\s+/).every(word => all.includes(word));
  }
}

/** The students of one section and their marks. Locked classes and weeks ignore every change. */
export class Register {
  constructor() {
    this.students = [];
    this.dates = {};
    this.locked = [];
    this.lockedWeeks = [];
  }

  /** From saved data. */
  static from(data) {
    const r = Object.assign(new Register(), data);
    r.students = r.students.map(s => Object.assign(Object.create(Student.prototype), s));
    return r;
  }

  // Students

  find(number) { return this.students.find(s => key(s.enrolment) === key(number)); }
  student(id) { return this.students.find(s => s.id === id); }

  check(name, enrolment, exceptId) {
    if (!tidy(name)) throw new UserError("Enter the student's name.");
    if (!tidy(enrolment)) throw new UserError('Enter the enrolment number, or the roll number again.');
    const other = this.find(enrolment);
    if (other && other.id !== exceptId) throw new UserError(`This enrolment number already belongs to ${other.name}.`);
  }

  add(name, enrolment, roll) {
    this.check(name, enrolment);
    this.students.push(new Student(name, enrolment, roll));
  }

  edit(id, name, enrolment, roll) {
    this.check(name, enrolment, id);
    const s = this.student(id);
    if (s) Object.assign(s, { name: tidy(name), enrolment: tidy(enrolment), roll: tidy(roll) });
  }

  remove(id) { this.students = this.students.filter(s => s.id !== id); }

  /** Adds uploaded students. A known student gets the new details and keeps all marks. Returns how many were new. */
  merge(rows) {
    let added = 0;
    for (const row of rows) {
      const roll = key(row.roll);
      // The same roll number, where the list or the app has no enrolment number for the student yet.
      const known = this.find(row.enrolment) ?? (roll ? this.students.find(s =>
        key(s.roll) === roll && (key(s.enrolment) === roll || key(row.enrolment) === roll)) : undefined);
      if (known) {
        const real = key(row.enrolment) !== roll;
        this.edit(known.id, row.name || known.name, real ? row.enrolment : known.enrolment, row.roll || known.roll);
      } else {
        this.add(row.name || `Name missing (${row.enrolment})`, row.enrolment, row.roll);
        added++;
      }
    }
    return added;
  }

  // Attendance

  isTaken(i) { return this.students.some(s => s.marks[i]); }
  isLocked(i) { return this.locked.includes(i) && this.isTaken(i); }
  get takenClasses() { return range(0, CLASSES - 1).filter(i => this.isTaken(i)); }
  /** @param mark "P", "A", or undefined for students without a mark */
  count(mark, i) { return this.students.filter(s => s.marks[i] === mark).length; }

  setDate(i, day) { if (!this.isLocked(i)) this.dates[i] = day; }

  /** Everyone is present by default, so the first mark in a class records the whole class. */
  take(id, i, mark) {
    if (this.isLocked(i)) return;
    if (!this.isTaken(i)) this.markRestPresent(i);
    const s = this.student(id);
    if (s) s.marks[i] = mark;
  }

  markRestPresent(i) {
    if (this.isLocked(i)) return;
    for (const s of this.students) s.marks[i] ??= 'P';
    this.dates[i] ??= today();
  }

  clear(i) {
    if (this.isLocked(i)) return;
    for (const s of this.students) delete s.marks[i];
    delete this.dates[i];
  }

  /** A student without a mark in the other class becomes present. */
  copy(from, to) {
    if (this.isLocked(to)) return;
    for (const s of this.students) s.marks[to] = s.marks[from] ?? 'P';
    this.dates[to] ??= today();
  }

  /** For good: there is no way back in the app. */
  lock(i) {
    if (!this.students.length) return;
    if (!this.isTaken(i)) this.markRestPresent(i);
    this.dates[i] ??= today();
    if (!this.locked.includes(i)) this.locked.push(i);
  }

  /** The class after the last taken one; Class 1 of the next week if this week had as many as the week before. */
  nextClass(perWeek) {
    const last = this.takenClasses.at(-1);
    if (last === undefined) return 0;
    const week = weekOf(last);
    let done = classOf(last) >= perWeek;
    if (week > 1 && !done) {
      const before = range(1, perWeek).filter(c => this.isTaken(indexOf(week - 1, c))).at(-1) ?? 0;
      done = before > 0 && classOf(last) >= before;
    }
    if (!done) return last + 1;
    return week < WEEKS ? indexOf(week + 1, 1) : last;
  }

  // Performance

  performanceCount(week) { return this.students.filter(s => s.performance[week] !== undefined).length; }
  isPerformanceLocked(week) { return this.lockedWeeks.includes(week) && this.performanceCount(week) > 0; }
  get markedWeeks() { return range(1, WEEKS).filter(w => this.performanceCount(w) > 0); }

  /** Everyone starts at 0, so the first mark in a week records the whole week. */
  takePerformance(id, week, mark) {
    if (this.isPerformanceLocked(week) || !Number.isInteger(mark) || mark < 0 || mark > MAX_MARK) return;
    if (!this.performanceCount(week)) this.markRestZero(week);
    const s = this.student(id);
    if (s) s.performance[week] = mark;
  }

  markRestZero(week) {
    if (this.isPerformanceLocked(week)) return;
    for (const s of this.students) s.performance[week] ??= 0;
  }

  clearPerformance(week) {
    if (this.isPerformanceLocked(week)) return;
    for (const s of this.students) delete s.performance[week];
  }

  lockPerformance(week) {
    if (!this.students.length) return;
    if (!this.performanceCount(week)) this.markRestZero(week);
    if (!this.lockedWeeks.includes(week)) this.lockedWeeks.push(week);
  }
}

// ---- Courses

export const emptyInfo = () => ({ code: '', title: '', perWeek: 3, semester: '', batch: '', level: '', department: '' });

export const cleanName = name => name.replace(/[\\/:*?"<>|\p{Cc}]/gu, '-').replace(/^\.+/, '').trim();

/** The details without extra spaces, or an error with a message for the teacher. */
export function checkInfo(info) {
  const i = { ...info, code: tidy(info.code), title: tidy(info.title), semester: tidy(info.semester),
    batch: tidy(info.batch).replace(/\s*[-–/]\s*/g, '-'), department: tidy(info.department) };
  if (!i.code) throw new UserError('Enter the course code.');
  if (!i.title) throw new UserError('Enter the course title.');
  if (i.semester && !/^(Spring|Summer|Fall|Winter) 20\d\d$/.test(i.semester)) {
    throw new UserError('Enter the year of the semester, for example 2027.');
  }
  if (i.batch && !/^\d{4}(-\d{2}(\d{2})?)?$/.test(i.batch)) throw new UserError('Enter the batch as 2022 or 2022-2023.');
  return i;
}

export class Course {
  /** @param id never changes; a later course has a higher number */
  constructor(id, info, registers = {}) {
    this.id = id;
    this.info = info;
    this.registers = registers;
  }

  static from(data) {
    const registers = {};
    for (const [s, r] of Object.entries(data.registers)) registers[s] = Register.from(r);
    return new Course(data.id, { ...emptyInfo(), ...data.info }, registers);
  }

  get name() { return tidy(`${this.info.code} ${this.info.title}`); }
  /** Semester, batch, level and department, as far as they were entered. */
  get details() {
    const i = this.info;
    return [i.semester, i.batch && `Batch ${i.batch}`, i.level, i.department].filter(Boolean);
  }
  get about() { return [this.name, ...this.details].join(SEPARATOR); }
  get usedSections() { return SECTIONS.filter(s => this.register(s).students.length); }

  /** Code, title, semester and batch, without the characters that a file name cannot have. */
  get fileName() {
    const { semester, batch } = this.info;
    const n = cleanName(this.name + (semester && `, ${semester}`) + (batch && `, Batch ${batch}`));
    return n.slice(0, 100).trim() || 'Attendance';
  }

  /** An empty one is not kept until something is added to it. */
  register(section) { return this.registers[section] ?? new Register(); }

  isSame(info) {
    const text = i => [`${i.code} ${i.title}`.toLowerCase(), i.semester, i.batch, i.level, i.department.toLowerCase()].join('\n');
    return text(this.info) === text(info);
  }

  /** Tells why the classes per week cannot become fewer, or null if they can. */
  problemWith(perWeek) {
    for (const s of SECTIONS) {
      const r = this.register(s);
      const i = r.takenClasses.find(c => classOf(c) > perWeek);
      if (i === undefined) continue;
      return `Section ${s} has attendance in Week ${weekOf(i)}, Class ${classOf(i)}. ` + (r.isLocked(i)
        ? `It is locked, so the course needs at least ${classOf(i)} classes per week.` : 'Clear that class first.');
    }
    return null;
  }
}

export function checkEmail(text) {
  const address = tidy(text);
  if (address && !/^[^\s@,;<>"]+@[^\s@,;<>".]+(\.[^\s@,;<>".]+)+$/.test(address)) {
    throw new UserError('Enter a complete email address, for example name@university.edu.');
  }
  return address;
}

// ---- The figures behind the charts. Everything counts only what is recorded.

export const ATTENDANCE_BANDS = ['Below 60%', '60-69%', '70-79%', '80-89%', '90-100%'];
export const PERFORMANCE_BANDS = ['0-0.9', '1-1.9', '2-2.9', '3-3.9', '4-5'];

export function analyse(register, limit) {
  const a = { classes: register.takenClasses, classPercent: [], weeks: register.markedWeeks, weekAverage: [],
    attendance: null, performance: null, inAttendanceBand: [0, 0, 0, 0, 0], inPerformanceBand: [0, 0, 0, 0, 0], low: [], best: [] };
  let present = 0, marked = 0, total = 0, marks = 0;
  for (const i of a.classes) {
    const p = register.count('P', i), n = p + register.count('A', i);
    a.classPercent.push(100 * p / n);
    present += p;
    marked += n;
  }
  if (marked) a.attendance = 100 * present / marked;
  for (const w of a.weeks) {
    const found = register.students.map(s => s.performance[w]).filter(m => m !== undefined);
    const sum = found.reduce((x, y) => x + y, 0);
    a.weekAverage.push(sum / found.length);
    total += sum;
    marks += found.length;
  }
  if (marks) a.performance = total / marks;
  for (const s of register.students) {
    if (s.marked) {
      a.inAttendanceBand[Math.max(0, Math.min(4, Math.floor(s.present * 10 / s.marked) - 5))]++;
      if (s.isBelow(limit)) a.low.push(s);
    }
    if (s.performanceWeeks) {
      a.inPerformanceBand[Math.min(4, Math.floor(s.performanceTotal / s.performanceWeeks))]++;
      if (s.performanceTotal) a.best.push(s);
    }
  }
  // Students with the same value stay in the order of the list.
  a.low.sort((x, y) => x.present / x.marked - y.present / y.marked);
  a.best.sort((x, y) => y.performanceTotal / y.performanceWeeks - x.performanceTotal / x.performanceWeeks);
  return a;
}
