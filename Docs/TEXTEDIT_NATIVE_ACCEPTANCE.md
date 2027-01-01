# Native sender with a disposable TextEdit document

This dedicated test sender reuses the PR69 AppKit mouse event factory. There is
no new receiver application. Ordinary Home and frozen controllers are unchanged.
Its only target is the system TextEdit executable and a new, unsaved, empty
window created by the operator after recording the existing window numbers.

## Prepared, not exercised

Run `bash Scripts/run-textedit-native.sh check` for the new-target state checks
and sender compilation, without application launch or input. Build mode also
packages `build/textedit-native-v1/SkyAgentTextEditAcceptance.app`. It refuses
to replace that exact existing candidate. The final candidate compiled and
packaged successfully but has not been installed, opened or authorized. No
TextEdit document has been accessed and no native event has been sent here.

## Single operator pass

Coordinate exclusive foreground use first. Follow the user's requested
SkyAgent-only install and permission cleanup before this new acceptance.
Install only the prepared sender, whose identifier is
`com.skyagent.texteditacceptance`. It needs its own normal AX and event-posting
approval. No recording, Input Monitoring, external provider or production
controller is required.

Open system TextEdit normally and let startup finish without inspecting
existing document contents. In the sender, Record Prior Windows reads only
TextEdit window numbers and fixes its PID. Then use ordinary TextEdit UI to
create a new blank document. Do not select an existing or recovered document.
Keep it unsaved and foreground. Bind New Blank Document checks that its window
number was absent at recording, it has no document URL, the focused element
is its editable text area, the content is empty and the selection is zero.
Binding or reading cannot discover targets in other applications.

Prepare Current Step proposes only a single x. Confirm within five seconds.
The sender checks its AX/Post access, official TextEdit executable, unchanged
PID/window/geometry and focused text area, then posts one key-down/up pair
with the fixed Unicode x. The expected actual effect is document value x and
selection location 1. Until that effect is independently read through AX, it
cannot advance. Delayed unchanged state waits at most 1.5 seconds.

Only after that result, separately prepare and confirm the mouse step. It
posts one down/up at the new editor's first-line start using the reviewed
window association. Expect x to remain and the caret to move from 1 to 0.
Point ownership is checked. If default TextEdit layout does not match that
location, report the mismatch without retrying or guessing a new point.

Stop, changed target, lost focus, expiration, unexpected content or unknown
effect ends the trial. There is no retry or model input. Both events are
constructed before posting and release always uses the same target PID.
The nonactivating sender panel avoids taking focus from the document.
Afterward close the disposable document with Don't Save and exit the sender.
Do not close other TextEdit documents.

## Evidence boundary

TextEdit cannot report the sender's private event token. Success here means a
bound new document's actual text/selection changed after the corresponding
native call. It is not a token callback receipt, direct AppKit dispatch or
proof of general desktop automation. No real program has yet been exercised.
The superseded own-receiver draft is isolated and not part of this delivery.
