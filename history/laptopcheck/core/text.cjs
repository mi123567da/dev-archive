const fs = require("node:fs");
function readText(file) {
  const bytes = fs.readFileSync(file);
  if (bytes[0] === 0xff && bytes[1] === 0xfe)
    return bytes.subarray(2).toString("utf16le");
  if (bytes[0] === 0xfe && bytes[1] === 0xff) {
    const body = Buffer.from(bytes.subarray(2));
    body.swap16();
    return body.toString("utf16le");
  }
  return bytes.toString("utf8").replace(/^\uFEFF/, "");
}
module.exports = { readText };
