#!/usr/bin/env node
/**
 * 02_prepare_dts.mjs — build the board DTS for the clean Alpine project.
 *
 * Input:  04_upstream_ro/dts/zynq-s9.dts (reference, read-only)
 * Output: 05_images/dts/zynq_antminer_s9.dts
 *
 * Removed nodes: amba_pl (PL applications) and fpga-full (bitstream region).
 * Console: serial0 (ttyPS0) instead of the PL UART alias serial1.
 *
 * Messages are printed in English (WC-006); comments stay in the project language.
 */

import fs from "node:fs";
import path from "node:path";

const ROOT = path.resolve(process.argv[2] ?? ".");
const SRC = path.join(ROOT, "04_upstream_ro/dts/zynq-s9.dts");
const OUT = path.join(ROOT, "05_images/dts/zynq_antminer_s9.dts");

/** Find the closing brace of a device-tree node, skipping comments and strings. */
function closingBrace(text, openIndex) {
  let depth = 0;
  let i = openIndex;
  while (i < text.length) {
    const ch = text[i];
    const next = text[i + 1];
    if (ch === "/" && next === "*") {
      const end = text.indexOf("*/", i + 2);
      if (end < 0) throw new Error("unterminated block comment");
      i = end + 2;
      continue;
    }
    if (ch === "/" && next === "/") {
      const end = text.indexOf("\n", i + 2);
      i = end < 0 ? text.length : end + 1;
      continue;
    }
    if (ch === '"') {
      i += 1;
      while (i < text.length && text[i] !== '"') {
        if (text[i] === "\\") i += 1;
        i += 1;
      }
      i += 1;
      continue;
    }
    if (ch === "{") depth += 1;
    if (ch === "}") {
      depth -= 1;
      if (depth === 0) return i;
    }
    i += 1;
  }
  throw new Error("unbalanced braces");
}

/** Remove a top-level node by name and return the new text. */
function removeNode(text, name) {
  const re = new RegExp("^[ \\t]*" + name + "[ \\t]*\\{", "m");
  const match = re.exec(text);
  if (!match) throw new Error("node not found: " + name);
  const openIndex = text.indexOf("{", match.index);
  const closeIndex = closingBrace(text, openIndex);
  let start = match.index;
  let end = closeIndex + 1;
  while (end < text.length && (text[end] === " " || text[end] === "\t")) end += 1;
  if (text[end] === ";") end += 1;
  if (text[end] === "\n") end += 1;
  return text.slice(0, start) + text.slice(end);
}

function main() {
  let text = fs.readFileSync(SRC, "utf8");
  const before = text.length;

  text = removeNode(text, "amba_pl");
  text = removeNode(text, "fpga-full");

  text = text.replace(/^[ \t]*serial1[ \t]*=[^\n]*\n/gm, "");
  text = text.replace(
    /bootargs[ \t]*=[ \t]*"earlycon";/,
    'bootargs = "earlycon console=ttyPS0,115200";',
  );
  text = text.replace(
    /stdout-path[ \t]*=[ \t]*"serial9:115200n8";/,
    'stdout-path = "serial0:115200n8";',
  );

  text = text.replace(
    /^([ \t]*)xlnx,has-wp = <0x0>;/m,
    "$1xlnx,has-wp = <0x0>;\n$1disable-wp;",
  );

  for (const forbidden of ["amba_pl", "fpga-full", "serial1", "serial9"]) {
    if (text.includes(forbidden)) throw new Error("leftover in output: " + forbidden);
  }
  for (const required of ["ttyPS0", "serial0", "nand@0", "ethernet@e000b000", "sdhci@e0100000", "disable-wp"]) {
    if (!text.includes(required)) throw new Error("missing in output: " + required);
  }

  fs.mkdirSync(path.dirname(OUT), { recursive: true });
  fs.writeFileSync(OUT, text);

  console.log("OK: " + path.relative(ROOT, OUT));
  console.log("size: " + before + " -> " + text.length + " bytes");
}

main();
