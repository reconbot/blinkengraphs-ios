# 58. Each card asks again

**Status:** accepted; changes how the views of [ADR 0038](0038-the-target-has-three-views.md) load. iPhone and iPad only.

On a weak connection a card says "No answer" and the only way to try again was to pull down, which threw away every answer in the view and asked for all of it. The owner asked for a button on each section that makes connections, and for a loading model that fits.

One function held each view's lookups, as a dozen tasks that started together and waited for each other, and "not asked yet" and "asking" were the same empty field. Nothing in it could be run on its own.

- **A view is a `LookupPage` of parts** (`Lookups/`, no UI and no sockets, so its rules are tested on Linux). A part names the parts whose answers it is asked with, such as the hostnames the certificate's. The page waits for those, asks first for one that went unanswered, and when a part's answer changes reads again what was made from it. `LookupStore` says only how each part is read.
- **What is on screen stays while it is asked for again,** also when the view is pulled down.
- **An answer with more gaps doesn't replace one with fewer.** A gap is a question that went unanswered. On a connection that drops half of what is sent, each try then adds to what is known. The card says when the older answer came. "There is none" is an answer, and replaces one. Where silence is what was being tested, as with a mail server, it isn't a gap.
- **Every card of lookups has the button,** not only one that failed: an answer that came can also be out of date. It is filled where something went unanswered and a spinner while asking. Cards that share a part, as "Who runs this" and "Registration" do, show it together.
- **Another target gets a new page,** so a late answer has nowhere to land, and no lookup checks for that itself.
- **Name servers and the web host's address no longer read silence as absence:** they said "None were found" and "The name has no address".

The Public Address card has the button too. The kit's `ProbeEngine` looks that up on a schedule, so there the button asks for a lookup now, and a failed one shows as it always did.

Services keeps its own "Check again", and the speed test its button. The checks, the Path and the Hop Traces ask all the time.
