// The App Store Connect API calls the TestFlight scripts share. No dependencies: it holds the signing key.
import { sign } from "node:crypto";

const BUNDLE_ID = "net.rbrtr.blinkengraphs";

export const query = (o) => new URLSearchParams(o);

export const keyFromEnv = () => ({ key_id: process.env.KEY_ID, issuer_id: process.env.ISSUER_ID, key: process.env.KEY_P8 });

function token({ key_id, issuer_id, key }) {
  const part = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const head = `${part({ alg: "ES256", kid: key_id, typ: "JWT" })}.${part({
    iss: issuer_id, exp: Math.floor(Date.now() / 1000) + 600, aud: "appstoreconnect-v1",
  })}`;
  return `${head}.${sign("sha256", Buffer.from(head), { key, dsaEncoding: "ieee-p1363" }).toString("base64url")}`;
}

/** Apple's own sentences where the reply has them. */
function reason(body) {
  try {
    return JSON.parse(body).errors.map((e) => e.detail ?? e.title).join(" ");
  } catch {
    return body;
  }
}

/** `call(method, path, data)` returns the reply's `data`, and throws on a refusal. */
export function connect(key, url = "https://api.appstoreconnect.apple.com") {
  return async (method, path, data) => {
    const r = await fetch(`${url}/v1/${path}`, {
      method,
      headers: { Authorization: `Bearer ${token(key)}`, "Content-Type": "application/json" },
      body: data && JSON.stringify({ data }),
    });
    const body = await r.text();
    if (!r.ok) throw new Error(`${method} ${path.split("?")[0]}: ${r.status} ${reason(body)}`);
    return body ? JSON.parse(body).data : undefined;
  };
}

export async function findApp(call) {
  const app = (await call("GET", `apps?${query({ "filter[bundleId]": BUNDLE_ID })}`)).find((a) => a.attributes.bundleId === BUNDLE_ID);
  if (!app) throw new Error(`No app ${BUNDLE_ID}`);
  return app;
}

/** The newest build of a version on one platform. */
export async function findBuild(call, app, platform, version) {
  const [build] = await call("GET", `builds?${query({
    "filter[app]": app.id, "filter[preReleaseVersion.version]": version,
    "filter[preReleaseVersion.platform]": platform.api, sort: "-uploadedDate", limit: 1,
  })}`);
  if (!build) throw new Error(`No ${platform.name} build of ${version}`);
  return build;
}
