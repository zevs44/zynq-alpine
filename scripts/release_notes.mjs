#!/usr/bin/env node
/**
 * release_notes.mjs — тело заметок к выпуску для конвейера 051 release.
 *
 * Вход:  CHANGELOG.md (раздел версии), файл образа и его контрольная сумма.
 * Выход: тело релиза в stdout — раздел заметок и строка `Source-Run`
 *        до публикации (RN-004, RL-003, RT-012). Маркер
 *        `<!-- release-artifacts -->` необязателен (RN-020): если он есть,
 *        заменяется данными артефакта; остаточный маркер удаляется.
 *
 *   node scripts/release_notes.mjs . v1.0.0 <номер прогона> <файл образа>
 *
 * Проверка контрольной суммы: значение пересчитывается по файлу и сверяется
 * с файлом `.sha256` (RL-003). Сообщения об ошибках печатаются на английском
 * (WC-006), сам документ — на языке проекта (WC-007).
 */

import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";

const MARKER = "<!-- release-artifacts -->";
const CHANGELOG_FILE = "CHANGELOG.md";
const CHECKSUM_SUFFIX = ".sha256";
const RUN_LINE_PREFIX = "Source-Run: ";
const NOTES_JSON_FILE = "release_notes.json";
const COMMIT_PATTERN = /[0-9a-f]{7}/;
const VERSION_HEADING = /^#{1,2}\s+v\d+\.\d+\.\d+/;

/** Подписи строк артефакта по языку первого блока release_notes.json. */
const ARTIFACT_LABELS = {
  ru: { file: "Файл", sha256: "Контрольная сумма SHA256", run: "Прогон-источник", bytes: "байт", commit: "коммит" },
  en: { file: "File", sha256: "SHA256 checksum", run: "Source run", bytes: "bytes", commit: "commit" },
};

/** Язык блока артефактов: первый из languages в release_notes.json (ru — по умолчанию). */
function artifactLabels(root) {
  const file = path.join(root, NOTES_JSON_FILE);
  if (!fs.existsSync(file)) return ARTIFACT_LABELS.ru;
  try {
    const languages = JSON.parse(fs.readFileSync(file, "utf8")).languages || [];
    const first = languages[0] || "ru";
    return ARTIFACT_LABELS[first] || ARTIFACT_LABELS.en || ARTIFACT_LABELS.ru;
  } catch {
    return ARTIFACT_LABELS.ru;
  }
}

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
  if (start < 0) fail(`${CHANGELOG_FILE} has no section ${tag}`);
  let end = lines.length;
  for (let i = start + 1; i < lines.length; i += 1) {
    if (VERSION_HEADING.test(lines[i])) {
      end = i;
      break;
    }
  }
  const body = lines.slice(start + 1, end).join("\n").trim();
  if (!body) fail(`${CHANGELOG_FILE} section ${tag} is empty`);
  return body;
}

const [rootArg, tag, runId, imageArg] = process.argv.slice(2);
if (!rootArg || !tag || !runId || !imageArg) {
  fail("usage: node scripts/release_notes.mjs <root> <tag> <run-id> <image>");
}
const root = path.resolve(rootArg);
const image = path.resolve(imageArg);
for (const file of [path.join(root, CHANGELOG_FILE), image]) {
  if (!fs.existsSync(file)) fail(`file not found: ${file}`);
}
if (!/^\d+$/.test(runId)) fail(`run id is not a number: ${runId}`);

const name = path.basename(image);
const size = fs.statSync(image).size;
const sum = sha256(image);

const sidecar = `${image}${CHECKSUM_SUFFIX}`;
if (!fs.existsSync(sidecar)) fail(`checksum file not found: ${sidecar}`);
const expected = fs.readFileSync(sidecar, "utf8").trim().split(/\s+/)[0];
if (expected.toLowerCase() !== sum) {
  fail(`checksum mismatch: file ${sum}, sidecar ${expected}`);
}

const commit = (name.match(COMMIT_PATTERN) || [""])[0];
if (!commit) fail(`image name has no 7-character commit: ${name}`);

const body = versionBody(fs.readFileSync(path.join(root, CHANGELOG_FILE), "utf8").split(/\r?\n/), tag);

const labels = artifactLabels(root);
const artifacts = [
  `- ${labels.file}: \`${name}\`, \`${size}\` ${labels.bytes}`,
  `- ${labels.sha256}: \`${sum}\``,
  `- ${labels.run}: \`#${runId}\`, ${labels.commit} \`${commit}\``,
].join("\n");

const notes = body
  .split(/\r?\n/)
  .map((line) => (line.trim() === MARKER ? artifacts : line))
  .join("\n");

console.log(notes);
console.log("");
console.log(`${RUN_LINE_PREFIX}${runId}`);
