import { defineCollection } from 'astro:content';
import { glob } from 'astro/loaders';

/** The documentation is in the folder Docs of the repository, so GitHub and the website show the same pages. */
export const collections = {
  docs: defineCollection({ loader: glob({ base: '../Docs', pattern: '*.md', generateId: ({ entry }) => entry.replace(/\.md$/, '').toLowerCase() }) }),
};
