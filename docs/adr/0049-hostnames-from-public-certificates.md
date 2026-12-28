# 49. Hostnames from public certificates

**Status:** accepted; adds a card to the Domain view of [ADR 0038](0038-the-target-has-three-views.md), by the spec's `rules/certificate-names.md`. iPhone and iPad only.

The owner wants the hostnames under a domain that public certificates name, each with its newest certificate's issuer and expiry.

- **Read by the kit's `CertificateNames`.** The files are on the first server of ours the app contacts, so `PRIVACY.md` and the README name it.
- **`URLSession` reads it**, unlike a stranger's web server (ADR 0047), with a limit on each body. What the files hold is still a stranger's: the kit checks every count, and the card draws names and issuers through `printable`.
- **Asked when Domain is opened**, for the domain and not the typed name. That is up to four requests for each of up to three files, about 100 KB for most domains and more for the largest.
- **The card says what the list isn't:** complete, or proof that a name is in use.
- **50 names at a time**, with a button for the next, for the reason TXT records have one. A domain with more than the app reads says so.
- **A name without its certificate** says "seen" and the day, since nothing is known of its expiry.
