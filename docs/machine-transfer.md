# Moving eFootLab to another machine

> Written 2026-11-29. The repository is **PUBLIC**, so it holds code and docs only. Everything below that is git-ignored on purpose (secrets, the catalogue dump, game binaries, the reference clone) travels by a **private route** with `scripts/transfer.sh`, never through git.

## What lives where

| Thing | In git? | How it reaches the new machine |
|---|---|---|
| Code, migrations, fixtures, docs, OpenSpec | yes | `git clone` |
| `.env` (DB URL, `EFBASE_API_KEY`, `R2_*`, OAuth) | **no** (secrets) | bundle → `.env` |
| `~/.config/eflab/worker.env` (the worker's service environment) | **no** (secrets) | bundle → same path, mode 0600 |
| `~/.config/eflab/admin-login.txt` (the `owner` admin password) | **no** (secret) | optional `--with-admin-login`; otherwise run `pnpm admin:set-password owner` |
| `dump/efootbase/*.json(l)`, `static/`, `card-assets/`, `dump/efhub/efhub_db.sqlite` (~300 MB) | **no** (third-party data) | bundle → `data.tgz` |
| The database (players, runs, admin accounts, image version) | no | bundle → `db.dump` (`pg_dump -Fc`) |
| Card images, `dump/efootbase/images` (6.5 GB) | no | **not needed**: they are on R2; `--with-images` only if you want to re-run the dump script's image sync from disk |
| `*.xapk` game binaries, `tmp/` (efootbase.com clone), `t.txt`, `.gitnexus/`, build caches, `node_modules` | no | **not transferred**: copyrighted or regenerable (`pnpm install`) |

Do **not** force-add the ignored files to git: the repo is public, `.env` holds live keys, the `.xapk` files and `tmp/` are copyrighted and `dump/` is 7.7 GB (GitHub refuses files over 100 MB). Anything pushed to a public repo can be cached and cloned even after deletion.

The Konami fonts (`apps/web/public/fonts/*.ttf`) are already tracked in the repo (licence unknown, see `CLAUDE.md` → "Known limitations"); they come with the clone.

## On the old machine

```bash
scripts/transfer.sh pack                      # → ~/eflab-transfer-<date>/  (0700, SHA256SUMS)
scripts/transfer.sh pack /Volumes/USB/eflab   # or any folder OUTSIDE the repo
scripts/transfer.sh pack --with-admin-login   # also carry the admin password file
```

It needs the `eflab-postgres` container running (it runs `pg_dump -Fc` and checks the dump with `pg_restore --list`). It only reads: nothing in the repo or the database changes. Copy the folder by USB, `scp`, or a private cloud folder; delete it from the shared place afterwards.

The owner keeps the bundle in a **private** GitHub repo, `duogxaolin/eflab-private` (created 2026-11-29; it holds live keys, so it must stay private — rotate the R2 and efootbase keys if it is ever made public). On the new machine: `gh repo clone duogxaolin/eflab-private ~/eflab-private-bundle`, then `scripts/transfer.sh unpack ~/eflab-private-bundle`. Refresh it after data changes: `scripts/transfer.sh pack ~/eflab-private-bundle` (overwrites the files in that clone), then commit and push there.

## On the new machine

Prerequisites: Node ≥ 22, `corepack enable` (pnpm 11), Docker (or OrbStack), `python3`, `sqlite3`.

```bash
git clone https://github.com/duogxaolin/eflab.git && cd eflab
docker compose up -d                           # postgres 127.0.0.1:5433 (empty)
scripts/transfer.sh unpack <bundle-folder>     # verifies checksums, puts .env / worker.env / data back, restores the DB
pnpm install
pnpm db:generate
export DATABASE_URL="$(grep ^DATABASE_URL .env | cut -d= -f2-)"
pnpm db:migrate                                # no-op when the dump is current, applies newer migrations otherwise
pnpm typecheck && pnpm test                    # the gate (no CI exists)
pnpm api:dev & pnpm web:dev                    # :4000 + :3000
```

`unpack` refuses to overwrite an existing `.env`, `worker.env` or `players.jsonl` (pass `--force`) and refuses a database that is not empty (`--db NAME` restores into another name). Edit `.env` if paths differ on the new machine (`SQLITE3_BIN` for `sqlite3`, `PSQL`, `EFHUB_DB_PATH`).

Then the worker:

- **macOS**: recreate the launchd job from `docs/admin-sync.md` → "Hourly automatic runs on macOS" (the plist is not in the bundle; it only points at `~/.config/eflab/worker.env`).
- **Linux**: a systemd unit that sources the same env file, `Restart=always`, `TimeoutStopSec=75min` (`docs/admin-sync.md` → service examples).
- Check the admin sign-in at `/admin/login`; if `admin-login.txt` was not carried, `pnpm admin:set-password owner`.

## Without the database dump

A fresh database is rebuilt from the data files in the bundle: `pnpm db:migrate && pnpm db:refresh && python3 -I scripts/verify-seed.py --after-crossfill`. You lose the admin accounts, the sync run history and the stored card-image version (the code falls back to `DEFAULT_IMAGE_VERSION` until the next run that replaces images raises it). Recreate the admin with `pnpm admin:create owner`.

## Not done yet: Docker images for web / API / worker

Only Postgres has a compose file. There is no Dockerfile, `.dockerignore` or bootstrap path for the three apps; the known requirements (tsx from sources, Prisma generate, `NEXT_PUBLIC_*` baked at build, a writable `.next/cache`, ≥ 2 GB temp, SIGTERM handling, a 75-minute worker stop grace, HTTPS / same-site cookies) are listed in `CLAUDE.md`. Until they exist, a Linux host runs the same `pnpm` commands as above, with Postgres in Docker.
