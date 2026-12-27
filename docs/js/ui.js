// Small tools for the screens: elements, questions, forms and files.
import { UserError } from './model.js';

/** These have another meaning, or none, as a property. */
const ATTRIBUTES = ['list', 'autocorrect', 'spellcheck'];

/**
 * Makes an element: h('button.chip', { onclick: f }, 'Save').
 * Texts are never read as HTML, so a name in a class list cannot do any harm.
 */
export function h(kind, facts, ...children) {
  const [tag, ...classes] = kind.split('.');
  const e = document.createElement(tag);
  if (classes.length) e.className = classes.join(' ');
  for (const [k, v] of Object.entries(facts ?? {})) {
    if (v == null || v === false) continue;
    if (k in e && !ATTRIBUTES.includes(k)) e[k] = v;
    else e.setAttribute(k, v === true ? '' : v);
  }
  e.append(...children.flat(3).filter(c => c != null && c !== false));
  return e;
}

/** A rounded button; the chosen one is filled. */
export const chip = (text, onclick, { on = false, color = '', label, disabled = false, choice = false } = {}) =>
  h(`button.chip${on ? '.on' : ''}${color && '.' + color}`, { type: 'button', onclick, disabled, 'aria-label': label,
    'aria-pressed': choice ? String(on) : null }, text);

const ICONS = {
  attendance: '<rect x="4" y="4" width="16" height="16" rx="3"/><path d="m8 12 3 3 5-6"/>',
  performance: '<path d="m12 3.5 2.6 5.4 5.9.8-4.3 4.1 1 5.9-5.2-2.8-5.2 2.8 1-5.9L3.500 9.700l5.900-.8z"/>',
  students: '<circle cx="9" cy="8" r="3.500"/><path d="M2.500 20c0-4 3-6 6.500-6s6.500 2 6.500 6M16 4.700a3.500 3.500 0 0 1 0 6.600M18 14.500c2.200.8 3.500 2.700 3.500 5.500"/>',
  summary: '<path d="M5 20v-8M12 20V4M19 20v-5"/>',
  setup: '<path d="M4 7h9M19 7h1M4 17h1M11 17h9"/><circle cx="16" cy="7" r="2.500"/><circle cx="8" cy="17" r="2.500"/>',
  trash: '<path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13M10 11v5M14 11v5"/>',
  person: '<circle cx="12" cy="8" r="4"/><path d="M4 21c0-5 4-7 8-7s8 2 8 7"/>',
};
export function icon(name) {
  const e = h('span.icon', { 'aria-hidden': 'true' });
  e.innerHTML = `<svg viewBox="0 0 24 24">${ICONS[name]}</svg>`;
  return e;
}

// ---- Dialogs

/** @returns the dialog; it is removed when it closes */
export function sheet(title, content, buttons, { small = false } = {}) {
  const d = h(`dialog.sheet${small ? '.small' : ''}`, { 'aria-label': title }, h('h2', null, title), h('div.body', null, content),
    h('div.buttons', null, buttons));
  d.addEventListener('close', () => d.remove());
  document.body.append(d);
  d.showModal();
  d.querySelector('.body').scrollTop = 0;
  return d;
}

export const closeAll = () => document.querySelectorAll('dialog').forEach(d => d.close());

/** @param text a new line starts a new paragraph line */
export function tell(title, text) {
  const d = sheet(title, h('p.lines', null, text), h('button.main', { type: 'button', onclick: () => d.close() }, 'OK'), { small: true });
  return new Promise(done => d.addEventListener('close', done));
}

/** Asks before something important; true if the teacher agrees. */
export function ask(title, text, action, { danger = false } = {}) {
  return new Promise(done => {
    let yes = false;
    const d = sheet(title, h('p.lines', null, text), [h('button', { type: 'button', onclick: () => d.close() }, 'Cancel'),
      h(`button.main${danger ? '.bad' : ''}`, { type: 'button', onclick: () => {
        yes = true;
        d.close();
      } }, action)], { small: true });
    d.addEventListener('close', () => done(yes));
  });
}

/** Buttons under each other: [text, action, disabled]. */
export function choose(title, choices) {
  const d = sheet(title, choices.map(([text, action, disabled = false]) => h('button.choice', { type: 'button', disabled, onclick: () => {
    d.close();
    action();
  } }, text)), h('button', { type: 'button', onclick: () => d.close() }, 'Cancel'), { small: true });
}

/** A form that stays open and tells what is wrong. `save` may throw a UserError. */
export function form(title, content, save, { button = 'Save', small = false } = {}) {
  const mistake = h('p.mistake', { role: 'alert', hidden: true });
  const f = h('form', { id: 'form', noValidate: true, onsubmit: event => {
    event.preventDefault();
    try {
      save();
      d.close();
    } catch (error) {
      if (!(error instanceof UserError)) throw error;
      mistake.textContent = error.message;
      mistake.hidden = false;
      mistake.scrollIntoView({ block: 'nearest' });
    }
  } }, mistake, content);
  const d = sheet(title, f, [h('button', { type: 'button', onclick: () => d.close() }, 'Cancel'),
    h('button.main', { type: 'button', onclick: () => f.requestSubmit() }, button)], { small });
  return d;
}

/** A line to type in, with its name above and an explanation below. */
export function field(name, value, facts = {}, note) {
  const input = h('input', { type: 'text', value, autocomplete: 'off', 'autocorrect': 'off', spellcheck: 'false', ...facts });
  return { input, row: h('label.field', null, h('span', null, name), input, note && h('small', null, note)) };
}

/** Buttons of which one is chosen; `picked.value` is the choice. */
export function pick(name, values, value) {
  const picked = { value };
  const row = h('div.segments', { role: 'group', 'aria-label': name });
  const fill = () => row.replaceChildren(...values.map(v => chip(String(v), () => {
    picked.value = v;
    fill();
  }, { on: v === picked.value, choice: true })));
  fill();
  picked.row = h('div.field', null, h('span', null, name), row);
  return picked;
}

// ---- Files

/** Lets the teacher choose a file; must be called directly from a tap. */
export function pickFile(accept, use) {
  document.getElementById('picker')?.remove();
  const input = h('input', { type: 'file', id: 'picker', accept, hidden: true, onchange: () => {
    if (input.files[0]) use(input.files[0]);
    input.remove();
  } });
  document.body.append(input); // the iPhone may forget one that is not on the page
  input.click();
}

export const isApple = /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
export const isInstalled = navigator.standalone === true || matchMedia('(display-mode: standalone)').matches;

const TYPES = { pdf: 'application/pdf', xlsx: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  docx: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document' };
export const makeFile = (name, bytes) => new File([bytes], name, { type: TYPES[name.split('.').at(-1)] });

export const canShare = files => Boolean(navigator.canShare?.({ files }));

export async function share(files, title) {
  try {
    await navigator.share({ files, title });
  } catch (error) {
    if (error.name !== 'AbortError') tell('Not shared', 'The files could not be shared. Please try again.');
  }
}

export function download(file) {
  const url = URL.createObjectURL(file);
  h('a', { href: url, download: file.name }).click();
  setTimeout(() => URL.revokeObjectURL(url), 60_000);
}
