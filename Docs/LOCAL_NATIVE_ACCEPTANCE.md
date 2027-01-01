# Local macOS native event acceptance path

A normal local macOS application can use the public
[CGEvent](https://developer.apple.com/documentation/coregraphics/cgevent)
API, including its process-specific event posting method. Apple's
[Xcode local run guidance](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices)
does not generally require developer-account signing for a local Mac run.
[Code signing requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements)
explain why local ad-hoc signing ties an identity to a particular version.
None of this removes macOS privacy protection.

The prior independent-controller requirement is a SkyAgent design boundary,
not an Apple Developer Program requirement for this local test. The existing
controller gate and ordinary Home system allowlist remain unchanged.

## Current code, not live acceptance

`bash Scripts/run-local-native-acceptance.sh check` runs offline admission,
one-use receipt, expiry, focus, geometry, permission and stop checks and
compiles the actual native executable without launching it. No native event
has been sent by this test. The ordinary application never links this test
source.

When an operator is ready for a separate genuine acceptance, the `build`
mode creates a dedicated local test application at a fixed new path, refusing
to overwrite an existing exact candidate. It is not installed or opened
by the build script. This is a local ad-hoc test artifact, not a production
signing identity. Use only that unchanged artifact for acceptance. Any
authorization must be explicitly for that application, not inherited from
a shell or another application.

The operator can use the application's non-prompting read-only preflight,
which requires both `AXIsProcessTrusted` and `CGPreflightPostEventAccess`
to be positive before preparing an action. If negative, grant the precise
app the needed access through Apple's normal
[Accessibility settings](https://support.apple.com/guide/mac-help/allow-accessibility-apps-to-access-your-mac-mh43185/mac)
and confirm the actual runtime result; do not try to substitute terminal or
other-app trust. Screen recording is separate and would be required for
independent screen-capture visual verification, not for the own-window
event callback test.

Choose either one center click or one Space key tap in the visible synthetic
window. Prepare and explicitly confirm within eight seconds. Only the
unchanged foreground own-process target, window instance, owner point,
fresh geometry and current permission can pass. Both down/up event objects
are created before submission; the same PID receives the pair, without
global posting, arbitrary text, coordinates, target discovery or focus
transfer to another app. The view must actually receive the matching token,
operation and ordered pair at the fixed center or key, then render a marker.
A void posting result alone never constitutes success. A stopped or
uncertain attempt cannot be retried automatically; closing the app ends
the test.

This same-process window test can establish system event posting and event
reception, not a general cross-application or Windows interaction guarantee.
The next legitimate integration step after successful explicit acceptance is
a separately reviewed, user-selected own target process and fresh visual
feedback, before extending ordinary Home's empty system tool allowlist.

## First operator pass and focus correction

The latest main baseline was 8826f23. Its candidate was built and opened using
LaunchServices. The operator explicitly approved Accessibility for this exact
test app and one center-click attempt. Normal system settings and one restart
produced positive AX and event-posting preflight results.

The first candidate's window was inactive and Prepare silently returned without
sending. A small source correction moves window creation to
applicationDidFinishLaunching, makes one deferred activation request and exposes
an idle-only Activate Board button. It preserves all active/key/first-responder,
geometry and one-use checks. The original artifact was retained. The corrected
candidate 949dfe6 was built in an independent worktree and its same-scope
Accessibility entry renewed using normal UI. Its own post-restart checks passed.

The operator then prepared and confirmed the single approved center click.
The UI entered the attempted state and ended at unknown, stopped, no replay.
The marker remained red. This records one attempted down/up submission pair,
not a verified receipt or successful control. No second attempt was made.
The window was closed and the test process was confirmed exited. No user
application, screen capture, model, private data or cross-process target was used.

The original message did not distinguish receipt timeout from focus/geometry
invalidation. The exact cause is therefore unverified. A follow-up source-only
change displays that cause and matching down/up counts. It passed Swift
typechecking, but has not been rebuilt or run for another live attempt.
The next genuine trial must be separately authorized and record those counters
and cause without weakening focus checks or repeating an uncertain action.

## Window-associated mouse construction

A no-posting AppKit object probe reproduced a concrete routing difference.
Converting the former raw CGEvent mouse pair to NSEvent produced windowNumber
zero. Setting the public under-pointer window hints did not restore AppKit's
window association in that probe. An NSEvent mouse event constructed with an
explicit window number retained it after a CGEvent roundtrip.

The center-click branch now creates the two NSEvent mouse objects with the
current own window number and the center converted into that window's base
coordinates, then posts their CGEvents through the existing process-specific
boundary. Both events retain a shared event number and the attempt token.
No event is dispatched directly to the view and no AppKit-simulated receipt is
substituted for the receiver's callback. The keyboard branch is unchanged.

The check mode additionally validates exact window, local point, token, event
number, type, click count and rejected parameters without creating a window,
dispatching or posting. It passed with the gate checks and actual executable
compilation. This confirms a construction defect and a corrected object
representation; the historical unknown attempt has no sufficient diagnostic
trace to establish a single proven cause. Native reception still needs a fresh
explicitly approved attempt on the corrected artifact. The previous unknown
attempt must not be replayed.

## Clean-install operator acceptance after PR69

The operator explicitly approved clearing installed SkyAgent applications and
their old permissions, reinstalling the corrected candidate, and testing mouse
then keyboard while the other project's foreground automation was paused by Dot.
Only this session operated the foreground during the trial. The application's
own eligibility checks required its active/key window and first responder.

One ordinary installed SkyAgent bundle was quit and moved to Trash. Four
SkyAgent-related Accessibility entries and one SkyAgent recording entry were
removed through normal System Settings UI. Input Monitoring had zero entries.
Other applications' permissions, source worktrees, build archives and frozen
PR53 were preserved. Only the already compiled PR69 artifact was copied to the
user Applications directory, without rebuilding or signing it again. Only its
Accessibility entry was added. Its own runtime preflight reported AX and event
posting both allowed. Screen recording was not requested.

In the first fresh process, the operator activated the own test board, prepared
the fixed center mouse action and confirmed once. The normal postToPid path
produced the matching down/up receipt and the marker visibly became blue.
The UI stated that the own window received one press and release. The process
was then closed. In a second fresh process of the same installed binary, the
operator prepared and confirmed one Space tap. Its actual matching keyDown and
keyUp callbacks also passed. Each process retained its single-use gate; neither
prior uncertain attempt was replayed.

This pass therefore verified two new native submission pairs: one left mouse
down/up and one Space down/up, addressed only to the app's own PID. It used
neither NSWindow.sendEvent nor a simulated receipt. The test exited, and the
running-app inventory showed no remaining SkyAgent process. No screenshot,
private content, model input, audio or runtime log was persisted in the repo.

The combined change includes corrected window-associated events, clean
permission renewal and exclusive foreground use. The pass does not isolate
which factor caused the previous unknown result. It establishes genuine
own-window event reception, not generic cross-app control, other keys,
scrolling, continuous tasks or ordinary Home's production execution endpoint.
