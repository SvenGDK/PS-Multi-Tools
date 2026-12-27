// Offers the page in the language of the visitor. The website never switches by itself, so links always open what they show.
const memory = 'language';

const read = () => {
  try { return localStorage.getItem(memory); } catch { return null; }
};
const remember = (value: string) => {
  try { localStorage.setItem(memory, value); } catch { /* Private windows of some browsers have no memory. */ }
};

/** "pt" gets the page for Brazil and "pt-AO" the one for Portugal, "es-MX" the one for Latin America, "zh-TW" the one with traditional characters. */
function codeFor(wanted: string, codes: string[]): string | undefined {
  const locale = new Intl.Locale(wanted), region = locale.maximize().region, script = locale.maximize().script;
  const best = locale.language === 'es' ? (region === 'ES' ? 'es' : 'es-419')
    : locale.language === 'pt' ? (region === 'BR' ? 'pt-BR' : 'pt-PT')
    : locale.language === 'zh' ? `zh-${script}`
    : locale.language;
  return codes.find((c) => c === best);
}

const note = document.querySelector<HTMLElement>('#offer');
const source = document.querySelector('#offers');
if (note && source && !read()) {
  const offers = JSON.parse(source.textContent!) as Record<string, [text: string, link: string, direction: string, close: string]>;
  const own = document.documentElement.lang;
  for (const wanted of navigator.languages) {
    let code: string | undefined;
    try { code = codeFor(wanted, [own, ...Object.keys(offers)]); } catch { continue; }
    if (!code) continue;
    if (code === own) break;
    const [text, label, direction, close] = offers[code]!;
    const link = note.querySelector('a')!;
    note.lang = code;
    note.dir = direction;
    note.querySelector('p')!.textContent = text;
    link.textContent = label;
    link.href = document.querySelector<HTMLAnchorElement>(`#languages a[hreflang="${code}"]`)!.href;
    const button = note.querySelector('button')!;
    button.ariaLabel = close;
    button.addEventListener('click', () => { remember(own); note.remove(); });
    note.hidden = false;
    break;
  }
}

for (const link of document.querySelectorAll<HTMLAnchorElement>('#languages a, #offer a, footer a[hreflang]')) link.addEventListener('click', () => remember(link.hreflang || note?.lang || ''));
