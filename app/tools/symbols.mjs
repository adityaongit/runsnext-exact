// Writes Material Symbols (Rounded) as one-colour SVGs Exact's Android host draws: only filled paths.
// Source: @iconify-json/material-symbols (Apache-2.0, Google's Material Symbols).
// Usage: bun tools/symbols.mjs <path to @iconify-json/material-symbols> assets/icons file=icon-name ...
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
const [root, out, ...pairs] = process.argv.slice(2);
const set = JSON.parse(readFileSync(`${root}/icons.json`, 'utf8'));
mkdirSync(out, { recursive: true });
for (const pair of pairs) {
  const [file, name] = pair.split('=');
  const icon = set.icons[name] ?? set.icons[set.aliases?.[name]?.parent];
  if (!icon) throw new Error(`no symbol ${name}`);
  const body = icon.body.replace(/ fill="currentColor"/g, '');
  if (/<(?!path|\/path)/.test(body)) throw new Error(`${name} is not paths only: ${body.slice(0, 80)}`);
  const w = icon.width ?? set.width ?? 24, h = icon.height ?? set.height ?? 24;
  writeFileSync(`${out}/${file}.svg`, `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${w} ${h}">${body}</svg>\n`);
}
