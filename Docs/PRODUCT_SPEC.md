# SkyAgent product baseline

Authoritative source: user-provided `SkyAgent_Project_Spec(1).md`, version 1.0 (810 lines), retained in the user's saved files. This summary does not replace that specification.

Goal: generic, real-time, opt-in desktop agent, macOS Apple Silicon first, with replaceable cloud/local multimodal models. Capture continuously, understand relevant changes, plan, perform validated actions, and verify results. Users retain control and can interrupt at any time.

Milestones:
- M0: local screen capture preview and measured lifecycle. No cloud, automation, audio recording or image storage.
- M1: bounded frame pipelines, source selection, configurable resolution/FPS, latency signals.
- M2: local OCR/Accessibility observation, change detection and privacy filtering.
- M3: configurable model providers, structured outputs and cloud opt-in.
- M4: validated and auditable desktop actions with emergency stop and confirmations.
- M5: live interaction, interruption, tasks and memory.
- M6: Windows/game-specific read-only perception first; interaction only within applicable rules.

2026-12-28 technical decision: keep native Swift client, independently verify public streaming interfaces on synthetic data. See ADR/0001-realtime-path.md. Screenshot/keyframe support remains a fallback, not the final real-time architecture.
