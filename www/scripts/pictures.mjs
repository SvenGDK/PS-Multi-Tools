// Makes small files of new pictures of the program: node scripts/pictures.mjs <folder with PNG files>
// The names tell what they show: library.de.dark.png is the library in German with a dark theme.
import { mkdirSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import sharp from 'sharp';

const [folder] = process.argv.slice(2), target = join(import.meta.dirname, '../src/pictures');
if (!folder) throw new Error('Name the folder with the PNG files.');
mkdirSync(target, { recursive: true });
await Promise.all(readdirSync(folder).filter((f) => /^\w+\.[\w-]+\.(dark|light)\.png$/.test(f)).map(async (file) => {
  const { size } = await sharp(join(folder, file)).resize({ width: 1920 }).avif({ quality: 66, effort: 6 }).toFile(join(target, file.replace('.png', '.avif')));
  console.log(`${file}: ${Math.round(size / 1024)} KB`);
}));
