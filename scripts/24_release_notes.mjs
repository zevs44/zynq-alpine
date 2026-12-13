#!/usr/bin/env node
/**
 * 24_release_notes.mjs — тело заметок к выпуску для конвейера 051 release.
 *
 * Вход:  CHANGELOG.md (раздел версии), файл образа и его контрольная сумма.
 * Выход: тело релиза в stdout — раздел заметок, где маркер
 *        `<!-- release-artifacts -->` заменён данными артефакта, и строка
 *        `Source-Run` до публикации (RN-004, RL-003, RT-012).
 *
 *   node scripts/24_release_notes.mjs . v1.0.0 <номер прогона> <файл образа>
 *
 * Проверка контрольной суммы: значение пересчитывается по файлу и сверяется
 * с файлом `.sha256` (RL-003). Сообщения об ошибках печатаются на английском
 * (WC-006), сам документ — на языке проекта (WC-007).
 */

import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";

const MARKER = "<!-- release-artifacts -->";

function fail(message) {
  console.error(`ERROR: ${message}`);
  process.exit(2);
}

/** Контрольная сумма файла потоком: образ занимает сотни мегабайт. */
function sha256(file) {
  const hash = crypto.createHash("sha256");
  const fd = fs.openSync(file, "r");
  const buffer = Buffer.alloc(1 << 20);
  try {
    let read = 0;
    while ((read = fs.readSync(fd, buffer, 0, buffer.length, null)) > 0) {
      hash.update(buffer.subarray(0, read));
    }
  } finally {
    fs.closeSync(fd);
  }
  return hash.digest("hex");
}

/** Тело раздела версии: от заголовка `# vX.Y.Z` до следующего заголовка версии. */
function versionBody(lines, tag) {
  const start = lines.findIndex(
    (line) => line.trim() === `# ${tag}` || line.trim() === `## ${tag}`
  );
  if (start < 0) fail(`CHANGELOG.md has no section ${tag}`);
  let end = lines.length;
  for (let i = start + 1; i < lines.length; i += 1) {
    if (/^#{1,2}\s+v\d+\.\d+\.\d+/.test(lines[i])) {
      end = i;
      break;
    }
  }
  const body = lines.slice(start + 1, end).join("\n").trim();
  if (!body) fail(`CHANGELOG.md section ${tag} is empty`);
  return body;
}

const [rootArg, tag, runId, imageArg] = process.argv.slice(2);
if (!rootArg || !tag || !runId || !imageArg) {
  fail("usage: node scripts/24_release_notes.mjs <root> <tag> <run-id> <image>");
}
const root = path.resolve(rootArg);
const image = path.resolve(imageArg);
for (const file of [path.join(root, "CHANGELOG.md"), image]) {
  if (!fs.existsSync(file)) fail(`file not found: ${file}`);
}
if (!/^\d+$/.test(runId)) fail(`run id is not a number: ${runId}`);

const name = path.basename(image);
const size = fs.statSync(image).size;
const sum = sha256(image);

const sidecar = `${image}.sha256`;
if (!fs.existsSync(sidecar)) fail(`checksum file not found: ${sidecar}`);
const expected = fs.readFileSync(sidecar, "utf8").trim().split(/\s+/)[0];
if (expected.toLowerCase() !== sum) {
  fail(`checksum mismatch: file ${sum}, sidecar ${expected}`);
}

const commit = (name.match(/[0-9a-f]{7}/) || [""])[0];
if (!commit) fail(`image name has no 7-character commit: ${name}`);

const body = versionBody(fs.readFileSync(path.join(root, "CHANGELOG.md"), "utf8").split(/\r?\n/), tag);
if (!body.split(/\r?\n/).some((line) => line.trim() === MARKER)) {
  fail(`CHANGELOG.md section ${tag} has no ${MARKER}`);
}

const artifacts = [
  `- Файл: \`${name}\`, \`${size}\` байт`,
  `- Контрольная сумма SHA256: \`${sum}\``,
  `- Прогон-источник: \`#${runId}\`, коммит \`${commit}\``,
].join("\n");

const notes = body
  .split(/\r?\n/)
  .map((line) => (line.trim() === MARKER ? artifacts : line))
  .join("\n");

console.log(notes);
console.log("");
console.log(`Source-Run: ${runId}`);
