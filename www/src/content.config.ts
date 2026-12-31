import { defineCollection } from 'astro:content';
import { glob } from 'astro/loaders';

/** English guides are called "installation", the ones of the other languages "de/installation". Each folder of a language also has the README of the repository, which is no page. */
const files = glob({ base: '../Docs', pattern: ['*.md', '*/*.md', '!*/README.md'], generateId: ({ entry }) => entry.replace(/\.md$/, '').toLowerCase() });

/** The documentation is in the folder Docs of the repository, so GitHub and the website show the same pages. */
export const collections = {
  docs: defineCollection({
    // lib/docs.ts puts the pictures into the pages. Astro would look for them as well and stop the build when one does not exist yet.
    loader: { ...files, load: (context) => files.load({ ...context, store: { ...context.store, set: (entry) => context.store.set({ ...entry, assetImports: [] }) } }) },
  }),
};
