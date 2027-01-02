import assert from "node:assert/strict";
import { generateKeyPairSync } from "node:crypto";
import { createServer } from "node:http";
import { test } from "node:test";
import { platforms } from "./test-notes.mjs";
import { publish } from "./testers.mjs";

/** A stand-in for App Store Connect that keeps state as Apple does; `change` alters it before the run. */
async function apple(change = {}) {
  const a = {
    state: "READY_FOR_BETA_SUBMISSION", autoNotify: false, inGroup: false, testers: 1, sticks: true, writes: [],
    groups: [{ id: "g", attributes: { name: "Testers", isInternalGroup: false, publicLinkEnabled: false } }],
    localizations: [{ attributes: { locale: "en-US", description: "Network checks", feedbackEmail: "a@example.com" } }],
    review: { contactFirstName: "A", contactLastName: "B", contactPhone: "1", contactEmail: "a@example.com" },
    ...change,
  };
  const server = createServer(async (req, res) => {
    let sent = "";
    for await (const chunk of req) sent += chunk;
    const data = sent && JSON.parse(sent).data;
    const { pathname, searchParams } = new URL(req.url, "http://x");
    const route = `${req.method} ${pathname.replace("/v1/", "")}`;
    const reply = (status, body) => res.writeHead(status).end(body && JSON.stringify(body));
    if (req.method !== "GET") a.writes.push(route);
    switch (route) {
      case "GET apps": return reply(200, { data: [{ id: "1", attributes: { bundleId: "net.rbrtr.blinkengraphs", primaryLocale: "en-US" } }] });
      case "GET builds": {
        const listed = !searchParams.has("filter[betaGroups]") || a.inGroup;
        return reply(200, { data: listed ? [{ id: "b", attributes: { version: "7" } }] : [] });
      }
      case "GET builds/b/buildBetaDetail": return reply(200, { data: { id: "d", attributes: { externalBuildState: a.state, autoNotifyEnabled: a.autoNotify } } });
      case "GET betaGroups": return reply(200, { data: a.groups });
      case "GET betaTesters": return reply(200, { data: Array(a.testers).fill({ id: "t" }) });
      case "GET apps/1/betaAppLocalizations": return reply(200, { data: a.localizations });
      case "GET apps/1/betaAppReviewDetail": return reply(200, { data: { id: "r", attributes: a.review } });
      case "PATCH buildBetaDetails/d": a.autoNotify = data.attributes.autoNotifyEnabled; return reply(200, { data });
      case "POST betaAppReviewSubmissions":
        if (a.refuse) return reply(422, { errors: [{ detail: a.refuse }] });
        assert.equal(data.relationships.build.data.id, "b");
        if (a.sticks) a.state = "WAITING_FOR_BETA_REVIEW";
        return reply(201, { data: { id: "s" } });
      case "POST betaGroups/g/relationships/builds":
        assert.deepEqual(data, [{ type: "builds", id: "b" }]);
        a.inGroup = true;
        return reply(204);
      default: return reply(404, { errors: [{ detail: route }] });
    }
  });
  await new Promise((ready) => server.listen(0, "127.0.0.1", ready));
  const { privateKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });
  const key = { key_id: "k", issuer_id: "i", key: privateKey.export({ type: "pkcs8", format: "pem" }) };
  a.go = (options) => publish(platforms[0], "5.4.0", "Testers", key, { url: `http://127.0.0.1:${server.address().port}`, wait: 1, tries: 3, ...options })
    .finally(() => server.close());
  return a;
}

test("a new build is submitted for review, joins the group and will notify its testers", async () => {
  const a = await apple();
  const { line, warnings } = await a.go();
  assert.equal(a.state, "WAITING_FOR_BETA_REVIEW");
  assert.ok(a.inGroup && a.autoNotify);
  assert.equal(line, "iPhone and iPad 5.4.0 (7): waiting for TestFlight App Review");
  assert.deepEqual(warnings, []);
});

test("running it again changes nothing", async () => {
  const a = await apple({ state: "IN_BETA_TESTING", inGroup: true, autoNotify: true });
  assert.match((await a.go()).line, /: testers have it$/);
  assert.deepEqual(a.writes, []);
});

test("a build already in review still joins the group", async () => {
  const a = await apple({ state: "IN_BETA_REVIEW" });
  await a.go();
  assert.ok(a.inGroup && !a.writes.includes("POST betaAppReviewSubmissions"));
});

test("a check changes nothing", async () => {
  const a = await apple();
  assert.match((await a.go({ checkOnly: true })).line, /: ready to submit$/);
  assert.deepEqual(a.writes, []);
});

test("missing Test Information is named, and nothing is submitted", async () => {
  const a = await apple({ localizations: [{ attributes: { locale: "en-US", description: " " } }], review: { contactFirstName: "A", contactLastName: "B", contactEmail: "a@example.com" } });
  await assert.rejects(a.go(), /Test Information lacks Beta App Description, Feedback Email, contact phone/);
  assert.deepEqual(a.writes, []);
});

test("a group must match by name and be external", async () => {
  for (const attributes of [{ name: "Testers 2", isInternalGroup: false }, { name: "Testers", isInternalGroup: true }]) {
    const a = await apple({ groups: [{ id: "g", attributes }] });
    await assert.rejects(a.go(), /No external group named Testers/);
    assert.deepEqual(a.writes, []);
  }
});

test("a build that can't go out says why", async () => {
  for (const [state, why] of [["EXPIRED", /expired/], ["BETA_REJECTED", /rejected/], ["PROCESSING", /still processing/], ["MISSING_EXPORT_COMPLIANCE", /export compliance/], ["NEW_STATE", /NEW_STATE/]]) {
    const a = await apple({ state });
    await assert.rejects(a.go(), why);
    assert.deepEqual(a.writes, []);
  }
});

test("an expired build is only a line in the nightly check", async () => {
  const a = await apple({ state: "EXPIRED" });
  assert.match((await a.go({ nightly: true })).line, /: it has expired/);
  assert.deepEqual(a.writes, []);
});

test("the nightly check submits a new build, and still fails on a rejected one", async () => {
  const a = await apple();
  await a.go({ nightly: true });
  assert.ok(a.inGroup && a.state === "WAITING_FOR_BETA_REVIEW");
  await assert.rejects((await apple({ state: "BETA_REJECTED" })).go({ nightly: true }), /rejected/);
});

test("Apple's refusal is passed on, and a submission that doesn't stick fails", async () => {
  await assert.rejects((await apple({ refuse: "Another build is in review." })).go(), /Another build is in review\./);
  await assert.rejects((await apple({ sticks: false })).go(), /still ready to submit/);
});

test("a group nobody can be in is a warning, unless it has a public link", async () => {
  assert.match((await (await apple({ testers: 0 })).go()).warnings[0], /no testers and no public link/);
  const groups = [{ id: "g", attributes: { name: "Testers", isInternalGroup: false, publicLinkEnabled: true } }];
  assert.deepEqual((await (await apple({ testers: 0, groups })).go()).warnings, []);
});
