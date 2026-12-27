import program from '../data/program.json';
import en from '../texts/en.json';

/** The texts of the website. English has all of them, the other files have the same keys. */
export type Texts = typeof en;

/** Names and descriptions of the program, written by Build/Website. */
interface ProgramTexts {
  consoles: Record<string, string>;
  groups: Record<string, string>;
  tools: Record<string, [title: string, text: string]>;
  toolCounts: Record<string, string>;
}

export type Language = (typeof program.languages)[number];
export type ConsoleId = keyof typeof consoleFacts;

const texts = import.meta.glob<Texts>('../texts/*.json', { eager: true, import: 'default' });
const programTexts = import.meta.glob<ProgramTexts>('../data/texts/*.json', { eager: true, import: 'default' });

export const version = program.version;
export const languages = program.languages;
export const consoles = program.consoles as ((typeof program.consoles)[number] & { id: ConsoleId })[];
export const tools = program.tools;
export const repository = 'https://github.com/SvenGDK/PS-Multi-Tools';

/** Year of the first model with its width, height and depth in millimetres, standing or lying as on the drawing. */
export const consoleFacts = {
  ps1: [1994, 270, 60, 188],
  ps2: [2000, 301, 78, 182],
  psx: [2003, 312, 88, 323],
  psp: [2004, 170, 74, 23],
  ps3: [2006, 325, 98, 274],
  'ps-vita': [2011, 182, 83.5, 18.6],
  ps4: [2013, 275, 53, 305],
  ps5: [2020, 104, 390, 260],
} as const satisfies Record<string, readonly [year: number, width: number, height: number, depth: number]>;

export const languageOf = (code: string): Language => languages.find((l) => l.code === code)!;
export const textsOf = (code: string): Texts => texts[`../texts/${code}.json`] ?? en;
export const programTextsOf = (code: string): ProgramTexts => programTexts[`../data/texts/${code}.json`]!;

/** Address of a page: "/" and "/tools/" in English, "/de/" and "/de/tools/" in German. */
export const addressOf = (code: string, page = '') => `/${[code === 'en' ? '' : code.toLowerCase(), page].filter(Boolean).join('/')}/`.replace('//', '/');

/** The pages of a file in the folder [...lang], one for every language. */
export const inAllLanguages = () => languages.map((l) => ({ params: { lang: l.code === 'en' ? undefined : l.code.toLowerCase() }, props: { code: l.code } }));

const isEastAsian = (code: string) => code === 'ja' || code.startsWith('zh');

/** Stands between two parts of a sentence, here between a version and its date. */
export const commaOf = (code: string) => (code.startsWith('zh') ? '，' : code === 'ja' ? '、' : code === 'ar' || code === 'fa' ? '، ' : ', ');

/** Stands between the words of a list. */
export const listSignOf = (code: string) => (isEastAsian(code) ? '、' : commaOf(code));

/** Ends a sentence when another one follows. */
export const fullStopOf = (code: string) => (isEastAsian(code) ? '。' : '. ');

export const fill = (text: string, values: Record<string, string | number>) => text.replace(/\{(\w+)\}/g, (all, name: string) => String(values[name] ?? all));
