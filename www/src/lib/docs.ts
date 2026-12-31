import type { ImageMetadata } from 'astro';
import { getImage } from 'astro:assets';
import { getCollection, type CollectionEntry } from 'astro:content';
import { addressOf, fill, repository, textsOf } from './site';

export interface DocsPage {
  id: string;
  title: string;
  description: string;
  html: string;
  headings: { depth: number; slug: string; text: string }[];
  /** Path of the file in the repository. */
  file: string;
}

/** The order of the list. Pages that are not here come last. */
const groups: [name: 'start' | 'consoles' | 'more', ids: string[]][] = [
  ['start', ['installation', 'first-steps', 'connect-a-console', 'android', 'ios', 'settings', 'troubleshooting']],
  ['consoles', ['ps1', 'ps2', 'psx', 'psp', 'ps3', 'ps-vita', 'ps4', 'ps5', 'tools-for-all-consoles']],
  ['more', ['downloads', 'external-programs', 'changes-in-17', 'translations', 'building']],
];

const plain = (html: string) => html.replace(/<[^>]+>|[\u200E\u200F]/g, '').replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/\s+/g, ' ').trim();

const pictures = import.meta.glob<{ default: ImageMetadata }>('../../../Docs/images/*.png', { eager: true });

/** Astro writes a note with file and description instead of each picture. This puts small versions of the picture in its place. */
async function withPictures(html: string): Promise<string> {
  const notes = new Map([...html.matchAll(/<img __ASTRO_IMAGE_="([^"]*)">/g)].map((note) => [note[0], note[1]!]));
  for (const [note, values] of notes) {
    const { src: path, alt } = JSON.parse(plain(values)) as { src: string; alt: string };
    const src = path.replace(/^\.\.\//, '');
    const picture = pictures[`../../../Docs/${src}`]?.default;
    if (!picture) {
      console.warn(`The folder Docs has no picture ${src}. Its page comes without it.`);
      html = html.replaceAll(`<p>${note}</p>`, '').replaceAll(note, '');
      continue;
    }
    const small = await getImage({ src: picture, widths: [640, 960, 1280], format: 'webp', quality: 85 });
    const text = alt.replace(/&/g, '&amp;').replace(/"/g, '&quot;');
    html = html.replaceAll(note, `<img src="${small.src}" srcset="${small.srcSet.attribute}" sizes="(min-width: 980px) 750px, 100vw" width="${picture.width}" height="${picture.height}" alt="${text}" loading="lazy" decoding="async">`);
  }
  return html;
}

async function pageOf(entry: CollectionEntry<'docs'>, code: string, ids: Set<string>): Promise<DocsPage> {
  const rendered = entry.rendered!, t = textsOf(code).docsPage;
  // Guides from right to left have a frame for GitHub. This page has its direction already.
  const source = rendered.html.replace(/<div dir="rtl">\s*([^]*)<\/div>\s*$/, '$1');
  const id = entry.id.replace(/^.*\//, '');
  const title = plain(/<h1[^>]*>(.*?)<\/h1>/s.exec(source)?.[1] ?? id);
  const html = (await withPictures(source))
    .replace(/<!--.*?-->\s*/gs, '')
    .replace(/<h1[^>]*>.*?<\/h1>\s*/s, '')
    // Links between the files become links between the pages, other files of the repository open on GitHub.
    .replace(/href="([\w.-]+)\.md(#[^"]*)?"/g, (all, name: string, mark = '') => (ids.has(name.toLowerCase()) ? `href="${addressOf(code, `docs/${name.toLowerCase()}`)}${mark}"` : all))
    .replace(/href="(?:\.\.\/)+([^"]+)"/g, (_, path: string) => `href="${repository}/blob/main/${path}"`)
    .replace(/<table>/g, '<div class="scroll"><table>')
    .replace(/<\/table>/g, '</table></div>');
  const first = plain(/<p>(.*?)<\/p>/s.exec(html)?.[1] ?? ''), whole = fill(t.pageTitle, { page: title });
  // Chinese and Japanese need fewer letters for the same text.
  const description = first.length > (/[\u3000-\u9fff]/.test(first) ? 25 : 60) ? first.slice(0, 157) + (first.length > 157 ? '...' : '') : `${whole}: ${first}`;
  const file = entry.filePath!.replace(/^.*?(?=Docs\/)/, '');
  const headings = ((rendered.metadata?.['headings'] ?? []) as DocsPage['headings']).filter((h) => h.depth === 2 || h.depth === 3).map((h) => ({ ...h, text: h.text.replace(/[\u200E\u200F]/g, '') }));
  return { id, title, description, html, headings, file };
}

/** The guides in one language with their order in the list. */
async function read(code: string) {
  const folder = code === 'en' ? '' : `${code.toLowerCase()}/`;
  const entries = (await getCollection('docs')).filter((e) => (folder ? e.id.startsWith(folder) : !e.id.includes('/')));
  if (entries.length === 0) throw new Error(`The folder Docs has no guides for ${code}. Run: dotnet run --project Build/Translations`);
  const ids = new Set(entries.map((e) => e.id.slice(folder.length)));
  const pages = new Map(await Promise.all(entries.map(async (e) => [e.id.slice(folder.length), await pageOf(e, code, ids)] as const)));
  const known = new Set(groups.flatMap(([, list]) => list));
  const others = [...pages.keys()].filter((id) => !known.has(id));
  const t = textsOf(code), titles = { start: t.docsPage.start, consoles: t.start.consoles, more: t.docsPage.more };
  const list = groups.map(([name, own], i) => ({ title: titles[name], pages: [...own, ...(i === groups.length - 1 ? others : [])].flatMap((id) => pages.get(id) ?? []) }));
  return { pages, list };
}

const known = new Map<string, ReturnType<typeof read>>();

export function documentation(code: string) {
  if (!known.has(code)) known.set(code, read(code));
  return known.get(code)!;
}

/** Address of a chapter. The end of the address is a word of its heading, so it differs in every language. The order of the chapters is the same. */
export async function chapterOf(code: string, id: string, chapter: string) {
  const english = (await documentation('en')).pages.get(id)!.headings.findIndex((h) => h.slug === chapter);
  if (english < 0) throw new Error(`Docs/${id} has no chapter ${chapter}.`);
  return `${addressOf(code, `docs/${id}`)}#${(await documentation(code)).pages.get(id)!.headings[english]!.slug}`;
}
