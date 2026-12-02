---
name: product-feedback-workflow
description: Turn product-feedback videos, transcripts, or meeting notes into one evidence-backed Markdown report with prioritized findings, exact UI locations, and verification steps. Use when asked to analyze customer or UX feedback, review a product recording, create product-feedback-<DATE>.md, or run the ArtRichards/product-feedback-workflow tool. Bootstraps or updates the public tool repository at ~/opt/product-feedback-workflow.
---

# Product Feedback Workflow

This skill wraps the public tool repo
[`ArtRichards/product-feedback-workflow`](https://github.com/ArtRichards/product-feedback-workflow).
That repo is the source of truth for the prompts, workflow, scripts, and
security rules. Do not reimplement or paraphrase its prompts from memory.

## 1. Bootstrap or update the tool

Use the clone at `~/opt/product-feedback-workflow` unless the operator sets
`PRODUCT_FEEDBACK_WORKFLOW_DIR` or `PRODUCT_FEEDBACK_WORKFLOW_REPO`.

```bash
"$HOME/opt/personal-skill-marketplace/plugins/product-feedback-workflow/skills/product-feedback-workflow/scripts/bootstrap.sh"
```

The script:

- clones `git@github.com:ArtRichards/product-feedback-workflow.git` when the
  destination is absent;
- falls back to the public HTTPS URL if SSH is unavailable;
- otherwise runs `git pull --ff-only` in the existing clone.

If the clone has uncommitted changes, do not discard them. Read them and tell
the operator before updating. Never edit a copy under a plugin cache directory.

## 2. Load configuration without exposing secrets

The tool reads configuration from its environment. Use this precedence:

1. `PRODUCT_FEEDBACK_ENV_FILE`, when set;
2. otherwise `<tool-dir>/.env.local`;
3. otherwise create it from `.env.example` and ask the operator for values.

```bash
TOOL_DIR="${PRODUCT_FEEDBACK_WORKFLOW_DIR:-$HOME/opt/product-feedback-workflow}"
ENV_FILE="${PRODUCT_FEEDBACK_ENV_FILE:-$TOOL_DIR/.env.local}"
if [ ! -f "$ENV_FILE" ]; then
  cp "$TOOL_DIR/.env.example" "$ENV_FILE"
  chmod 600 "$ENV_FILE"
  printf '%s\n' "Created $ENV_FILE. Fill in the project, bucket, and key values before a cloud run."
fi
set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a
```

Never print, cat, echo, commit, or paste the contents of the env file. Keep
`.env.local` mode `600`. Do not search other projects for credentials; ask the
operator where the key is.

## 3. Read the tool's current instructions

Read these files in the clone before acting:

- `README.md` — configuration, input routes, output contract, publishing rules.
- `WORKFLOW.md` — Phases 0–6 and completion checks.
- `TOOLS.md` — authentication, GCS setup, safe Gemini key loading, Deepgram,
  and troubleshooting.
- `prompts/00-ingest-video.md` — the video evidence pass.
- `prompts/01-extract-todos.md`, `02-use-cases-value.md`, and
  `04-feedback-report.md` — the analysis and report passes.

Install dependencies only if the clone does not already have a working
environment:

```bash
cd "$TOOL_DIR"
python3 -m venv .venv
.venv/bin/pip install -r scripts/requirements.txt
python3 -B -m unittest discover -v
```

`ffmpeg`/`ffprobe` are required for media work. `gcloud` is required only for
private GCS upload/registration or managed-key retrieval. Deepgram is required
only when a transcript is requested.

## 4. Run the workflow

Follow `WORKFLOW.md` exactly. The default deliverable is one file:

```text
<SESSION_DIR>/product-feedback-<DATE>.md
```

For a video session:

1. Inspect the local recording with `ffprobe`; remux a working copy if needed.
2. Upload to a new object in the private bucket unless the source is already
   an exact `gs://bucket/object`.
3. Run Prompt 0 through the safe `run_feedback_video` helper in `TOOLS.md`.
4. Verify important labels, timestamps, and speech against the source.
5. Apply Prompts 1, 2, and 4 to write the single report.
6. Add transcripts, screenshots, demo sections, or a wireframe only when the
   operator asks for those extras.

For notes or transcripts, read the source directly and skip the video/GCS
steps. Do not require a transcript when a usable recording is supplied.

## 5. Safety and delivery

- Do not create Jira tickets, comments, or other external work items.
- Do not publish, push, or share session material without explicit approval.
- Do not change cloud IAM, create keys, or make buckets public.
- Keep session outputs under `sessions/` or another private working directory;
  the tool repo ignores them by default.
- Never include credentials, raw personal data, or unrelated screen content in
  the report or wireframe.
- Return the report path and a short summary. Do not create an execution log or
  separate analysis documents.

If the tool repo has changed, its `README.md`, `WORKFLOW.md`, and `TOOLS.md`
override this skill's summary.
