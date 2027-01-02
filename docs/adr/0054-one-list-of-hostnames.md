# 54. One list of hostnames

**Status:** accepted; replaces the card of [ADR 0049](0049-hostnames-from-public-certificates.md), by the spec's `rules/hostnames.md`. iPhone and iPad only.

The owner wants to know which names under a domain are still live, to see the names from every lookup together, and to see the services a domain publishes.

- **One list, A to Z from the domain down,** with buttons that choose by state. Groups by state were drawn too, and not chosen: only 50 names are checked at a time, so rows would move as answers came and with each 50 more.
- **The public resolvers are asked** over UDP, ten names at once. dnssd reports a missing name and a name without an address alike, and a company's own DNS knows names the internet doesn't. A network that blocks them makes every name "Can't tell".
- **The list waits for all its sources,** so no row moves. The slowest is the web server's certificate, at most 6 s.
- **A row gives up the certificate's issuer** for its state and where the name was found.
- **A row shows what DNS gave** (added January 2, 2027): the alias and the addresses, under the state, since "Live" alone hides where a name leads. At most 6 addresses are drawn and a tap copies them all. A family each on one line was shorter, but IPv6 breaks mid-address.
- **The log holds one entry for each 50 names.** Their questions would push everything else out of the report.
- **The site's certificate is read from its encoding** for its other names, as BIMI's is, since iOS has no public API for them.
- **Service records have a card of their own.** Most of their servers are at other companies, which the list leaves out.
