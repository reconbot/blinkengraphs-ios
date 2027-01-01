#if DEBUG && os(iOS)
import Foundation
import Lookups

/// Screenshots only: a brand logo and the certificate for it, both made up by `scripts/bimi-fixtures.py`.
enum PreviewLogo {
    static let record = "v=BIMI1; l=https://example.com/logo.svg; a=https://example.com/logo.pem"

    /// Read by the rules, on a day the certificate was valid. No issuer in the app signed it, so that part is assumed.
    static func reading(dmarc: DMARC.Reading, ask: Ask) async -> BIMI.Reading {
        let tools = BIMI.Tools(fetch: { .data(Data(($0.hasSuffix(".svg") ? svg : certificates).utf8)) }, revocationList: { _ in nil },
                               unzip: { _ in Data(svg.utf8) }, holds: { _, _ in true }, signed: { _, _ in true })
        return await BIMI.read("example.com", dmarc: dmarc, now: Date(timeIntervalSince1970: 1_780_272_000), ask: ask, tools: tools)
    }

    private static let svg = #"<svg version="1.2" baseProfile="tiny-ps" viewBox="0 0 9 9" xmlns="http://www.w3.org/2000/svg"><title>Example</title><rect width="9" height="9" fill="teal"/><circle cx="4" cy="4" r="2" fill="white"/></svg>"#

    private static let certificates = """
    -----BEGIN CERTIFICATE-----
    MIIDLzCCAtSgAwIBAgICAMgwCgYIKoZIzj0EAwIwGDEWMBQGA1UECgwNRXhhbXBs
    ZSBUcnVzdDAeFw0yNTAxMDEwMDAwMDBaFw0yNzAxMDEwMDAwMDBaMDkxFjAUBgNV
    BAoMDUV4YW1wbGUsIEluYy4xHzAdBgorBgEEAYOeXwENDA9SZWdpc3RlcmVkIE1h
    cmswWTATBgcqhkjOPQIBBggqhkjOPQMBBwNCAARWEYplNcYC5AasSKJq/p20JMG6
    tmhJX1V9KnM7h6TdIBWpHedmZkz5L2PsVECYlZKm2DcV9V9esMFp1Xh9uTdto4IB
    6zCCAecwFgYDVR0RBA8wDYILZXhhbXBsZS5jb20wLgYDVR0fBCcwJTAjoCGgH4Yd
    aHR0cDovL2NybC5leGFtcGxlL2lzc3Vlci5jcmwwEwYDVR0lBAwwCgYIKwYBBQUH
    Ax8wggFyBggrBgEFBQcBDASCAWQwggFgooIBXKCCAVgwggFUMIIBUDCCAUwWDWlt
    YWdlL3N2Zyt4bWwwMTAvMAsGCWCGSAFlAwQCAQQg8x8qzXb9QkjnMnWf5K9ycl9H
    9kqUHLbk4f/BDb8iNYMwggEGFoIBAmRhdGE6aW1hZ2Uvc3ZnK3htbDtiYXNlNjQs
    SDRzSUFBQUFBQUFDL3pXTnpRckNNQkNFWDJYWnUwMnNYaXBKRDRKM1g2SEd0VmxJ
    ZjBpV3BuMTcwNHFubVlHUCtVeGFlbGdvSnA1R2krZXFSbmgxaVo1eCtuQWdpOExq
    ZHBvVHdzS1U3OU5xVVlPR0JocUVkUWhqc3VoRjVwdFNPZWNxWDZvcDlxcldXcXZ5
    aTYwUmxrRHRZKzJHT1pCUnYya2lPWUhNYi9FV3k1RW43cjBjdFVoRGtWSVhVTFhH
    Y1hTQndCWHJGY0Z0UjBTTDlSL01ub1YyY3RlMVg4SHJ4eExNQUFBQTASBgorBgEE
    AdZ5AgQCBAQEAgAAMAoGCCqGSM49BAMCA0kAMEYCIQDW4k0ke2Mqrg7XUalqMRe7
    ZOefsP0BK3SEwFFBumfvzAIhAO6z/lfSD+BhWIasspdsZ5fLvrxiBU6jEppkgVlu
    v19U
    -----END CERTIFICATE-----
    -----BEGIN CERTIFICATE-----
    MIIBdTCCARqgAwIBAgIBAjAKBggqhkjOPQQDAjAXMRUwEwYDVQQKDAxFeGFtcGxl
    IFJvb3QwHhcNMjUwMTAxMDAwMDAwWhcNNDAwMTAxMDAwMDAwWjAYMRYwFAYDVQQK
    DA1FeGFtcGxlIFRydXN0MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEqFa0jVAh
    r8GBNJNAy48sYQYpLZGLNGaLwLaIzrbublO9W+lVnSFe8/CNX+LKjd9YwG8C0nuW
    RzYXkVTp8mP5B6NWMFQwDwYDVR0TAQH/BAUwAwEB/zAsBgNVHR8EJTAjMCGgH6Ad
    hhtodHRwOi8vY3JsLmV4YW1wbGUvcm9vdC5jcmwwEwYDVR0lBAwwCgYIKwYBBQUH
    Ax8wCgYIKoZIzj0EAwIDSQAwRgIhANkRaI/ihs/yC/SvXWf0HA5e5tCsZ2mhp3KE
    UHFDlRm5AiEAwSnnRze/yfHpGrFcnfjtUBhkbs/Zf4fsEZva+WwbfEc=
    -----END CERTIFICATE-----
    """
}
#endif
