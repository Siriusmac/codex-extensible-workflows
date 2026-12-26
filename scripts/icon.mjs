import {readFileSync,writeFileSync} from "node:fs";
import {join} from "node:path";
const [, , source, target] = process.argv;
function chunk(type, payload) {
  const head = Buffer.alloc(8);
  head.write(type);
  head.writeUInt32BE(payload.length + 8,4);
  return Buffer.concat([head,payload]);
}
const data = [];
for (const [size, standard, retina] of [[16,"icp4","ic11"],[32,"icp5","ic12"],[128,"ic07","ic13"],[256,"ic08","ic14"],[512,"ic09","ic10"]]) {
  for (const [type, suffix] of [[standard,""],[retina,"@2x"]]) {
    const png = readFileSync(join(source, `icon_${size}x${size}${suffix}.png`));
    const pixels = size * (suffix ? 2 : 1);
    if (png.toString("ascii",1,4)!=="PNG" || png.readUInt32BE(16)!==pixels || png.readUInt32BE(20)!==pixels) throw Error(type);
    data.push(chunk(type,png));
  }
}
writeFileSync(target,chunk("icns",Buffer.concat(data)));
