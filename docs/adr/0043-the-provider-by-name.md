# 43. The internet provider goes by its name

**Status:** accepted

The Path called the provider by its first router, such as `lo0-100.example.net`, and the TV by its AS number. The owner wants to read "Verizon".

- **The AS number says who it is.** The Public Address lookup already returns it, so for most people nothing more is asked of anyone.
- **`InternetProvider` in `Lookups/` lists the common ones by brand**, because registries don't: AS701 is "Verizon Business" and AS20115 "Charter Communications", which its customers know as Spectrum. Each number was checked against its registry.
- **Any other number is asked about once**, at the registry that IANA's list names for it, over RDAP. The registry gets the number, not the public address. The company form ("LLC", "GmbH") is left out.
- **Not the router's name**, which is a private convention per provider, and **not the address's registration**, which for a business line names the customer.
- **A connection keeps its provider's name while it is down**, when nothing can be looked up and the name matters most: "Verizon is losing data".

Limits: a provider that resells another's network goes by the other's name. Through a VPN it is the VPN's network. Unknown, it stays "Provider".
