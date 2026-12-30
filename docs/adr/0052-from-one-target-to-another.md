# 52. From one target to another

**Status:** accepted; adds to [ADR 0035](0035-one-target-on-iphone.md) and [ADR 0049](0049-hostnames-from-public-certificates.md), by the spec's `rules/target.md`. iPhone and iPad only.

The owner wants a button on every certificate name that makes it the target, and one on a subdomain that makes its domain the target.

- **An arrow at the end of the row**, since a tap on the name already copies it.
- **Every other hostname the lookups find has it too:** aliases, reverse names, name servers, mail servers, a certificate's own name and the site a front page led to. SPF includes don't: they are records and rarely hosts. Hop Trace rows don't: they have no room.
- **The domain's button is under the target box, in every view.** It takes one or a few SOA questions to the system's resolver when a subdomain becomes the target. Its room is held until they are answered, so the page doesn't move.
- **Presets don't have it:** the app opens on one, and nobody picks Cloudflare to look at its domain.
- **Nothing for a wildcard,** which names no host, nor for the target itself.
- **A name found is a stranger's** ([ADR 0047](0047-replies-are-written-by-strangers.md)), so `PingTarget.hostname` takes it only where it reads as that same host. A server can call itself `gateway`, which would otherwise lead to the person's router.
- **The view stays and the page goes to its top**, where the new target is named.
