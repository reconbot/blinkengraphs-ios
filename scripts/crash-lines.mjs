// Names the lines of code in a debug report's crash and hang reports (docs/adr/0053).
// Usage: crash-lines.mjs <debug report, or one MetricKit .json> <folder with that build's dSYMs>
// Needs llvm-symbolizer, which the swift.org toolchain has, on PATH.
import { execFileSync } from "node:child_process";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

/** An app's code is linked to start at 4 GB, and MetricKit counts from there. */
const TEXT = 0x100000000;

/** The MetricKit payloads in a report: each is under a line `== <name>.json` (SettingsView.swift), or is the whole file. */
export function payloads(text) {
  if (text.trimStart().startsWith("{")) return [{ name: "report", payload: JSON.parse(text) }];
  return [...text.matchAll(/^== (\S+\.json)\n([^]*?)(?=\n\n== \S+\.json\n|$(?![^]))/gm)]
    .map(([, name, json]) => ({ name, payload: JSON.parse(json) }));
}

/** A 64-bit Mach-O file's build ID, from its LC_UUID (0x1b): what ties a program to its symbols. */
export function machUUID(bytes) {
  if (bytes.length < 32 || bytes.readUInt32LE(0) !== 0xfeedfacf) return undefined;
  for (let i = 0, at = 32; i < bytes.readUInt32LE(16); i++, at += bytes.readUInt32LE(at + 4)) {
    if (bytes.readUInt32LE(at) === 0x1b) {
      return bytes.toString("hex", at + 8, at + 24).replace(/^(.{8})(.{4})(.{4})(.{4})/, "$1-$2-$3-$4-").toUpperCase();
    }
  }
}

/** Build ID to symbol file, for every dSYM under a folder. */
export function symbolFiles(folder) {
  const files = readdirSync(folder, { recursive: true, withFileTypes: true })
    .filter((f) => f.isFile() && f.parentPath.endsWith(join("Resources", "DWARF")))
    .map((f) => join(f.parentPath, f.name));
  return new Map(files.map((f) => [machUUID(readFileSync(f)), f]));
}

/** A stack's frames, innermost first: MetricKit nests each caller in `subFrames`. */
function* frames(list = [], depth = 0) {
  for (const f of list) {
    yield { ...f, depth };
    yield* frames(f.subFrames, depth + 1);
  }
}

function symbolize(file, address) {
  const out = execFileSync("llvm-symbolizer", [`--obj=${file}`, "--functions", "--inlining", `0x${address.toString(16)}`], { encoding: "utf8" });
  const lines = out.trim().split("\n");
  const named = [];
  // SwiftUI's names run to thousands of characters.
  for (let i = 0; i + 1 < lines.length; i += 2) named.push(`${lines[i + 1].replace(/.*\//, "")}  ${demangle(lines[i]).slice(0, 160)}`);
  return named;
}

function demangle(name) {
  try {
    return execFileSync("swift-demangle", ["--simplified", "--compact"], { encoding: "utf8", input: name }).trim();
  } catch {
    return name;
  }
}

export function describe({ name, payload }, files, lookUp = symbolize) {
  const out = [`== ${name}`];
  for (const [kind, reports] of Object.entries(payload)) {
    if (!kind.endsWith("Diagnostics") || !Array.isArray(reports)) continue;
    for (const { diagnosticMetaData: meta = {}, callStackTree: tree = {} } of reports) {
      const { appVersion, appBuildVersion, osVersion, deviceType, ...rest } = meta;
      out.push("", `${kind.replace(/Diagnostics$/, "")}: ${appVersion} (${appBuildVersion}), ${osVersion}, ${deviceType}`);
      for (const key of ["exceptionType", "exceptionCode", "signal", "terminationReason", "virtualMemoryRegionInfo", "hangDuration"]) {
        if (rest[key] !== undefined) out.push(`  ${key}: ${rest[key]}`);
      }
      const stacks = tree.callStacks ?? [];
      // A crash names the thread that crashed; the others are only waiting.
      const blamed = stacks.filter((s) => s.threadAttributed);
      for (const stack of blamed.length ? blamed : stacks) {
        out.push("  thread");
        for (const f of frames(stack.callStackRootFrames)) {
          out.push(`    ${f.depth} ${f.binaryName} + ${f.offsetIntoBinaryTextSegment}`);
          const file = files.get(f.binaryUUID?.toUpperCase());
          if (file) {
            // Every frame but the first is where a call returns to, which can be the next line.
            const address = TEXT + f.offsetIntoBinaryTextSegment - (f.depth ? 1 : 0);
            out.push(...lookUp(file, address).map((l) => `        ${l}`));
          } else if (f.binaryName === "Blinkengraphs") {
            out.push(`        no symbols for this build, ${f.binaryUUID}`);
          }
        }
      }
    }
  }
  return out.join("\n");
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  const [report, folder] = process.argv.slice(2);
  if (!folder) {
    console.error("usage: crash-lines.mjs <debug report> <folder of dSYMs>");
    process.exit(2);
  }
  const found = payloads(readFileSync(report, "utf8"));
  if (!found.length) console.log("No crash or hang reports in this file.");
  const files = symbolFiles(folder);
  for (const p of found) console.log(describe(p, files) + "\n");
}
