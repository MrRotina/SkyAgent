# M3 offline verification

Target Mac, direct Swift compiler via the existing Xcode toolchain. No GUI launch, capture, permission change, credential access, model server or API charge. The existing M2 app bundle was left intact.

## Observed
- Demo returned described for three synthetic contexts with 3 requests, 3 attempts, 3 simulated units and zero remaining before a fourth invocation stopped at the budget boundary.
- Five test groups passed. Fixtures produced unchanged for fixed text and changed for the 2 × 2 pixel and count-only examples. No real perception output was used.
- Local and cloud spies saw zero calls for either cloud preference. Denied scope, unsupported capabilities and pre-cancelled inputs consumed zero units.
- Malformed data, an action field and 12 wire mutations were rejected, including duplicate fields, invalid types, large data, mismatched ID and incompatible verdict.
- Transient recovery consumed two units. Retry limits clamped to zero or two. Budget exhaustion blocked dispatch. Timeout, task cancellation, concurrent busy and late completion checks passed.
- Source inspection found no network client, key lookup, screen or input APIs in the demo, model module or model tests. Direct dependency inspection found no Network, Vision or ScreenCaptureKit framework link. No packet audit was performed.

## Boundaries
Verdicts are deterministic fixtures. No live provider, streaming video, actual model quality, throughput, usage pricing, AX behavior or action execution was tested. The new executable is independent of the existing app. The full GUI and older long-running tests were not rerun. SwiftPM packaging remains unverified in this environment. Live integration requires separate approval.
