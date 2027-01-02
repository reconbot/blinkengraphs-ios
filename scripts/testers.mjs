// Publishes a build already in TestFlight to an external group (docs/adr/0045, 0057).
// VERSION's iOS and tvOS builds go to GROUP; CHECK_ONLY=true reports and changes nothing.
// NIGHTLY=true is the scheduled run.
import { appendFileSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { connect, findApp, findBuild, keyFromEnv, query } from "./app-store-connect.mjs";
import { platforms } from "./test-notes.mjs";

// https://developer.apple.com/documentation/appstoreconnectapi/externalbetastate
const READY = "READY_FOR_BETA_SUBMISSION";
const going = {
  [READY]: "ready to submit",
  WAITING_FOR_BETA_REVIEW: "waiting for TestFlight App Review",
  IN_BETA_REVIEW: "in TestFlight App Review",
  BETA_APPROVED: "approved, not yet sent to testers",
  READY_FOR_BETA_TESTING: "approved, not yet sent to testers",
  IN_BETA_TESTING: "testers have it",
};
const stuck = {
  PROCESSING: "Apple is still processing it",
  PROCESSING_EXCEPTION: "Apple failed to process it",
  MISSING_EXPORT_COMPLIANCE: "it needs an export compliance answer in App Store Connect",
  IN_EXPORT_COMPLIANCE_REVIEW: "its export compliance is in review",
  EXPIRED: "it has expired; publish a newer release",
  BETA_REJECTED: "TestFlight App Review rejected it; App Store Connect has the reason under App Review",
};

async function missingInformation(call, app) {
  const localizations = await call("GET", `apps/${app.id}/betaAppLocalizations`);
  const shown = localizations.find((l) => l.attributes.locale === app.attributes.primaryLocale)?.attributes ?? {};
  const contact = (await call("GET", `apps/${app.id}/betaAppReviewDetail`))?.attributes ?? {};
  return [
    ["Beta App Description", shown.description], ["Feedback Email", shown.feedbackEmail],
    ["contact first name", contact.contactFirstName], ["contact last name", contact.contactLastName],
    ["contact phone", contact.contactPhone], ["contact email", contact.contactEmail],
  ].filter(([, value]) => !value?.trim()).map(([name]) => name);
}

/** Safe to run again: each step is skipped once Apple has it. Returns `{ line, warnings }`. */
export async function publish(platform, version, groupName, key, { url, checkOnly = false, nightly = false, wait = 10_000, tries = 6 } = {}) {
  const call = connect(key, url);
  const app = await findApp(call);
  const build = await findBuild(call, app, platform, version);
  const name = `${platform.name} ${version} (${build.attributes.version})`;
  const read = () => call("GET", `builds/${build.id}/buildBetaDetail`);

  const detail = await read();
  let state = detail.attributes.externalBuildState;
  // Builds expire after 90 days. With no newer release there is nothing to send, and it would fail every night.
  if (nightly && state === "EXPIRED") return { line: `${name}: ${stuck[state]}`, warnings: [] };
  if (!going[state]) throw new Error(`${name} can't go to testers: ${stuck[state] ?? `Apple says ${state}`}`);

  // Apple's name filter isn't documented as exact.
  const group = (await call("GET", `betaGroups?${query({ "filter[app]": app.id, "filter[name]": groupName })}`))
    .find((g) => g.attributes.name === groupName && !g.attributes.isInternalGroup);
  if (!group) throw new Error(`No external group named ${groupName}`);
  const missing = state === READY ? await missingInformation(call, app) : [];
  if (missing.length) throw new Error(`Test Information lacks ${missing.join(", ")}`);

  const warnings = [];
  const testers = await call("GET", `betaTesters?${query({ "filter[betaGroups]": group.id, limit: 1 })}`);
  if (!testers.length && !group.attributes.publicLinkEnabled) {
    warnings.push(`${groupName} has no testers and no public link, so nobody gets the build yet`);
  }

  if (!checkOnly) {
    // Without this an approved build waits for someone to press Start Testing.
    if (!detail.attributes.autoNotifyEnabled) {
      await call("PATCH", `buildBetaDetails/${detail.id}`, { type: "buildBetaDetails", id: detail.id, attributes: { autoNotifyEnabled: true } });
    }
    if (state === READY) {
      await call("POST", "betaAppReviewSubmissions", {
        type: "betaAppReviewSubmissions", relationships: { build: { data: { type: "builds", id: build.id } } },
      });
    }
    const inGroup = async () => (await call("GET", `builds?${query({ "filter[id]": build.id, "filter[betaGroups]": group.id })}`)).length > 0;
    let joined = await inGroup();
    if (!joined) await call("POST", `betaGroups/${group.id}/relationships/builds`, [{ type: "builds", id: build.id }]);
    // Apple's reads can lag its writes.
    for (let i = 0; i < tries; i++) {
      if (i) await new Promise((done) => setTimeout(done, wait));
      state = (await read()).attributes.externalBuildState;
      joined = await inGroup();
      if (joined && state !== READY) break;
    }
    if (!joined) throw new Error(`${name} did not join ${groupName}`);
    if (state === READY) throw new Error(`${name} was submitted, but Apple says it is still ready to submit`);
  }
  return { line: `${name}: ${going[state] ?? stuck[state] ?? state}`, warnings };
}

async function run() {
  const { VERSION, GROUP, CHECK_ONLY, NIGHTLY, GITHUB_STEP_SUMMARY } = process.env;
  const results = await Promise.allSettled(platforms.map((p) => publish(p, VERSION, GROUP, keyFromEnv(), { checkOnly: CHECK_ONLY === "true", nightly: NIGHTLY === "true" })));
  const done = results.filter((r) => r.status === "fulfilled").map((r) => r.value);
  const failed = results.filter((r) => r.status === "rejected").map((r) => r.reason.message.replace(/\s+/g, " "));
  const warnings = [...new Set(done.flatMap((d) => d.warnings))];
  for (const d of done) console.log(d.line);
  for (const w of warnings) console.log(`::warning::${w}`);
  for (const f of failed) console.log(`::error::${f}`);
  if (GITHUB_STEP_SUMMARY) appendFileSync(GITHUB_STEP_SUMMARY, [...done.map((d) => d.line), ...warnings, ...failed].map((l) => `- ${l}\n`).join(""));
  if (failed.length) process.exitCode = 1;
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  run().catch((e) => {
    console.log(`::error::${e.message.replace(/\s+/g, " ")}`);
    process.exitCode = 1;
  });
}
