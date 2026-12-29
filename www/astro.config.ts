import { defineConfig, fontProviders } from 'astro/config';
import sitemap from '@astrojs/sitemap';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import program from './src/data/program.json' with { type: 'json' };
import { hashOf, relativeAddresses } from './src/lib/relative.ts';
import { transitions } from './src/lib/transitions.ts';

const packages = createRequire(import.meta.url);

/** A part of a font, for example its Cyrillic letters. Browsers only load the parts that a page needs. */
function part(font: string, name: string, weight: string) {
  const file = `files/${font}-${name}-wght-normal.woff2`;
  const styles = readFileSync(packages.resolve(`@fontsource-variable/${font}/index.css`), 'utf8');
  const ranges = styles.split('@font-face').find((rule) => rule.includes(file))?.match(/unicode-range:\s*([^;]+);/)?.[1];
  if (!ranges) throw new Error(`${font} has no part "${name}".`);
  return { src: [`@fontsource-variable/${font}/${file}`] as [string], weight, style: 'normal' as const, unicodeRange: ranges.split(/,\s*/) as [string, ...string[]] };
}

export default defineConfig({
  site: 'https://psmulti.tools',
  trailingSlash: 'always',
  integrations: [
    sitemap({
      // Every page names its versions in all other languages. The documentation is only in English.
      serialize(item) {
        const path = new URL(item.url).pathname, first = path.split('/')[1]!;
        if (first === 'docs') return item;
        const own = program.languages.find((l) => l.code !== 'en' && l.code.toLowerCase() === first);
        const page = own ? path.slice(first.length + 1) : path;
        return { ...item, links: [...program.languages.map((l) => ({ lang: l.code, url: new URL(l.code === 'en' ? page : `/${l.code.toLowerCase()}${page}`, item.url).href })), { lang: 'x-default', url: new URL(page, item.url).href }] };
      },
    }),
    relativeAddresses(),
  ],
  fonts: [
    {
      name: 'Sofia Sans Semi Condensed',
      cssVariable: '--font-latin',
      provider: fontProviders.local(),
      // The order of all fonts is in site.css. A general fallback here would stand in front of the Arabic and East Asian ones.
      fallbacks: [],
      optimizedFallbacks: false,
      options: {
        // All parts have the space. Browsers take it from the last one, so that has to be the one every page needs.
        variants: [
          part('sofia-sans-semi-condensed', 'cyrillic', '1 1000'),
          part('sofia-sans-semi-condensed', 'latin-ext', '1 1000'),
          part('sofia-sans-semi-condensed', 'latin', '1 1000'),
        ],
      },
    },
    {
      name: 'Vazirmatn',
      cssVariable: '--font-arabic',
      provider: fontProviders.local(),
      fallbacks: [],
      optimizedFallbacks: false,
      options: { variants: [part('vazirmatn', 'arabic', '100 900')] },
    },
  ],
  // The documentation only has commands, and colored code needs styles that the security rules below forbid.
  markdown: { syntaxHighlight: false },
  // The pictures of the documentation are outside of this folder.
  vite: { server: { fs: { allow: ['.', '../Docs'] } } },
  prefetch: { defaultStrategy: 'hover' },
  build: { inlineStylesheets: 'never' },
  security: {
    csp: {
      directives: ["default-src 'self'", "img-src 'self' data:", "font-src 'self'", "connect-src 'self'", "object-src 'none'", "base-uri 'self'", "form-action 'self'"],
      styleDirective: { resources: ["'self'"], hashes: [hashOf(transitions)] },
    },
  },
});
