// 把若干张 PNG 打包成一个 .ico（PNG 压缩格式的图标，Vista+ 支持）
// 用法: node scripts/make-ico.js out.ico 16.png 32.png ...
const fs = require('fs');

const out = process.argv[2];
const inputs = process.argv.slice(3);
if (!out || inputs.length === 0) {
  console.error('usage: node make-ico.js out.ico a.png b.png ...');
  process.exit(1);
}

const images = inputs.map((p) => {
  const data = fs.readFileSync(p);
  // PNG IHDR: 8 字节签名 + 4 长度 + 4 类型，之后是宽高（大端 u32）
  if (data.length < 24 || data.readUInt32BE(0) !== 0x89504e47) {
    throw new Error(`not a PNG: ${p}`);
  }
  const width = data.readUInt32BE(16);
  const height = data.readUInt32BE(20);
  return { data, width, height };
});

const headerSize = 6;
const entrySize = 16;
let offset = headerSize + entrySize * images.length;
const header = Buffer.alloc(headerSize);
header.writeUInt16LE(0, 0);
header.writeUInt16LE(1, 2);
header.writeUInt16LE(images.length, 4);

const entries = [];
for (const img of images) {
  const e = Buffer.alloc(entrySize);
  e.writeUInt8(img.width >= 256 ? 0 : img.width, 0);
  e.writeUInt8(img.height >= 256 ? 0 : img.height, 1);
  e.writeUInt8(0, 2);
  e.writeUInt8(0, 3);
  e.writeUInt16LE(1, 4);
  e.writeUInt16LE(32, 6);
  e.writeUInt32LE(img.data.length, 8);
  e.writeUInt32LE(offset, 12);
  offset += img.data.length;
  entries.push(e);
}

fs.writeFileSync(out, Buffer.concat([header, ...entries, ...images.map((i) => i.data)]));
console.log(`wrote ${out} (${images.length} sizes)`);
