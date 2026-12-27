#!/usr/bin/env python3
"""Turns Rapid7's Recog fingerprints into the two files Lookups/ reads (docs/adr/0041).

    scripts/recog.py <a checkout of https://github.com/rapid7/recog>

Writes the patterns the app ships, and Recog's own examples for the tests.
"""
import base64
import json
import pathlib
import re
import sys
import xml.etree.ElementTree as ET

# What the app reads from a service: the Recog file that names the software behind it.
FAMILIES = {
    "ssh": "ssh_banners", "ftp": "ftp_banners", "smtp": "smtp_banners", "imap": "imap_banners",
    "pop": "pop_banners", "mysql": "mysql_banners", "http": "http_servers", "title": "html_title",
    "realm": "http_wwwauth", "rtsp": "rtsp_servers", "telnet": "telnet_banners",
}
# A nested repeat that takes ICU, the regular expressions of Apple's platforms, too long on Recog's own example.
REWRITTEN = {"(.+)* http": ".* http"}
KEPT = ["service.vendor", "service.product", "service.version", "os.vendor", "os.product", "os.version", "hw.vendor", "hw.product"]

root = pathlib.Path(__file__).resolve().parent.parent / "Lookups"
recog = pathlib.Path(sys.argv[1])
patterns, examples = {}, {}
for family, name in FAMILIES.items():
    patterns[family], examples[family] = [], []
    for i, f in enumerate(ET.parse(recog / "xml" / f"{name}.xml").getroot().iter("fingerprint")):
        pattern = f.get("pattern")
        for old, new in REWRITTEN.items():
            pattern = pattern.replace(old, new)
        entry = {"pattern": pattern}
        flags = (f.get("flags") or "").split(",")
        if "REG_ICASE" in flags:
            entry["ignoreCase"] = True
        if "REG_MULTILINE" in flags:
            entry["multiline"] = True
        # A value such as "{hw.model} Firmware" needs the values it names.
        named = {n for p in f.iter("param") if p.get("name") in KEPT for n in re.findall(r"{([^}]+)}", p.get("value") or "")}
        for p in f.iter("param"):
            if p.get("name") in KEPT or p.get("name") in named:
                # Position 0 is a fixed value; any other is a capture group.
                pos = int(p.get("pos"))
                entry.setdefault("groups" if pos else "values", {})[p.get("name")] = pos or p.get("value")
        patterns[family].append(entry)
        for e in f.iter("example"):
            text = e.text or ""
            if e.get("_encoding") == "base64":
                text = base64.b64decode(text).decode("utf-8", "replace")
            elif e.get("_filename"):
                continue
            examples[family].append({"index": i, "text": text, "expected": {k: v for k, v in e.attrib.items() if k in KEPT}})

for path, data in [("Sources/Lookups/Resources/recog.json", patterns), ("Tests/LookupsTests/Resources/recog-examples.json", examples)]:
    lines = [f' "{k}": [\n' + ",\n".join("  " + json.dumps(e, ensure_ascii=False, sort_keys=True) for e in v) + "\n ]" for k, v in data.items()]
    (root / path).write_text("{\n" + ",\n".join(lines) + "\n}\n")
