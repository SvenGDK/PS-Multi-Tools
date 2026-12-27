// Compares the texts of all languages with the English ones. A build with a missing text stops here.
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';

const folder = join(import.meta.dirname, '../src/texts');
const read = (code) => JSON.parse(readFileSync(join(folder, `${code}.json`), 'utf8'));
const languages = JSON.parse(readFileSync(join(import.meta.dirname, '../src/data/program.json'), 'utf8')).languages.map((l) => l.code);
const problems = [];

function compare(english, own, place) {
  if (typeof english === 'string') {
    if (typeof own !== 'string' || !own.trim()) return problems.push(`${place} is missing`);
    const values = (text) => (text.match(/\{\w+\}/g) ?? []).sort().join();
    if (values(english) !== values(own)) problems.push(`${place} needs ${values(english) || 'no values'}`);
    return;
  }
  if (own === null || typeof own !== 'object' || Array.isArray(english) !== Array.isArray(own)) return problems.push(`${place} is missing`);
  for (const key of Object.keys(english)) compare(english[key], own[key], `${place}.${key}`);
  for (const key of Object.keys(own)) if (!(key in english)) problems.push(`${place}.${key} is not used`);
}

const files = readdirSync(folder).map((f) => f.replace('.json', '')), english = read('en');
for (const code of languages) if (!files.includes(code)) problems.push(`${code}.json is missing`); else compare(english, read(code), code);
for (const code of files) if (!languages.includes(code)) problems.push(`${code}.json: the program has no such language`);
console.log(problems.length ? problems.join('\n') : `The texts of ${languages.length} languages are complete.`);
if (problems.length) process.exitCode = 1;
