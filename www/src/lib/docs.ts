import type { ImageMetadata } from 'astro';
import { getImage } from 'astro:assets';
import { getCollection, type CollectionEntry } from 'astro:content';
import { repository } from './site';

export interface DocsPage {
  id: string;
  title: string;
  description: string;
  html: string;
  headings: { depth: number; slug: string; text: string }[];
  /** Name of the file in the repository. */
  file: string;
}

/** The order of the list. Pages that are not here come last. */
const groups: [title: string, ids: string[]][] = [
  ['Start', ['installation', 'first-steps', 'connect-a-console', 'android', 'settings', 'troubleshooting']],
  ['Consoles', ['ps1', 'ps2', 'psx', 'psp', 'ps3', 'ps-vita', 'ps4', 'ps5', 'tools-for-all-consoles']],
  ['More', ['downloads', 'external-programs', 'changes-in-17', 'translations', 'building']],
];

const plain = (html: string) => html.replace(/<[^>]+>/g, '').replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/\s+/g, ' ').trim();

const pictures = import.meta.glob<{ default: ImageMetadata }>('../../../Docs/images/*.png', { eager: true });

/** Astro writes a note with file and description instead of each picture. This puts small versions of the picture in its place. */
async function withPictures(html: string): Promise<string> {
  const notes = new Map([...html.matchAll(/<img __ASTRO_IMAGE_="([^"]*)">/g)].map((note) => [note[0], note[1]!]));
  for (const [note, values] of notes) {
    const { src, alt } = JSON.parse(plain(values)) as { src: string; alt: string };
    const picture = pictures[`../../../Docs/${src}`]?.default;
    if (!picture) throw new Error(`The folder Docs has no picture ${src}.`);
    const small = await getImage({ src: picture, widths: [640, 960, 1280], format: 'webp', quality: 85 });
    const text = alt.replace(/&/g, '&amp;').replace(/"/g, '&quot;');
    html = html.replaceAll(note, `<img src="${small.src}" srcset="${small.srcSet.attribute}" sizes="(min-width: 980px) 750px, 100vw" width="${picture.width}" height="${picture.height}" alt="${text}" loading="lazy" decoding="async">`);
  }
  return html;
}

async function pageOf(entry: CollectionEntry<'docs'>, ids: Set<string>): Promise<DocsPage> {
  const rendered = entry.rendered!;
  const file = entry.filePath!.replace(/^.*\//, '');
  const title = plain(/<h1[^>]*>(.*?)<\/h1>/s.exec(rendered.html)?.[1] ?? entry.id);
  const html = (await withPictures(rendered.html))
    .replace(/<h1[^>]*>.*?<\/h1>\s*/s, '')
    // Links between the files become links between the pages, other files of the repository open on GitHub.
    .replace(/href="([\w.-]+)\.md(#[^"]*)?"/g, (all, name: string, mark = '') => (ids.has(name.toLowerCase()) ? `href="/docs/${name.toLowerCase()}/${mark}"` : all))
    .replace(/href="\.\.\/([^"]+)"/g, (_, path: string) => `href="${repository}/blob/main/${path}"`)
    .replace(/<table>/g, '<div class="scroll"><table>')
    .replace(/<\/table>/g, '</table></div>');
  const first = plain(/<p>(.*?)<\/p>/s.exec(html)?.[1] ?? '');
  const description = first.length > 60 ? first.slice(0, 157) + (first.length > 157 ? '...' : '') : `${title}: documentation of PS Multi Tools. ${first}`.trim();
  return { id: entry.id, title, description, html, headings: ((rendered.metadata?.['headings'] ?? []) as DocsPage['headings']).filter((h) => h.depth === 2 || h.depth === 3), file };
}

export async function documentation() {
  const entries = await getCollection('docs');
  const ids = new Set(entries.map((e) => e.id));
  const pages = new Map(await Promise.all(entries.map(async (e) => [e.id, await pageOf(e, ids)] as const)));
  const known = new Set(groups.flatMap(([, list]) => list));
  const others = [...pages.keys()].filter((id) => !known.has(id));
  const list = groups.map(([title, own], i) => ({ title, pages: [...own, ...(i === groups.length - 1 ? others : [])].flatMap((id) => pages.get(id) ?? []) }));
  return { pages, list };
}
