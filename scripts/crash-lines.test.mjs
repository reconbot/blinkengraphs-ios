import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { describe, machUUID, payloads, symbolFiles } from "./crash-lines.mjs";

const ID = "39EDEB13-9908-3594-8AFA-5BAB74AFC8F0";

/** The least of a Mach-O file that has a build ID: a header, a command to step over, then LC_UUID. */
function program(id = ID) {
  const bytes = Buffer.alloc(32 + 16 + 24);
  bytes.writeUInt32LE(0xfeedfacf, 0);
  bytes.writeUInt32LE(2, 16);
  bytes.writeUInt32LE(0x2, 32);
  bytes.writeUInt32LE(16, 36);
  bytes.writeUInt32LE(0x1b, 48);
  bytes.writeUInt32LE(24, 52);
  Buffer.from(id.replaceAll("-", ""), "hex").copy(bytes, 56);
  return bytes;
}

const frame = (offsetIntoBinaryTextSegment, ...subFrames) => ({ binaryName: "Blinkengraphs", binaryUUID: ID, offsetIntoBinaryTextSegment, subFrames });
const crash = (...callStacks) => ({
  crashDiagnostics: [{ callStackTree: { callStacks }, diagnosticMetaData: { appVersion: "5.2.0", appBuildVersion: "9", osVersion: "iPhone OS 27", deviceType: "iPhone17,1", signal: 5 } }],
});

test("finds each payload in a debug report", () => {
  const text = `app 5.2.0 (9)\n== not a payload\n\n== a-crash.json\n${JSON.stringify(crash(), null, 2)}\n\n== b-hang.json\n{"hangDiagnostics":[]}`;
  assert.deepEqual(payloads(text).map((p) => p.name), ["a-crash.json", "b-hang.json"]);
  assert.deepEqual(payloads(text)[0].payload, crash());
});

test("reads a payload saved by itself, and finds none in a plain report", () => {
  assert.equal(payloads(JSON.stringify(crash())).length, 1);
  assert.equal(payloads("app 5.2.0 (9)\nAll clear").length, 0);
});

test("ties a dSYM to its build", () => {
  assert.equal(machUUID(program()), ID);
  assert.equal(machUUID(Buffer.from("not a program")), undefined);
  const folder = mkdtempSync(join(tmpdir(), "dsyms-"));
  const inside = join(folder, "Blinkengraphs.app.dSYM/Contents/Resources/DWARF");
  mkdirSync(inside, { recursive: true });
  writeFileSync(join(inside, "Blinkengraphs"), program());
  assert.deepEqual([...symbolFiles(folder)], [[ID, join(inside, "Blinkengraphs")]]);
});

test("names the lines of the thread that crashed, a caller's by its call", () => {
  const asked = [];
  const text = describe({ name: "a", payload: crash({ callStackRootFrames: [frame(1)] }, { threadAttributed: true, callStackRootFrames: [frame(16, frame(32))] }) },
    new Map([[ID, "symbols"]]), (file, address) => { asked.push([file, address]); return ["Mail.swift:12:3  send()"]; });
  assert.deepEqual(asked, [["symbols", 0x100000010], ["symbols", 0x10000001f]]);
  assert.match(text, /crash: 5\.2\.0 \(9\)[^]*signal: 5[^]*0 Blinkengraphs \+ 16\n {8}Mail\.swift:12:3/);
});

test("says when the symbols are another build's", () => {
  const text = describe({ name: "a", payload: crash({ callStackRootFrames: [frame(16)] }) }, new Map([["OTHER", "symbols"]]), () => assert.fail("looked up"));
  assert.match(text, new RegExp(`no symbols for this build, ${ID}`));
});
