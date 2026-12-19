const fs = require('node:fs');
const crypto = require('node:crypto');
const acorn = require('internal/deps/acorn/acorn/dist/acorn');

function sha256(bytes) {
  return crypto.createHash('sha256').update(bytes).digest('hex');
}

function readArchive(path) {
  const bytes = fs.readFileSync(path);
  const headerSize = bytes.readUInt32LE(4);
  const header = JSON.parse(bytes.toString('utf8', 16, 16 + bytes.readUInt32LE(12)));
  const items = new Map();
  function visit(dir, prefix = '') {
    for (const [name, entry] of Object.entries(dir)) {
      const file = prefix + name;
      if (entry.files) {
        visit(entry.files, file + '/');
        continue;
      }
      const offset = entry.offset === undefined ? undefined : 8 + headerSize + Number(entry.offset);
      const content = offset === undefined ? undefined : bytes.subarray(offset, offset + entry.size);
      if (content && content.length !== entry.size) throw new Error('Invalid size: ' + file);
      items.set(file, { entry, content });
    }
  }
  visit(header.files);
  return { header, items };
}

function validateTranslation(source, target) {
  const before = source.toString('utf8');
  const after = target.toString('utf8');
  const options = { ecmaVersion: 'latest', allowHashBang: true };
  const replacements = acorn.tokenizer(after, options)[Symbol.iterator]();
  let oldEnd = 0;
  let newEnd = 0;
  let changed = 0;
  for (const old of acorn.tokenizer(before, options)) {
    const next = replacements.next().value;
    if (!next || old.type !== next.type || before.slice(oldEnd, old.start) !== after.slice(newEnd, next.start)) {
      return 0;
    }
    if (before.slice(old.start, old.end) !== after.slice(next.start, next.end)) {
      if (!['string', 'template'].includes(old.type.label) || !/\p{Script=Han}/u.test(next.value)) {
        return 0;
      }
      changed++;
    }
    oldEnd = old.end;
    newEnd = next.end;
  }
  if (!replacements.next().done || before.slice(oldEnd) !== after.slice(newEnd)) return 0;
  return changed;
}

const [originalFile, communityFile, outputFile] = process.argv.slice(2);
const original = readArchive(originalFile);
const community = readArchive(communityFile);
const renderer = /^build\/desktop-ui-build\/[^/]+\.bundle\.rend\.js$/;
const changes = new Map();
let strings = 0;
let offset = 0;
const parts = [];
const originalInventory = new Map();

for (const [name, { entry, content }] of original.items) {
  originalInventory.set(name, content ? sha256(content) : JSON.stringify(entry));
  if (!content) continue;
  let selected = content;
  const translated = community.items.get(name)?.content;
  if (renderer.test(name) && translated && !content.equals(translated)) {
    const checked = validateTranslation(content, translated);
    if (checked) {
      selected = translated;
      strings += checked;
      changes.set(name, sha256(selected));
      const blockSize = entry.integrity.blockSize;
      const blocks = [];
      for (let start = 0; start < selected.length; start += blockSize) {
        blocks.push(sha256(selected.subarray(start, start + blockSize)));
      }
      entry.integrity = { ...entry.integrity, hash: sha256(selected), blocks };
      entry.size = selected.length;
    } else {
      console.log('Skipped non-text difference:', name);
    }
  }
  entry.offset = String(offset);
  parts.push(selected);
  offset += selected.length;
}

if (!changes.size) throw new Error('No verified renderer translations found.');
const json = Buffer.from(JSON.stringify(original.header));
const padding = (4 - json.length % 4) % 4;
const prefix = Buffer.alloc(16);
prefix.writeUInt32LE(4, 0);
prefix.writeUInt32LE(8 + json.length + padding, 4);
prefix.writeUInt32LE(4 + json.length + padding, 8);
prefix.writeUInt32LE(json.length, 12);
const output = Buffer.concat([prefix, json, Buffer.alloc(padding), ...parts]);
fs.writeFileSync(outputFile, output, { flag: 'wx' });

const rebuilt = readArchive(outputFile);
if (rebuilt.items.size !== originalInventory.size) throw new Error('Archive inventory changed.');
let integrityChecked = 0;
for (const [name, { entry, content }] of rebuilt.items) {
  const actual = content ? sha256(content) : JSON.stringify(entry);
  if (actual !== (changes.get(name) ?? originalInventory.get(name))) {
    throw new Error('Unexpected file change: ' + name);
  }
  if (content && entry.integrity) {
    if (entry.integrity.hash !== actual) throw new Error('Bad file integrity: ' + name);
    const blockSize = entry.integrity.blockSize;
    const blocks = [];
    for (let start = 0; start < content.length; start += blockSize) {
      blocks.push(sha256(content.subarray(start, start + blockSize)));
    }
    if (blocks.length === 0) blocks.push(sha256(content));
    if (JSON.stringify(blocks) !== JSON.stringify(entry.integrity.blocks)) {
      throw new Error('Bad block integrity: ' + name);
    }
    integrityChecked++;
  }
}
console.log(JSON.stringify({ files: rebuilt.items.size, integrityChecked, changedRendererFiles: changes.size, strings, sha256: sha256(output) }));
