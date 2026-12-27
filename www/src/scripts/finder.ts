// The search on the page with all tools. Without this script the page shows the complete list.
const finder = document.querySelector<HTMLElement>('#finder')!;
const input = finder.querySelector('input')!;
const buttons = [...finder.querySelectorAll<HTMLButtonElement>('[data-console]')];
const status = finder.querySelector<HTMLElement>('[role=status]')!;
const none = finder.querySelector<HTMLElement>('.none')!;

/** Upper case, accents and different forms of a letter make no difference. Some Persian keyboards type the Arabic forms of two letters. */
const plain = (text: string) => text.normalize('NFKD').replace(/[\p{M}\p{Cf}]/gu, '').toLocaleLowerCase(document.documentElement.lang).replace(/ı/g, 'i').replace(/[يى]/g, 'ی').replace(/ك/g, 'ک').replace(/ة/g, 'ه');

/** Words change their endings in most languages, for example "trophy" and "trophies". Names like PARAM.SFO and languages without spaces stay complete. */
function beginningOf(word: string, less: number) {
  if (!/^\p{L}+$/u.test(word) || /[\p{sc=Han}\p{sc=Hiragana}\p{sc=Katakana}\p{sc=Hangul}]/u.test(word)) return word;
  const ending = word.length > 7 ? 3 : word.length > 6 ? 2 : word.length > 4 || (word.length === 4 && /\p{sc=Cyrillic}$/u.test(word)) ? 1 : 0;
  return word.slice(0, Math.max(3, word.length - ending - less));
}

const groups = [...finder.querySelectorAll<HTMLElement>('.group')].map((element) => ({
  element,
  tools: [...element.querySelectorAll<HTMLElement>('li[id]')].map((tool) => ({
    element: tool,
    consoles: tool.dataset['consoles']!.split(' '),
    words: plain(`${tool.textContent} ${tool.dataset['words']}`),
  })),
}));

let chosen = '';

/** Shortens the words until a tool has all of them. */
function search(words: string[]) {
  for (let less = 0; ; less++) {
    const beginnings = words.map((w) => beginningOf(w, less));
    const found = new Set(groups.flatMap((g) => g.tools).filter((t) => (!chosen || t.consoles.includes(chosen)) && beginnings.every((w) => t.words.includes(w))));
    if (found.size > 0 || less === 2) return found;
  }
}

function show() {
  const words = plain(input.value).split(/\s+/).filter(Boolean), found = search(words), count = found.size;
  for (const group of groups) {
    for (const tool of group.tools) tool.element.hidden = !found.has(tool);
    group.element.hidden = !group.tools.some((t) => found.has(t));
  }
  for (const button of buttons) button.setAttribute('aria-pressed', String(button.dataset['console'] === chosen));
  const isFiltered = Boolean(chosen || words.length);
  status.textContent = isFiltered && count > 0 ? finder.dataset['found']!.replace('{count}', new Intl.NumberFormat(document.documentElement.lang, { numberingSystem: 'latn' }).format(count)) : '';
  none.hidden = count > 0;
}

/** The address keeps the search, so it can be shared and survives the button "back". */
function remember() {
  const address = new URL(location.href);
  if (input.value.trim()) address.searchParams.set('q', input.value.trim()); else address.searchParams.delete('q');
  if (chosen) address.searchParams.set('console', chosen); else address.searchParams.delete('console');
  if (address.href !== location.href) history.replaceState(null, '', address);
}

const wanted = new URLSearchParams(location.search);
input.value = wanted.get('q') ?? '';
chosen = buttons.some((b) => b.dataset['console'] === wanted.get('console')) ? wanted.get('console')! : '';
input.addEventListener('input', () => { show(); remember(); });
input.form!.addEventListener('submit', (e) => { e.preventDefault(); input.blur(); });
for (const button of buttons) button.addEventListener('click', () => { chosen = button.dataset['console']!; show(); remember(); });
show();
export {};
