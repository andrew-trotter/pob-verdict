#!/usr/bin/env node
// Keeps player data out of this public repository (see AGENTS.md): builds in any form, items copied from the game,
// names, addresses, paths and session cookies. It is a safety net, not a proof that a change is clean.
//   node scripts/check-private.mjs --all             every tracked file
//   node scripts/check-private.mjs --staged          what the next commit adds, and the identity it would carry
//   node scripts/check-private.mjs --message <file>  a commit message
//   node scripts/check-private.mjs --push            commits about to be pushed (git's pre-push input on stdin)
//   node scripts/check-private.mjs --range <a..b>    every commit in a range
// A finding names the file, line and kind, never the text itself, so logs do not repeat what must stay private.
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import zlib from "node:zlib";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");
const ALLOW_FILE = "scripts/private-allow.json";
export const hash = (data) => createHash("sha256").update(data).digest("hex");
export function readAllow(dir = root) {
  try { return new Set(Object.keys(JSON.parse(fs.readFileSync(path.join(dir, ALLOW_FILE), "utf8")).allowed)); } catch { return new Set(); }
}
export function privateTerms(file = process.env.POB_VERDICT_PRIVATE_TERMS || path.join(os.homedir(), ".config", "pob-verdict", "private-terms.txt")) {
  try { return fs.readFileSync(file, "utf8").split(/\r?\n/).map((l) => l.trim()).filter((l) => l && !l.startsWith("#")); } catch { return []; }
}

