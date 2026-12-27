// All courses, marks, settings and pictures. Every change is saved at once in this browser's own storage on this device.
import { Course, Register, UserError, checkEmail, checkInfo, tidy } from './model.js';
import { pictureBytes } from './reports.js';

const DEFAULTS = { teacher: '', email: '', university: '', limit: 75, openSection: {} };

export const store = {
  /** In the order they were added. */
  courses: [],
  settings: { ...DEFAULTS },
  /** Each is null or { png or jpeg bytes, width, height, image, url }. */
  photo: null,
  logo: null,
};

let db;
/** Called when a change could not be saved, and when another window of the app changed something. */
let notSaved = () => {}, changed = () => {};
const windows = 'BroadcastChannel' in globalThis ? new BroadcastChannel('ams') : null;

const done = request => new Promise((ok, fail) => {
  request.onsuccess = () => ok(request.result);
  request.onerror = () => fail(request.error);
});

export async function open(name, handlers) {
  ({ notSaved, changed } = handlers);
  const request = indexedDB.open(name, 1);
  request.onupgradeneeded = () => request.result.createObjectStore('data');
  db = await done(request);
  const damaged = await load();
  if (windows) windows.onmessage = async () => {
    await load();
    changed();
  };
  return damaged;
}

/** Returns the names of what could not be read; it stays in the storage. */
async function load() {
  const data = db.transaction('data').objectStore('data');
  const [keys, values] = await Promise.all([done(data.getAllKeys()), done(data.getAll())]);
  const saved = new Map(keys.map((k, i) => [k, values[i]])), damaged = [], courses = [];
  for (const [k, value] of saved) {
    if (!k.startsWith('course-')) continue;
    try {
      courses.push(Course.from(value));
    } catch {
      damaged.push(k);
    }
  }
  store.courses = courses.sort((a, b) => a.id - b.id);
  store.settings = { ...DEFAULTS, ...saved.get('settings') };
  for (const which of ['photo', 'logo']) {
    try {
      const bytes = saved.get(which);
      if (store[which]) URL.revokeObjectURL(store[which].url);
      store[which] = bytes ? await decode(bytes) : null;
    } catch {
      store[which] = null;
      damaged.push(which);
    }
  }
  return damaged;
}

/** @param value undefined deletes it */
async function save(key, value) {
  try {
    const t = db.transaction('data', 'readwrite');
    const finished = new Promise((ok, fail) => {
      t.oncomplete = ok;
      t.onabort = t.onerror = () => fail(t.error);
    });
    const data = t.objectStore('data');
    if (value === undefined) data.delete(key);
    else data.put(value, key);
    await finished;
    windows?.postMessage(key);
    navigator.storage?.persist?.().catch(() => {}); // asks the browser not to clear it when space is short
    return true;
  } catch {
    notSaved();
    return false;
  }
}

const plain = value => JSON.parse(JSON.stringify(value));

// ---- Courses

export const courseBy = id => store.courses.find(c => c.id === id);

function check(info, exceptId) {
  const checked = checkInfo(info);
  if (store.courses.some(c => c.id !== exceptId && c.isSame(checked))) {
    throw new UserError('This course is already in your list. Change the semester, batch, level or department.');
  }
  return checked;
}

export function addCourse(info) {
  const course = new Course(Math.max(0, ...store.courses.map(c => c.id)) + 1, check(info));
  store.courses.push(course);
  save(`course-${course.id}`, plain(course));
  return course.id;
}

export function editCourse(id, info) {
  const checked = check(info, id), problem = courseBy(id).problemWith(checked.perWeek);
  if (problem) throw new UserError(problem);
  changeCourse(id, c => { c.info = checked; });
}

/** Works on a copy, so nothing changes if the edit fails. */
function changeCourse(id, edit) {
  const at = store.courses.findIndex(c => c.id === id);
  if (at < 0) return undefined;
  const copy = Course.from(plain(store.courses[at]));
  const result = edit(copy);
  store.courses[at] = copy;
  save(`course-${id}`, plain(copy));
  return result;
}

export const changeRegister = (id, section, edit) => changeCourse(id, c => edit(c.registers[section] ??= new Register()));
export const removeList = (id, section) => changeCourse(id, c => { delete c.registers[section]; });

export async function deleteCourse(id) {
  if (!await save(`course-${id}`, undefined)) return;
  store.courses = store.courses.filter(c => c.id !== id);
  const { [id]: _, ...openSection } = store.settings.openSection;
  set({ openSection });
}

// ---- Settings and pictures

export function set(change) {
  store.settings = { ...store.settings, ...change };
  save('settings', plain(store.settings));
}
export const setTeacher = name => set({ teacher: tidy(name) });
export const setEmail = address => set({ email: checkEmail(address) });
export const setUniversity = name => set({ university: tidy(name) });
export const setOpenSection = (id, section) => set({ openSection: { ...store.settings.openSection, [id]: section } });

export function setLimit(text) {
  if (!/^\d{1,3}$/.test(tidy(text)) || Number(text) > 100) throw new UserError('Enter a number from 0 to 100.');
  set({ limit: Number(text) });
}

/**
 * @param which 'photo' or 'logo'
 * @param file a picture file, or null to remove it
 */
export async function setPicture(which, file) {
  let next = null, bytes;
  if (file) {
    const url = URL.createObjectURL(file);
    try {
      const canvas = draw(await imageOf(url), which === 'logo' ? 512 : 640);
      bytes = await pictureBytes(canvas, which === 'logo' ? 'image/png' : 'image/jpeg'); // PNG keeps a clear background
      next = await decode(bytes);
    } catch {
      throw new UserError('This picture could not be read. Please choose another one.');
    } finally {
      URL.revokeObjectURL(url);
    }
  }
  if (store[which]) URL.revokeObjectURL(store[which].url);
  store[which] = next;
  await save(which, bytes);
}

/** The PDF file needs the logo as a JPEG on white. */
async function decode(bytes) {
  const url = URL.createObjectURL(new Blob([bytes], { type: bytes[0] === 0x89 ? 'image/png' : 'image/jpeg' }));
  const image = await imageOf(url);
  return { image, url, png: bytes, jpeg: await pictureBytes(draw(image, 512, '#fff'), 'image/jpeg'),
    ...sizeWithin(image, 512) };
}

async function imageOf(url) {
  const image = new Image();
  image.src = url;
  await image.decode();
  return image;
}

function sizeWithin(image, side) {
  const factor = Math.min(1, side / Math.max(image.naturalWidth, image.naturalHeight, 1));
  return { width: Math.max(1, Math.round(image.naturalWidth * factor)), height: Math.max(1, Math.round(image.naturalHeight * factor)) };
}

function draw(image, side, background) {
  const canvas = document.createElement('canvas'), c = canvas.getContext('2d');
  const { width, height } = Object.assign(canvas, sizeWithin(image, side));
  if (background) {
    c.fillStyle = background;
    c.fillRect(0, 0, width, height);
  }
  c.drawImage(image, 0, 0, width, height);
  return canvas;
}
