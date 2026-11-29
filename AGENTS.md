# AGENTS.md — eflab

Short entry point for any coding agent. **`CLAUDE.md` is the full, current reference — read it before changing anything**; this file only holds the rules that must never be missed.

## What this is
eFootLab: a fan-made eFootball player database (Next.js 16 web `apps/web`, Fastify + tRPC API `apps/api`, Prisma / Postgres 16 `packages/db`, shared engine `packages/shared`, sync worker `apps/worker`, Python scripts `scripts/`). Turborepo + pnpm 11, Node ≥ 22, TypeScript strict. The owner speaks Vietnamese: answer in Vietnamese.

## Hard rules
1. **The GitHub repo is PUBLIC.** Never commit or push secrets (`.env`, `~/.config/eflab/*`), `dump/`, database backups, Konami / efootbase assets (`*.xapk`, `tmp/`), absolute paths, or third-party text. Git-ignored files stay ignored; moving them to another machine is `scripts/transfer.sh` (`docs/machine-transfer.md`), never git.
2. No push, history rewrite, or `git add -A` without the owner's approval; stage files by name.
3. Take a `pg_dump` before any step that changes the database; keep to your own ports (7200 / 4200 / 4300 / 4301) and never touch a live :3000 / :4000 or the launchd worker.
4. efootbase: be polite, stop at any Cloudflare challenge, never print its key, and take no new measurement without the owner's go-ahead and a multi-day cool-down. Build only what was measured on ≥ 2 checks.
5. Never print a secret or the admin password (`~/.config/eflab/admin-login.txt`, 0600).
6. No CI exists: run `pnpm typecheck` and `pnpm test` yourself and report real output. `pnpm typecheck` can be a turbo cache hit (`--force`); a turbo `pnpm test` stops sibling packages when one fails — run a package alone to see its own result.

## pnpm 11 / Next 16 hazards
- Never `pnpm install` in the main tree while a server runs from it (it prunes files the running server still loads); use `pnpm_config_verify_deps_before_run=error` for read-only checks.
- Check builds: `NEXT_DIST_DIR=.next-check`, `next build` called directly. `apps/web/next-env.d.ts` is rewritten by builds — restore it from a saved copy, never `git checkout --` it while it has an intended edit.
- Typed links are enforced: use `pnpm typecheck`, never a bare `tsc` in `apps/web`.
- `pnpm db:migrate` does not read `.env`: export `DATABASE_URL` first. For `psql`, strip the `?schema=…` suffix.

## Workflow
Features and fixes go through OpenSpec (`openspec/changes/<name>/`: proposal, specs, design, tasks → apply → verify → archive), then small commits, merge `--no-ff`, push only when approved. UI work must read `openspec/ui-dna.md` first.

## Where things are
`CLAUDE.md` (architecture, data pipeline, API, known limitations) · `README.md` (setup) · `docs/README.md` (index; `docs/admin-sync.md` = worker operations, `docs/machine-transfer.md` = moving machines) · `openspec/` (specs, changes, `ui-dna.md`).
