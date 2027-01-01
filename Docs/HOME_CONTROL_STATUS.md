# Ordinary Home connection status

The normal task composer labels real keyboard and mouse control as
disconnected. Its readiness derives from the current workspace tool
allowlist and the absence of a verified ordinary endpoint adapter.
Configuring a tool shape or passing a dedicated fixture does not change a
simulated command into a system command. The developer detail does not
claim a particular recording or accessibility permission is missing.

Run `bash Scripts/run-safe-home-regression.sh` to batch the private fixture,
watchdog, identity, handshake, grant, port, read-only window and Home
regressions, followed by typechecking the ordinary application against its
actual module boundaries. The runner stops on the first failure and reports
completed suites. It neither installs nor launches the application, signs
an app bundle, requests permissions, contacts a model provider or sends
native input.
