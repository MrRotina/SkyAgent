# Home task draft recovery

## Behavior

Home retains at most five unique submitted user-authored instructions, newest
first, in the current Home instance. A draft over 4096 UTF-8 bytes is not added;
the submitted task itself is not silently truncated. Exact original text is
preserved, including for locally interpreted workspace tasks. The existing
workspace edit action can therefore return that original instruction.

“最近草稿” restores only to an empty composer with no active request. It never
overwrites a draft already being edited. Explicit “清除最近草稿” removes the
list without modifying the current task or input. The menu is absent when the
list is empty. These are drafts, not an execution-success history. An attempted
model-specific submission may leave its draft even when configuration fails.

## Safety and retention

The list contains user-authored text only. It is not written to a file, backup,
log or remote service, and disappears with this Home instance/app lifetime. It
does not retain images, OCR, task requests, source/frame bindings, planner
objects, credentials, receipts or execution approvals. Existing sample-task
archives remain a separate explicitly saved feature. Closing the current task
does not erase recent drafts; use Clear if the text should no longer be offered.

Restoration clears the previous interpretation error and optional advice choice,
and does not read a window, resume a provider or create an execution request.
Submission must re-resolve against the current source and review again. An
old sheet's edit callback cannot edit a replacement request. Neither the native
input gates nor the frozen dedicated controller were changed.

## Verification

`bash Scripts/run-session.sh home-drafts` passed targeted offline checks:

- Close/recover/edit preserves exact input and creates a fresh request.
- No inherited model, image or advice grant.
- Five entries, deduplication and UTF-8 retention bound; oversized input is not truncated.
- Clear/unknown IDs and nonempty composer refuse restoration.
- Changing synthetic source requires explicit new resolution; restoring alone does not read the feed.

The ordinary application modules were typechecked with their actual dependency
boundaries, including the Flash-enabled session branch. No app was launched,
permission changed, real frame read, native event sent or model contacted.
Actual menu layout/click behavior remains unverified until the next planned
product GUI acceptance; this change does not solve native input authorization.
