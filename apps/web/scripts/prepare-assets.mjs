import { copyFile, mkdir, readFile, writeFile } from 'node:fs/promises';

const root = new URL('../../../', import.meta.url);
const out = new URL('../public/generated/', import.meta.url);
const read = async path => JSON.parse(await readFile(new URL(path, root), 'utf8'));
const { exercises } = await read('assets/data/exercises.json');
const names = await read('backend_ai/exercise_name_ko.json');

// Only publish the fields needed by the exercise picker.
const catalog = exercises.map(({ name }) => ({ id: name, name: names[name] ?? name }));
if (!catalog.length || catalog.some(x => !x.id || !x.name) ||
    new Set(catalog.map(x => x.id)).size !== catalog.length) {
  throw new Error('Invalid exercise catalog');
}
await mkdir(out, { recursive: true });
await copyFile(new URL('assets/images/training_hero.webp', root), new URL('training.webp', out));
await writeFile(new URL('exercises.json', out), JSON.stringify(catalog));
console.log('Prepared', catalog.length, 'exercises');
