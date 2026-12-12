# Verification

This repository has no attached runner or release secrets. Actions execution is
disabled here. Reviewers run `bash scripts/verify.sh` locally on trusted code.
A maintainer using an isolated checkout with Actions enabled can invoke the
reusable workflow from an approved internal branch. It has no pull request,
push, schedule or automatic signing trigger.

| File | Purpose |
|---|---|
| README.md | Execution policy |
| verify.yml | Reusable verification on a caller's isolated macOS runner |
