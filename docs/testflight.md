# TestFlight

Each release sends an iPhone/iPad build and an Apple TV build to TestFlight ([ADR 0027](adr/0027-testflight-from-ci.md)). Nothing else is sent. To retry a release whose upload failed, run [the testflight workflow](https://github.com/reconbot/blinkengraphs-ios/actions/workflows/testflight.yml) from `main` with its tag. Until `APPLE_TEAM_ID` is set, nothing is sent.

## Setup, once

The Account Holder does these in order.

1. **Bundle ID.** [Register an App ID](https://developer.apple.com/account/resources/identifiers/list): type App, explicit, `net.rbrtr.blinkengraphs`, with **Access Wi-Fi Information** ticked ([ADR 0040](adr/0040-the-wi-fi-networks-name.md)). For an App ID that exists, open it in the list, tick it and save.
2. **App record.** In [App Store Connect](https://appstoreconnect.apple.com/apps), accept any agreement waiting in Business, then + → New App. Tick **iOS and tvOS**, pick that bundle ID, and use any SKU, such as `blinkengraphs`.
3. **Internal testers.** In the app's TestFlight tab, add an Internal Testing group with **Enable automatic distribution** on, and add yourself.
4. **API key.** In [Users and Access → Integrations](https://appstoreconnect.apple.com/access/integrations/api), generate a Team Key with the **Admin** role, which cloud signing needs. Download the `.p8`: Apple offers it once. Note the Key ID and the Issuer ID.
5. **GitHub environment.** In [Settings → Environments](https://github.com/reconbot/blinkengraphs-ios/settings/environments), create `publish`. Under Deployment branches and tags choose Selected branches and tags, and add `main`. Then add its secrets:

   | Secret | Value |
   |---|---|
   | `ASC_KEY_ID` | the Key ID |
   | `ASC_ISSUER_ID` | the Issuer ID |
   | `ASC_KEY_P8` | the whole text of the `.p8` file |

6. **Team ID.** In [Settings → Variables](https://github.com/reconbot/blinkengraphs-ios/settings/variables/actions), add the repository variable `APPLE_TEAM_ID`, from [Membership details](https://developer.apple.com/account#MembershipDetailsCard). This turns uploads on.
7. **Try it.** Merge the open release PR, or run the workflow with an existing release's tag (v4.9.0 or later).

## Outside testers

1. In TestFlight, fill in Test Information and add an External Testing group. The Privacy Policy URL is `https://github.com/reconbot/blinkengraphs-ios/blob/main/PRIVACY.md`. App Store Connect's Apple TV Privacy Policy field takes text, not a link ([Apple](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/)): paste `PRIVACY.md`.
2. Set the repository variable `TESTFLIGHT_EXTERNAL_GROUP` to the group's name, spelled exactly: a name that matches no group is ignored.

Each later build goes to that group and to TestFlight App Review. The first gets a full review.

## When it fails

- **The provisioning profile doesn't include the `com.apple.developer.networking.wifi-info` entitlement:** the App ID lacks Access Wi-Fi Information (step 1).
- **"You haven't been given access to cloud-managed distribution certificates":** the API key isn't Admin. A key's role can't be changed; generate another.
- **"Couldn't find app":** the app record is missing, or has another bundle ID.
- **Only the Apple TV upload fails:** tvOS may be missing from the app record ([add a platform](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-platforms/)).
