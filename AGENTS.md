# SkyAgent working rules

- Baseline: user's SkyAgent_Project_Spec(1).md (v1.0). Original remains unchanged.
- Deliver one milestone at a time; measure and report actual tests. No fake verification.
- M0 is local read-only capture and preview; no remote calls, recording, key logging, mouse/keyboard control or hidden permission changes.
- Keep capture, perception, model providers and action execution independent. Latest frame wins. Do not confuse capture FPS, upload FPS, model throughput and action rate.
- Never upload real screen data or enable a paid provider without explicit user authorization. Prefer synthetic inputs to test remote adapters.
- Keep keys in Keychain in later stages. No credentials in source, config or logs.
- Significant decisions, installs, costs, system permission changes and destructive actions require user involvement.
- Update Docs/ and PROGRESS.md with verified evidence and known limitations. Do not jump into M1 before M0 review.
