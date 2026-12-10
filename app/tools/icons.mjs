// Extract template SVGs from react-icons' data (Material Design: Apache-2.0, Octicons: MIT, Simple Icons: CC0).
import { readFileSync, writeFileSync } from 'node:fs';
const [root, out, ...pairs] = process.argv.slice(2);
const cache = {};
for (const pair of pairs) {
  const [file, name] = pair.split('=');
  const set = name.slice(0, 2).toLowerCase();
  cache[set] ??= readFileSync(`${root}/${set}/index.js`, 'utf8');
  const m = cache[set].match(new RegExp(`function ${name} \\(props\\) \\{\\n  return GenIcon\\((\\{.*\\})\\)\\(props\\);`));
  if (!m) { console.error('missing', name); process.exit(1); }
  const tree = JSON.parse(m[1]);
  const draw = (n) => n.tag === 'svg' ? n.child.map(draw).join('') :
    (n.attr.fill === 'none' ? '' : `<${n.tag} ${Object.entries(n.attr).filter(([k]) => k !== 'fill').map(([k, v]) => `${k}="${v}"`).join(' ')}/>`);
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${tree.attr.viewBox}">${draw(tree)}</svg>\n`;
  writeFileSync(`${out}/${file}.svg`, svg);
}
