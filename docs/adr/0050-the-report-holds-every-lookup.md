# 50. The report holds every lookup

**Status:** accepted; extends the one debug report of [ADR 0035](0035-one-target-on-iphone.md) to the views of [ADR 0038](0038-the-target-has-three-views.md) and [ADR 0041](0041-services-on-common-ports.md).

A domain's registrar went missing on a bad connection and came back after a few tries. "The registry didn't answer" stood for a lost connection, a refusal and a reply the app couldn't read alike, and the report said nothing of the lookup. The owner asked for the request, the reply and what was shown, from each tool.

- **`LookupLog` keeps each request and its reply**, in memory: the newest 800, 4096 scalars of each. A failure says how far it got. Each socket logs its own, and a task-local names the view and the host it is for, so the readers in `Lookups/` don't know of it, and Apple TV, which sets none, keeps nothing.
- **Only the current target's are in the report.**
- **`Outline` writes out what each view was drawn from**, by reflection, so a new field is in the report without anyone adding it. The headline is in the words on screen; the other wordings follow from the fields.
- **"Hide addresses and names" leaves replies out.** A mail server may greet the person by address, and a registry's reply can name whoever registered the domain.
- **A reply can't pass for part of the report:** it goes through `printable` (ADR 0047) and every line is indented.
- **Lookups are tried again.** Registries, mail policies, logos and front pages are asked up to three times within the same 15 seconds, and whois twice, because one lost connection read as a registry that doesn't answer. Only silence is retried, not a refusal or a bad certificate.
