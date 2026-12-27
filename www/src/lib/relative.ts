import type { AstroIntegration } from 'astro';
import { createHash } from 'node:crypto';
import { readdir, readFile, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

/**
 * github.io shows the website in a folder with the name of the repository. The page for wrong addresses can stand in for any page of any folder,
 * so it finds out itself where the website starts.
 */
export const findStart = "if (location.hostname.endsWith('.github.io')) document.querySelector('base').href = `/${location.pathname.split('/')[1]}/`;";

export const hashOf = (text: string) => `sha256-${createHash('sha256').update(text).digest('base64')}` as const;

/** All tags with their attributes. The base of the page for wrong addresses has to keep its address. */
const tag = /<(?!base\b)[a-z][\w-]*(?:\s+[^\s=>"']+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'>]+))?)*\s*\/?>/gi;
const topLevel = /\s(?:href|src|srcset|action)="(?:[^"]*,\s*)?\/(?!\/)/;

/** Changes the addresses of one page. "start" leads from the page to the start page: "../" for /tools/, "../../" for /de/tools/. */
export function withRelativeAddresses(html: string, start: string): string {
  const relative = (address: string) => (/^\/(?!\/)/.test(address) ? start + address.slice(1) || './' : address);
  const hashes = new Map<string, string>();
  const page = html
    .replace(tag, (all) => all
      .replace(/(\s(?:href|src|action)=")([^"]*)"/g, (_, name: string, address: string) => `${name}${relative(address)}"`)
      .replace(/(\ssrcset=")([^"]*)"/g, (_, name: string, list: string) => `${name}${list.split(/,\s*/).map(relative).join(', ')}"`))
    // The rules for the fonts are in the page. The security rules name the checksum of their text.
    .replace(/(<style[^>]*>)([^<]*)(<\/style>)/g, (_, open: string, rules: string, close: string) => {
      const own = rules.replace(/url\("(\/[^"]*)"\)/g, (_all, address: string) => `url("${relative(address)}")`);
      if (own !== rules) hashes.set(hashOf(rules), hashOf(own));
      return open + own + close;
    });
  let result = page;
  for (const [old, own] of hashes) {
    if (!result.includes(`'${old}'`)) throw new Error('The security rules do not know the rules for the fonts.');
    result = result.replaceAll(`'${old}'`, `'${own}'`);
  }
  const left = result.match(tag)?.find((t) => topLevel.test(t));
  if (left) throw new Error(`This address still starts at the top level: ${left}`);
  return result;
}

/**
 * Astro writes addresses that start at the top level of the domain, such as "/tools/". GitHub Pages shows the website at svengdk.github.io/PS-Multi-Tools/
 * while no domain is set. With addresses that start at the own page, such as "../tools/", the same files work there and at psmulti.tools.
 */
export const relativeAddresses = (): AstroIntegration => ({
  name: 'relative-addresses',
  hooks: {
    'astro:build:done': async ({ dir, logger }) => {
      const root = fileURLToPath(dir), files = (await readdir(root, { recursive: true })).filter((f) => f.endsWith('.html'));
      await Promise.all(files.map(async (file) => {
        const path = join(root, file), start = file === '404.html' ? '' : '../'.repeat(file.split(/[\\/]/).length - 1);
        await writeFile(path, withRelativeAddresses(await readFile(path, 'utf8'), start));
      }));
      logger.info(`${files.length} pages work in every folder.`);
    },
  },
});
