#!/usr/bin/env python3
"""Makes the logo certificates the BIMI tests read (docs/adr/0038), for a made-up brand.

    pip install cryptography; scripts/bimi-fixtures.py

Keys are thrown away, so a run replaces every file. The tests set their own date: 1 June 2026.
"""
import base64
import datetime
import gzip
import pathlib

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import NameOID, ObjectIdentifier

OUT = pathlib.Path(__file__).parent.parent / "Lookups/Tests/LookupsTests/BIMI"
FOR_MARKS = ObjectIdentifier("1.3.6.1.5.5.7.3.31")
SVG = (b'<svg version="1.2" baseProfile="tiny-ps" viewBox="0 0 9 9" xmlns="http://www.w3.org/2000/svg">'
       b'<title>Example</title><rect width="9" height="9" fill="teal"/><circle cx="4" cy="4" r="2" fill="white"/></svg>')
SVGZ = gzip.compress(SVG, mtime=0)


def day(year, month=1):
    return datetime.datetime(year, month, 1)


def der(tag, *parts):
    body = b"".join(parts)
    n = len(body)
    return bytes([tag]) + (bytes([n]) if n < 128 else bytes([0x82, n >> 8, n & 255])) + body


def logotype(svgz):
    digest = hashes.Hash(hashes.SHA256())
    digest.update(svgz)
    sha256 = der(0x30, bytes.fromhex("0609608648016503040201"))
    hashed = der(0x30, der(0x30, sha256, der(0x04, digest.finalize())))
    uri = der(0x30, der(0x16, b"data:image/svg+xml;base64," + base64.b64encode(svgz)))
    return der(0x30, der(0xA2, der(0xA0, der(0x30, der(0x30, der(0x30, der(0x16, b"image/svg+xml"), hashed, uri))))))


def name(organization, mark=None):
    parts = [x509.NameAttribute(NameOID.ORGANIZATION_NAME, organization)]
    if mark:
        parts.append(x509.NameAttribute(ObjectIdentifier("1.3.6.1.4.1.53087.1.13"), mark))
    return x509.Name(parts)


def certificate(subject, key, issuer, issuer_key, serial, ends, crl=None, hosts=(), extra=()):
    b = (x509.CertificateBuilder().subject_name(subject).issuer_name(issuer).public_key(key.public_key())
         .serial_number(serial).not_valid_before(day(2025)).not_valid_after(ends))
    if hosts:
        b = b.add_extension(x509.SubjectAlternativeName([x509.DNSName(h) for h in hosts]), False)
    else:
        b = b.add_extension(x509.BasicConstraints(True, None), True)
    if crl:
        point = x509.DistributionPoint([x509.UniformResourceIdentifier(crl)], None, None, None)
        b = b.add_extension(x509.CRLDistributionPoints([point]), False)
    for e in extra:
        b = b.add_extension(e, False)
    return b.sign(issuer_key, hashes.SHA256())


def revoked(issuer, key, *serials):
    b = x509.CertificateRevocationListBuilder().issuer_name(issuer).last_update(day(2026, 5)).next_update(day(2026, 7))
    for s in serials:
        b = b.add_revoked_certificate(x509.RevokedCertificateBuilder().serial_number(s).revocation_date(day(2026, 2)).build())
    return b.sign(key, hashes.SHA256()).public_bytes(serialization.Encoding.DER)


def main():
    OUT.mkdir(exist_ok=True)
    keys = [ec.generate_private_key(ec.SECP256R1()) for _ in range(3)]
    root_name, issuer_name = name("Example Root"), name("Example Trust")
    purpose = x509.ExtendedKeyUsage([FOR_MARKS])
    root = certificate(root_name, keys[0], root_name, keys[0], 1, day(2045))
    issuer = certificate(issuer_name, keys[1], root_name, keys[0], 2, day(2040), "http://crl.example/root.crl", extra=[purpose])
    logo = x509.UnrecognizedExtension(ObjectIdentifier("1.3.6.1.5.5.7.1.12"), logotype(SVGZ))
    logged = x509.UnrecognizedExtension(ObjectIdentifier("1.3.6.1.4.1.11129.2.4.2"), der(0x04, b"\0\0"))
    full = [purpose, logo, logged]
    leaves = {
        "good": ("Registered Mark", 200, day(2027), ["example.com"], full),
        "common": ("Prior Use Mark", 201, day(2027), ["default._bimi.example.com"], full),
        "expired": ("Registered Mark", 202, day(2026), ["example.com"], full),
        "revoked": ("Registered Mark", 203, day(2027), ["example.com"], full),
        "elsewhere": ("Registered Mark", 204, day(2027), ["example.net"], full),
        "web": (None, 205, day(2027), ["example.com"], []),
    }
    pem = lambda c: c.public_bytes(serialization.Encoding.PEM)
    for file, (mark, serial, ends, hosts, extra) in leaves.items():
        leaf = certificate(name("Example, Inc.", mark), keys[2], issuer_name, keys[1], serial, ends, "http://crl.example/issuer.crl", hosts, extra)
        (OUT / f"{file}.pem").write_bytes(pem(leaf) + pem(issuer) + pem(root))
    (OUT / "issuer.crl").write_bytes(revoked(issuer_name, keys[1], 203, 999))
    (OUT / "root.crl").write_bytes(revoked(root_name, keys[0]))
    (OUT / "logo.svg").write_bytes(SVG)
    (OUT / "logo.svgz").write_bytes(SVGZ)


if __name__ == "__main__":
    main()
