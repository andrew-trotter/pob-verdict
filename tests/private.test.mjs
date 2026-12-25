// The check that keeps player data out of this public repository. Samples are put together here, so that this file
// does not itself look private.
import { test } from "node:test";
import assert from "node:assert/strict";
import zlib from "node:zlib";
import { hash, publicEmail, scanFile, scanText } from "../scripts/check-private.mjs";

const kinds = (text, opts) => scanText(text, opts).map((f) => f.kind);
const tag = "PathOf" + "Building2";
const stats = Array.from({ length: 4 }, (_, i) => `<Player${"Stat"} stat="S${i}" value="${i}"/>`).join("\n");
const save = `<${tag}><Build level="1">${stats}</Build></${tag}>`;
const code = zlib.deflateSync(save.repeat(3)).toString("base64").replace(/\+/g, "-").replace(/\//g, "_");

test("builds are found in every form", () => {
  assert.deepEqual(kinds(`a build: ${code} here`), ["Path of Building code"]);
  assert.deepEqual(kinds(`x\n${save}`), ["Path of Building save"]);
  assert.equal(scanText(`x\n${save}`)[0].line, 2);
  assert.deepEqual(kinds("see https://pobb" + ".in/Zz9Yy8Xx7"), ["link to a build"]);
  assert.deepEqual(kinds("https://poe" + ".ninja/poe2/builds/league/character/acc/name"), ["player's profile"]);
  assert.deepEqual(kinds("Unique" + " ID: " + "0a".repeat(32)), ["item copied from the game or a build"]);
  for (const f of ["x.build", "a/b.pob2", "builds/mine.xml"]) assert.equal(scanFile(f, Buffer.from("x"))[0].kind, "build file");
  assert.match(scanFile("docs/shot.png", Buffer.from([0]))[0].kind, /image/);
});

test("names, addresses, paths and cookies are found", () => {
  assert.deepEqual(kinds("mail someone" + "@mail.test"), ["email address"]);
  assert.deepEqual(kinds("/ho" + "me/someone/x and C:\\Us" + "ers\\someone"), ["home folder path", "home folder path"]);
  assert.deepEqual(kinds("192." + "168.1.20 box.tail1." + "ts.net"), ["private network address", "private network address"]);
  assert.deepEqual(kinds("POE" + "SESSID=" + "ab".repeat(16)), ["session cookie"]);
  assert.deepEqual(kinds("I play MyHero", { terms: ["myhero"] }), ["name listed in private-terms.txt"]);
  assert.ok(scanFile("docs/myhero.md", Buffer.from("x"), { terms: ["MyHero"] }).length);
});

test("ordinary text and code pass, and an exception is by exact content", () => {
  assert.deepEqual(kinds(`C:\\Users\\you, a@users.noreply.github.com, PoB 0.28.1, <${tag}><Build level="90"/></${tag}>, ${"A".repeat(300)}`), []);
  assert.deepEqual(kinds(code, { allow: new Set([hash(code.replace(/=+$/, ""))]) }), []);
  assert.ok(publicEmail("1+x@users.noreply.github.com") && !publicEmail("x" + "@gmail.com"));
});
