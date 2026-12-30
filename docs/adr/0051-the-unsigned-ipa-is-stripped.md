# The unsigned IPA is stripped

**Status:** accepted

`xcodebuild build` doesn't strip; an archive does. So the program in `blinkengraphs-unsigned.ipa` was 9.1 MB, about 5 MB of it symbols, where TestFlight's was 4.3 MB.

Release builds set `DEPLOYMENT_POSTPROCESSING`, as the Mac app's do (its ADR 0022). A release carries the symbols as `blinkengraphs-unsigned-symbols.zip`, because a crash report from a stripped app holds addresses; `atos -o Blinkengraphs.app.dSYM -arch arm64 -l <load address> <address>` names them. TestFlight's build has its own symbols ([ADR 0053](0053-a-crash-report-can-be-read.md)).

`scripts/check-symbols.sh` fails the build if symbols are left in or the file belongs to another build.
