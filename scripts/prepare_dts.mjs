#!/usr/bin/env node
/**
 * prepare_dts.mjs — build the board DTS for the clean Alpine project.
 *
 * Input:  DTS_SOURCE from scripts/dts.env (read-only reference)
 * Output: DTS_DTS_PATH from scripts/dts.env
 *
 * All names, nodes and replacements live in the env files (BL-014):
 * removed nodes, removed aliases, console/bootargs replacement and the
 * required/forbidden entries come from the data files, not from this code.
 * The data files are read in the order of the shared loader env.sh (BL-016):
 * dts.env uses BUILD_DIR from project.env, so the order is not repeated here.
 *
 * Messages are printed in English (WC-006); comments stay in the project language.
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const SCRIPTS_DIR = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(process.argv[2] ?? ".");

/** Read KEY="value" assignments from an env file and expand ${VAR} references. */
function readEnv(file, values) {
  for (const raw of fs.readFileSync(file, "utf8").split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith("#")) continue;
    const match = line.match(/^([A-Za-z_][A-Za-z0-9_]*)=(.*)$/);
    if (!match) continue;
    let value = match[2].trim();
    if (
      (value.startsWith('"') && value.endsWith('"')) ||
      (value.startsWith("'") && value.endsWith("'"))
    ) {
      value = value.slice(1, -1);
    }
    value = value.replace(/\$\{([A-Za-z_][A-Za-z0-9_]*)\}/g, (_, name) => values[name] ?? "");
    values[match[1]] = value;
  }
  return values;
}

/** Load every data file sourced by env.sh, in the loader's order (BL-016). */
function loadEnv() {
  const values = {};
  const loader = fs.readFileSync(path.join(SCRIPTS_DIR, "env.sh"), "utf8");
  for (const line of loader.split(/\r?\n/)) {
    const match = line.match(/^\s*\.\s+"\$SCRIPT_DIR\/([A-Za-z0-9_.-]+)"/);
    if (match) readEnv(path.join(SCRIPTS_DIR, match[1]), values);
  }
  return values;
}

const cfg = loadEnv();

const SRC = path.join(ROOT, cfg.DTS_SOURCE);
const OUT = path.join(ROOT, cfg.DTS_DTS_PATH);
const list = (value) => (value ?? "").split(/\s+/).filter(Boolean);
const escapeRe = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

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
  const re = new RegExp("^[ \\t]*" + escapeRe(name) + "[ \\t]*\\{", "m");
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

/** Replace the value of a property `<name> = "<old>";` with a new value. */
function replaceProperty(text, name, oldValue, newValue) {
  const re = new RegExp(
    name + "[ \\t]*=[ \\t]*\"" + escapeRe(oldValue) + "\";"
  );
  if (!re.test(text)) throw new Error(`property not found: ${name} = "${oldValue}"`);
  return text.replace(re, `${name} = "${newValue}";`);
}

function main() {
  let text = fs.readFileSync(SRC, "utf8");
  const before = text.length;

  for (const node of list(cfg.DTS_REMOVE_NODES)) {
    text = removeNode(text, node);
  }
  for (const alias of list(cfg.DTS_REMOVE_ALIASES)) {
    text = text.replace(new RegExp("^[ \\t]*" + escapeRe(alias) + "[ \\t]*=[^\\n]*\\n", "gm"), "");
  }

  text = replaceProperty(text, cfg.DTS_BOOTARGS_PROP, cfg.DTS_BOOTARGS_OLD, cfg.DTS_BOOTARGS_NEW);
  text = replaceProperty(
    text,
    cfg.DTS_STDOUT_PATH_PROP,
    cfg.DTS_STDOUT_PATH_OLD,
    cfg.DTS_STDOUT_PATH_NEW
  );

  const wpRe = new RegExp("^([ \\t]*)" + escapeRe(cfg.DTS_WP_ANCHOR), "m");
  if (!wpRe.test(text)) throw new Error(`anchor not found: ${cfg.DTS_WP_ANCHOR}`);
  text = text.replace(wpRe, `$1${cfg.DTS_WP_ANCHOR}\n$1${cfg.DTS_WP_PROP}`);

  for (const forbidden of list(cfg.DTS_FORBIDDEN_ENTRIES)) {
    if (text.includes(forbidden)) throw new Error("leftover in output: " + forbidden);
  }
  for (const required of list(cfg.DTS_REQUIRED_ENTRIES)) {
    if (!text.includes(required)) throw new Error("missing in output: " + required);
  }

  fs.mkdirSync(path.dirname(OUT), { recursive: true });
  fs.writeFileSync(OUT, text);

  console.log("OK: " + path.relative(ROOT, OUT));
  console.log("size: " + before + " -> " + text.length + " bytes");
}

main();
