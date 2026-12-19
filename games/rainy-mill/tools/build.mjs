import { build } from 'esbuild';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '..');
const src = path.join(root, 'source');
const out = path.join(root, 'output');
fs.mkdirSync(out, { recursive: true });

const res = await build({
  entryPoints: [path.join(src, 'src', 'main.js')],
  bundle: true,
  format: 'iife',
  minify: true,
  target: 'es2020',
  legalComments: 'none',
  write: false,
});
const js = res.outputFiles[0].text;
const css = fs.readFileSync(path.join(src, 'css', 'style.css'), 'utf8');
let html = fs.readFileSync(path.join(src, 'index.html'), 'utf8');

const cssTag = '<link rel="stylesheet" href="./css/style.css" />';
const jsTag = '<script type="module" src="./src/main.js"></script>';
if (!html.includes(cssTag) || !html.includes(jsTag)) {
  throw new Error('index.html tags not found');
}
html = html.replace(cssTag, () => `<style>\n${css}\n</style>`);
html = html.replace(jsTag, () => `<script>\n${js}\n</script>`);

const target = path.join(out, 'index.html');
fs.writeFileSync(target, html);
console.log('built', target, (fs.statSync(target).size / 1024).toFixed(0) + ' KB');