const BUILD_FILE = /\.(build|pob|pob2|seb1)$|(^|\/)builds?\/.*\.(xml|txt|json)$/i;
const IMAGE = /\.(png|jpe?g|webp|gif|bmp|avif|mp4|webm|mov)$/i;
const LINES = [
  ["link to a build", /\b(?:pobb\.in|pob\.codes(?:\/b)?|pastebin\.com|rentry\.(?:co|org)|poe2?db\.tw\/(?:us\/)?pob|maxroll\.gg\/poe2?\/pob|app\.solvedexile\.com\/(?:b|u|s))\/(?!raw\b)[A-Za-z0-9_-]{5,}/gi],
  ["player's profile", /\bpoe\.ninja\/[^\s"')]*\b(?:character|profile)\/[^\s"')]+|\bpathofexile\.com\/account\/view-profile\/[^\s"')]+/gi],
  ["item copied from the game or a build", /\bUnique ID: ?[0-9a-f]{32,}/gi],
  ["session cookie", /\bPOESESSID\b["']?\s*[=:]\s*["']?[0-9a-f]{16,}/gi],
  ["email address", /\b[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}\b/g, (m) => /@(users\.noreply\.github\.com|example\.(com|org)|anthropic\.com)$/i.test(m) || m === "git@github.com"],
  ["home folder path", /(?:\/Users|\/home|[A-Za-z]:\\{1,2}Users)[\\/]{1,2}([A-Za-z0-9._-]+)/g, (m, name) => /^(you|user|runner|me|name)$/i.test(name)],
  ["private network address", /\b(?:192\.168|10\.\d{1,3}|172\.(?:1[6-9]|2\d|3[01]))\.\d{1,3}\.\d{1,3}\b|\b[a-z0-9-]+\.ts\.net\b/gi],
];

// A PoB code is deflated XML in URL-safe base64: any long token that inflates to a build is one, whatever its length
function buildXml(token) {
  try {
    const raw = zlib.inflateSync(Buffer.from(token.replace(/-/g, "+").replace(/_/g, "/"), "base64"), { finishFlush: zlib.constants.Z_SYNC_FLUSH, maxOutputLength: 64 << 20 }).toString("utf8");
    return /<PathOfBuilding2?\b/.test(raw) ? raw : null;
  } catch { return null; }
}

// Findings in one text: [{ line, kind, key }] ; key is what an exception in private-allow.json would name
export function scanText(text, { allow = new Set(), terms = [] } = {}) {
  const out = [];
  const add = (index, kind, data) => { const key = hash(data); if (!allow.has(key)) out.push({ line: text.slice(0, index).split("\n").length, kind, key }); };
  for (const m of text.matchAll(/[A-Za-z0-9+/_-]{80,}={0,2}/g)) if (buildXml(m[0])) add(m.index, "Path of Building code", m[0].replace(/=+$/, ""));
  // A real save carries PoB's computed stats or an allocated tree; a short invented snippet in a test does not
  const xml = /<PathOfBuilding2?\b/.exec(text);
  if (xml && /(?:<PlayerStat\s+(?:stat|value)="[^"]*"\s+(?:stat|value)="[^"]*"\s*\/>\s*){3}|<Spec\b[^>]*\bnodes="\d+(?:,\d+){5,}/.test(text)) add(xml.index, "Path of Building save", text);
  for (const [kind, re, ok] of LINES) for (const m of text.matchAll(re)) if (!ok?.(...m)) add(m.index, kind, m[0]);
  const low = text.toLowerCase();
  for (const t of terms) { const i = low.indexOf(t.toLowerCase()); if (i >= 0) add(i, "name listed in private-terms.txt", t); }
  return out;
}

export function scanFile(name, data, opts = {}) {
  const allow = opts.allow ?? new Set(), key = hash(data), out = [];
  if (allow.has(key)) return out;
  if (BUILD_FILE.test(name)) out.push({ line: 0, kind: "build file", key });
  if (IMAGE.test(name)) out.push({ line: 0, kind: "image or video (can show a character or account name)", key });
  if (/(^|\/)\.env(\.|$)/.test(name)) out.push({ line: 0, kind: "environment file", key });
  for (const t of opts.terms ?? []) if (name.toLowerCase().includes(t.toLowerCase())) out.push({ line: 0, kind: "file name with a name listed in private-terms.txt", key: hash(name) });
  if (!data.subarray(0, 8000).includes(0)) out.push(...scanText(data.toString("utf8"), opts));
  return out;
}

const NOREPLY = /@users\.noreply\.github\.com$|^noreply@(github|anthropic)\.com$/i;
export const publicEmail = (email) => NOREPLY.test(email);

function main(argv) {
  const git = (...args) => execFileSync("git", args, { cwd: process.cwd(), maxBuffer: 1 << 30, stdio: ["pipe", "pipe", "pipe"] });
  const lines = (buf) => buf.toString("utf8").split("\0").filter(Boolean);
  const opts = { allow: readAllow(), terms: privateTerms() };
  const found = [];
  const report = (where, list) => { for (const f of list) found.push(`${where}${f.line ? ":" + f.line : ""}: ${f.kind} [${f.key.slice(0, 12)}]`); };
  const commits = (args) => {
    for (const c of git("rev-list", ...args).toString().split("\n").filter(Boolean)) {
      const short = c.slice(0, 9);
      const [author, committer, ...msg] = git("show", "-s", "--format=%ae%x00%ce%x00%an%x00%cn%x00%B", c).toString("utf8").split("\0");
      for (const e of new Set([author, committer])) if (!publicEmail(e)) found.push(`commit ${short}: its author or committer email is not a GitHub no-reply address`);
      report(`commit ${short} message`, scanText(msg.join("\n"), opts));
      for (const f of lines(git("diff-tree", "--root", "--no-commit-id", "-r", "-m", "--name-only", "-z", "--diff-filter=ACMRT", c))) report(`commit ${short} ${f}`, scanFile(f, git("show", `${c}:${f}`), opts));
    }
  };
  const mode = argv[0];
  if (mode === "--all") for (const f of lines(git("ls-files", "-z"))) { if (fs.existsSync(f) && fs.statSync(f).isFile()) report(f, scanFile(f, fs.readFileSync(f), opts)); }
  else if (mode === "--staged") {
    const id = git("var", "GIT_AUTHOR_IDENT").toString().match(/<([^>]*)>/)?.[1] ?? "";
    if (!publicEmail(id)) found.push("git identity: user.email is not a GitHub no-reply address, and this repository is public (see AGENTS.md)");
    for (const f of lines(git("diff", "--cached", "--name-only", "-z", "--diff-filter=ACMRT"))) report(f, scanFile(f, git("show", `:${f}`), opts));
  } else if (mode === "--message" && argv[1]) report("commit message", scanText(fs.readFileSync(argv[1], "utf8").split("\n").filter((l) => !l.startsWith("#")).join("\n"), opts));
  else if (mode === "--range" && argv[1]) commits([argv[1]]);
  else if (mode === "--push") {
    for (const l of fs.readFileSync(0, "utf8").split("\n").filter(Boolean)) {
      const [ref, local, , remote] = l.split(" ");
      report(`branch name ${"(hidden)"}`, scanText(ref, opts));
      if (/^0+$/.test(local)) continue; // a branch being deleted
      let known = !/^0+$/.test(remote);
      if (known) try { git("cat-file", "-e", remote); } catch { known = false; }
      commits([local, ...(known ? [`^${remote}`] : []), "--not", "--remotes"]); // not what upstream already published
    }
  } else { console.error("Usage: check-private.mjs --all | --staged | --message <file> | --range <a..b> | --push"); return 2; }
  if (!found.length) return 0;
  console.error(`Blocked: this repository is public, and ${found.length} thing${found.length > 1 ? "s look" : " looks"} private (AGENTS.md):\n  ${[...new Set(found)].join("\n  ")}\nRemove it. A false alarm is for the owner to allow in ${ALLOW_FILE}, by its full hash.`);
  return 1;
}
if (process.argv[1] && import.meta.url === pathToFileURL(fs.realpathSync(process.argv[1])).href) process.exit(main(process.argv.slice(2)));
