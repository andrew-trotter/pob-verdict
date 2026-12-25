// pob_verify and pob_plan_upgrades, on an invented build.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");
const dir = fs.mkdtempSync(path.join(os.tmpdir(), "pob-exact-"));
let client;
async function call(name, args = {}) {
  const res = await client.callTool({ name, arguments: args }, undefined, { timeout: 180_000 });
  if (res.isError) return { error: res.content[0].text };
  return JSON.parse(res.content[0].text);
}
const near = (a, b, what) => assert.ok(Math.abs(a - b) <= 0.02 + 1e-5 * Math.abs(b), `${what}: ${a} is not ${b}`);
const item = (name, base, ...mods) => ({ item_text: ["Rarity: RARE", name, base, ...mods].join("\n") });
const ring = (name, ...mods) => item(name, "Sapphire Ring", ...mods);

before(async () => {
  client = new Client({ name: "exact-test", version: "0" });
  await client.connect(new StdioClientTransport({ command: process.execPath, args: [path.join(root, "src", "server.mjs")], cwd: root, stderr: "ignore",
    env: { ...process.env, POB_MCP_BUILDS_DIR: dir, POB_MCP_DATA_DIR: path.join(dir, "data") } }));
  const nb = await call("pob_new_build", { class: "Sorceress", level: 90, name: "invented" });
  assert.ok(!nb.error, nb.error);
  const ap = await call("pob_apply", { add_skill: "Fireball 20/0  1\nFire Penetration I 1/0  1", main_skill: 1, equip: [
    { ...item("Test Wand", "Withered Wand", "40% increased Spell Damage"), slot: "Weapon 1" },
    { ...ring("Plain Loop", "+50 to maximum Life", "+10% to Fire Resistance"), slot: "Ring 1" },
    { ...ring("Dull Loop", "+50 to maximum Life"), slot: "Ring 2" },
  ] });
  assert.ok(!ap.error, ap.error);
});
after(async () => {
  await client?.close();
  for (let i = 0; ; i++) try { return fs.rmSync(dir, { recursive: true, force: true }); } catch (e) { if (i > 40) throw e; await new Promise((r) => setTimeout(r, 250)); }
});

test("pob_verify gives what pob_apply then gives, and leaves the build alone", async () => {
  const { results } = await call("pob_suggest_nodes", { metric: "CombinedDPS", limit: 1 });
  const scenario = { allocate: [results[0].id], equip: [{ ...ring("Hot Loop", "30% increased Fire Damage", "+80 to maximum Life"), slot: "Ring 1" }], config: { enemyIsBoss: "None" } };
  // Opening a save again makes PoB write some defaults out: once done, the export no longer changes
  await call("pob_verify", { scenario });
  const before = (await call("pob_export")).code;
  const v = await call("pob_verify", { scenario });
  assert.ok(!v.error, v.error);
  assert.equal(v.matches_simulation, true, JSON.stringify(v.differs));
  assert.equal((await call("pob_export")).code, before);
  const ap = await call("pob_apply", scenario);
  for (const k of ["CombinedDPS", "Life", "TotalEHP"]) near(v.key_stats[k], ap.key_stats[k], k);
  await call("pob_undo");
  assert.equal((await call("pob_export")).code, before);
  assert.match((await call("pob_verify", { scenario: { equip: [{ item_text: "nonsense" }] } })).error, /./);
  assert.equal((await call("pob_export")).code, before, "a failed recheck puts the build back too");
});

test("pob_plan_upgrades finds a pair neither half of which is allowed alone", async () => {
  // The damage ring loses life; the amulet brings life and no damage: only together do they pass
  const options = [
    { label: "damage ring", price: 6, equip: [{ ...ring("Mad Loop", "60% increased Fire Damage"), slot: "Ring 1" }] },
    { label: "life amulet", price: 3, equip: [item("Kind Heart", "Gold Amulet", "+90 to maximum Life", "+30% to Fire Resistance")] },
    { label: "small ring", price: 1, equip: [{ ...ring("Warm Loop", "10% increased Fire Damage", "+50 to maximum Life", "+10% to Fire Resistance"), slot: "Ring 1" }] },
  ];
  const before = (await call("pob_export")).code;
  const p = await call("pob_plan_upgrades", { options, objective: "CombinedDPS", time_budget_s: 30 });
  assert.ok(!p.error, p.error);
  assert.deepEqual([...p.results[0].changes_made].sort(), ["damage ring", "life amulet"]);
  assert.equal(p.results[0].price, 9);
  assert.equal(p.every_pair_tried, true);
  assert.ok(p.results.every((r) => !(r.changes_made.includes("damage ring") && r.changes_made.includes("small ring"))), "one ring per slot");
  assert.equal((await call("pob_export")).code, before);
  // The number given is the one pob_verify gives
  const v = await call("pob_verify", { scenario: p.results[0].scenario });
  near(v.key_stats.CombinedDPS, p.results[0].objective_value, "CombinedDPS");
  const cheap = await call("pob_plan_upgrades", { options, objective: "CombinedDPS", budget: 5 });
  assert.deepEqual(cheap.results[0].changes_made, ["small ring"]);
  const none = await call("pob_plan_upgrades", { options: options.slice(0, 1), objective: "CombinedDPS" });
  assert.equal(none.results.length, 0); assert.ok(none.no_result); assert.ok(none.strongest_not_allowed.breaks.length);
});

test("pob_plan_upgrades mixes supports and passives within the points given", async () => {
  const p = await call("pob_plan_upgrades", { supports: 3, passives: 6, extra_points: 3, max_changes: 3, time_budget_s: 40, config: { enemyIsBoss: "Pinnacle" }, defence_tolerance_pct: 5 });
  assert.ok(!p.error, p.error);
  assert.ok(p.results.length > 0, JSON.stringify(p).slice(0, 600));
  for (const r of p.results) { assert.ok(r.gain_pct > 0); assert.ok(!r.simulation_was_off, JSON.stringify(r.simulation_was_off)); }
  for (const [i, r] of p.results.entries()) for (const s of p.results.slice(0, i)) assert.ok(s.objective_value > r.objective_value || (s.passive_points ?? 0) > (r.passive_points ?? 0), "no plan another one matches for less");
  assert.match((await call("pob_plan_upgrades", {})).error, /Nothing to combine/);
});
