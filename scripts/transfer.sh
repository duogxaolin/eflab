#!/usr/bin/env bash
# Machine transfer of everything the PUBLIC repo must never hold: secrets, the
# catalogue data files and a database dump. The bundle is written OUTSIDE the
# repository and is meant to travel by USB drive / scp / a private cloud folder.
#
#   scripts/transfer.sh pack   [OUT_DIR] [--with-images] [--with-admin-login]
#   scripts/transfer.sh unpack BUNDLE_DIR [--db NAME] [--force]
#
# pack    reads (never modifies) the repo, ~/.config/eflab and the running
#         `eflab-postgres` container; writes OUT_DIR (default ~/eflab-transfer-<date>,
#         mode 0700) with SHA256SUMS. Card images (6.5 GB) are NOT included by
#         default: they are already on R2 and are only needed to re-run the dump
#         script's image sync (--with-images adds dump/efootbase/images).
# unpack  on the NEW machine, in a fresh clone with `docker compose up -d` done:
#         puts the files back, restores the database. It refuses to overwrite an
#         existing .env / worker.env / data file or a non-empty database
#         (--force overwrites the files; the database must be empty or missing).
#
# Nothing here prints a secret. Never copy the bundle into the repository.
set -euo pipefail
umask 077

REPO="${REPO_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
CONF="${EFLAB_CONFIG_DIR:-$HOME/.config/eflab}"
PGC="${PG_CONTAINER:-eflab-postgres}"
PGUSER_="${PG_USER:-eflab}"

DATA_FILES=(
  dump/efootbase/players.jsonl dump/efootbase/players_meta.json
  dump/efootbase/packs.json dump/efootbase/teams.json dump/efootbase/manifest.json
  dump/efootbase/static dump/efootbase/card-assets
  dump/efhub/efhub_db.sqlite
)

die() { echo "transfer: $*" >&2; exit 1; }

cmd="${1:-}"; shift || true
case "$cmd" in
pack)
  out=""; images=0; adminlogin=0
  for a in "$@"; do
    case "$a" in
      --with-images) images=1 ;;
      --with-admin-login) adminlogin=1 ;;
      -*) die "unknown option $a" ;;
      *) out="$a" ;;
    esac
  done
  out="${out:-$HOME/eflab-transfer-$(date +%Y%m%d)}"
  out="$(mkdir -p "$out" && cd "$out" && pwd)"
  case "$out/" in "$REPO"/*) rmdir "$out" 2>/dev/null || true; die "OUT_DIR is inside the repository - choose a folder outside it" ;; esac
  chmod 700 "$out"

  [ -f "$REPO/.env" ] || die "$REPO/.env missing"
  cp "$REPO/.env" "$out/env"
  if [ -f "$CONF/worker.env" ]; then cp "$CONF/worker.env" "$out/worker.env"; else echo "note: $CONF/worker.env not found, skipped"; fi
  if [ "$adminlogin" = 1 ] && [ -f "$CONF/admin-login.txt" ]; then cp "$CONF/admin-login.txt" "$out/admin-login.txt"; fi

  list=()
  for f in "${DATA_FILES[@]}"; do [ -e "$REPO/$f" ] && list+=("$f") || echo "note: $f not found, skipped"; done
  [ "$images" = 1 ] && list+=(dump/efootbase/images)
  tar -C "$REPO" -czf "$out/data.tgz" "${list[@]}"

  docker exec "$PGC" pg_dump -U "$PGUSER_" -Fc "${PG_DB:-eflab}" > "$out/db.dump" \
    || die "pg_dump failed (is the $PGC container running?)"
  docker exec -i "$PGC" pg_restore --list < "$out/db.dump" > /dev/null || die "the dump is not readable"

  ( cd "$out" && find . -maxdepth 1 -type f ! -name 'SHA256SUMS*' ! -name README.md ! -name '.*' | sed 's|^\./||' | sort | xargs shasum -a 256 > SHA256SUMS.tmp && mv SHA256SUMS.tmp SHA256SUMS )
  echo "bundle: $out"; ls -lh "$out" | sed 's/^/  /'
  echo "Copy it to the new machine by a PRIVATE route, then: scripts/transfer.sh unpack <folder>"
  ;;

unpack)
  src="${1:-}"; [ -n "$src" ] || die "usage: unpack BUNDLE_DIR [--db NAME] [--force]"; shift
  db="eflab"; force=0
  while [ $# -gt 0 ]; do
    case "$1" in --db) db="$2"; shift ;; --force) force=1 ;; *) die "unknown option $1" ;; esac; shift
  done
  src="$(cd "$src" && pwd)"
  ( cd "$src" && shasum -a 256 -c SHA256SUMS > /dev/null ) || die "checksum mismatch - the bundle is damaged"

  put() { # put SRC DEST MODE
    if [ -e "$2" ] && [ "$force" != 1 ]; then die "$2 exists (use --force)"; fi
    mkdir -p "$(dirname "$2")"; cp "$1" "$2"; chmod "$3" "$2"
  }
  [ -f "$src/env" ] && put "$src/env" "$REPO/.env" 600
  [ -f "$src/worker.env" ] && put "$src/worker.env" "$CONF/worker.env" 600
  [ -f "$src/admin-login.txt" ] && put "$src/admin-login.txt" "$CONF/admin-login.txt" 600

  if [ -e "$REPO/dump/efootbase/players.jsonl" ] && [ "$force" != 1 ]; then die "dump/efootbase/players.jsonl exists (use --force)"; fi
  tar -C "$REPO" -xzf "$src/data.tgz"

  exists="$(docker exec "$PGC" psql -U "$PGUSER_" -d postgres -Atc "select 1 from pg_database where datname='$db'")"
  if [ -z "$exists" ]; then docker exec "$PGC" createdb -U "$PGUSER_" "$db"; fi
  tables="$(docker exec "$PGC" psql -U "$PGUSER_" -d "$db" -Atc "select count(*) from information_schema.tables where table_schema='public'")"
  [ "$tables" = 0 ] || die "database $db is not empty ($tables tables) - drop it first or pass --db"
  docker exec -i "$PGC" pg_restore -U "$PGUSER_" -d "$db" --no-owner < "$src/db.dump"
  echo "restored database $db; files placed under $REPO and $CONF"
  echo "next: pnpm install, pnpm db:generate, pnpm db:migrate (DATABASE_URL exported), pnpm typecheck"
  ;;

*) die "usage: transfer.sh pack [OUT_DIR] [--with-images] [--with-admin-login] | unpack BUNDLE_DIR [--db NAME] [--force]" ;;
esac
