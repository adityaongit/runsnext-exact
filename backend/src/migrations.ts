import { readFile, readdir } from 'node:fs/promises';

export async function migrations() {
    const directory = new URL('../migrations/', import.meta.url);
    const names = (await readdir(directory)).filter(name => name.endsWith('.sql')).sort();
    return Promise.all(names.map(async name => ({ name, sql: await readFile(new URL(name, directory), 'utf8') })));
}
