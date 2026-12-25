// Normalize Rust source locations in our unsigned release copy. Cargo's cache
// can inherit a workspace-specific suffix after --remap-path-prefix.
const fs = require('node:fs');
const path = require('node:path');
const file = path.resolve(__dirname, '../dist/HompCord.exe');
const data = fs.readFileSync(file);
const workspace = path.basename(path.resolve(__dirname, '../..'));
const prefix = Buffer.from('/home/build\\Desktop\\' + workspace + '\\HompCord\\target\\cargo-home\\registry\\src\\');
if (data.includes(prefix)) {
  const pe = data.readUInt32LE(60);
  const optional = pe + 24;
  if (data.readUInt32LE(pe) !== 0x4550 || data.readUInt16LE(optional) !== 0x20b ||
      data.readUInt32LE(optional + 144) !== 0 || data.readUInt32LE(optional + 64) !== 0)
    throw Error('Expected an unsigned x64 build without a PE checksum');
  const sections = optional + data.readUInt16LE(pe + 20);
  let start, end;
  for (let i = 0; i < data.readUInt16LE(pe + 6); i++) {
    const pos = sections + 40 * i;
    if (data.toString('ascii', pos, pos + 6) !== '.rdata') continue;
    start = data.readUInt32LE(pos + 20);
    end = start + data.readUInt32LE(pos + 16);
  }
  // Fixed size keeps Rust string lengths and the PE layout intact.
  const suffix = '/HompCord/target/cargo-home/registry/src/';
  const replacement = Buffer.from('/home/build/release/windows-x64' + suffix);
  if (replacement.length !== prefix.length) throw Error('Source path length mismatch');
  let count = 0;
  for (let i = data.indexOf(prefix); i >= 0; i = data.indexOf(prefix, i + prefix.length)) {
    if (!(i >= start && i + prefix.length <= end)) throw Error('Unexpected source path outside read-only data');
    replacement.copy(data, i);
    count++;
  }
  fs.writeFileSync(file, data);
  console.log('Normalized source paths:', count);
}
