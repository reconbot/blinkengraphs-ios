# 41. The Services view tries common ports and names what answers

**Status:** accepted; adds a fourth view to [ADR 0038](0038-the-target-has-three-views.md). iPhone and iPad only.

The owner asked for service discovery on the target: which services it runs and what software is behind them, as Nmap does, but for common ports and not as a port scan.

- **40 ports, plus the one in the target**, listed in `ServicePort`: registered ports people run servers on, and the defaults of common home and office software. One TCP connection each, ten at a time.
- **Only on a button.** Connecting to forty ports can look like an attack to whoever runs the host, so opening the view isn't enough, and the view says to check only a host you may test.
- **What it says decides, not its port.** The app reads the greeting, asks for the front page, or sends the protocol's own opening message. SSH on 443 is shown as SSH. A port that stays quiet is "Open", with what the port is usually for.
- **It never signs in with a name or password.** MQTT's opening is a sign-in without either, and Redis is sent `PING`; if they accept, the view warns that anyone can get in. Telnet is warned about for sending passwords unencrypted.
- **Ports 9100 and 27017 are only connected to.** A printer prints what it is sent, and MongoDB says nothing before a client commits to its protocol.
- **Certificates aren't checked here.** Routers and storage boxes sign their own, and nothing private is sent.
- **Closed and silent are told apart.** A refused connection is "Closed"; silence is "No answer", since a firewall there or this network may have dropped it. Local Network access that is off is `denied`, never silence.
- **When nearly every port is open and few identify themselves, the view says it can't tell**: a VPN or firewall on the way is accepting the connections.

## Names come from Recog, not Nmap

Nmap's `nmap-service-probes` is the better known list, but it is under the [Nmap Public Source License](https://github.com/nmap/nmap/blob/master/LICENSE), whose section 3 counts any software that reads that file as a derivative work, to be released under the same license. This app is MIT. Nothing here is copied from Nmap, its port list and probes included.

[Recog](https://github.com/rapid7/recog) is Rapid7's list, BSD 2-clause: patterns for what SSH, web, mail, FTP, MySQL, RTSP and Telnet servers say. `scripts/recog.py` turns a checkout of it into `Lookups/Sources/Lookups/Resources/recog.json`, now at commit `f1191e2`, and Recog's own examples into test data. The license ships in the app under Settings, Licenses. The rest, such as SQL Server, SMB and LDAP, is read in `Service` from each protocol's specification.

Some of Recog's patterns take ICU, the regular expressions of Apple's platforms, effectively forever on text chosen to do so, and the text is a stranger's. So a pattern gets 50 ms and a lookup 1 s.

## Limits

TCP only, so no SNMP, SIP or mDNS. A name with several addresses is tried at whichever one iOS connects to. Behind a CDN the services are the CDN's. Lookups leave by the default route, whatever connection Advanced names.
