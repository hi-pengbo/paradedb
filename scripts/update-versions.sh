#!/usr/bin/env bash
# Fetch the latest ParadeDB, VectorChord, pgvectorscale and PGroonga releases and rewrite Dockerfile (and README markers).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOCKERFILE="${ROOT}/Dockerfile"
README="${ROOT}/README.md"

PARADEDB_REPO="${PARADEDB_REPO:-paradedb/paradedb}"
VCHORD_REPO="${VCHORD_REPO:-supervc-stack/VectorChord}"
PGVECTORSCALE_REPO="${PGVECTORSCALE_REPO:-timescale/pgvectorscale}"
PGROONGA_REPO="${PGROONGA_REPO:-pgroonga/pgroonga}"
# The ParadeDB PG18 image is based on Debian trixie.
PGROONGA_SUITE="${PGROONGA_SUITE:-trixie}"
PG_VERSION="${PG_VERSION:-$(grep -E '^ARG PG_VERSION=' "$DOCKERFILE" | head -1 | cut -d= -f2 | tr -d '"')}"

github_api() {
  local url="$1"
  local args=(-fsSL -H "Accept: application/vnd.github+json" -H "X-GitHub-Api-Version: 2022-11-28")
  if [[ -n "${GITHUB_TOKEN:-}${GH_TOKEN:-}" ]]; then
    args+=(-H "Authorization: Bearer ${GITHUB_TOKEN:-${GH_TOKEN}}")
  fi
  curl "${args[@]}" "$url"
}

latest_release_tag() {
  local repo="$1"
  local tag
  tag="$(github_api "https://api.github.com/repos/${repo}/releases/latest" | jq -r '.tag_name // empty')"
  if [[ -z "$tag" || "$tag" == "null" ]]; then
    echo "failed to resolve latest release for ${repo}" >&2
    return 1
  fi
  if [[ "$tag" =~ (rc|alpha|beta|preview) ]]; then
    echo "latest tag for ${repo} looks like a prerelease: ${tag}" >&2
    return 1
  fi
  printf '%s\n' "$tag"
}

current_arg() {
  local name="$1"
  grep -E "^ARG ${name}=" "$DOCKERFILE" | head -1 | cut -d= -f2 | tr -d '"'
}

dockerhub_tag_exists() {
  local tag="$1"
  curl -fsSL "https://hub.docker.com/v2/repositories/paradedb/paradedb/tags/${tag}" >/dev/null
}

vchord_deb_exists() {
  local version="$1"
  local url="https://github.com/${VCHORD_REPO}/releases/download/${version}/postgresql-${PG_VERSION}-vchord_${version}-1_amd64.deb"
  curl -fsI "$url" >/dev/null
}

pgvectorscale_zip_exists() {
  local version="$1"
  local url="https://github.com/${PGVECTORSCALE_REPO}/releases/download/${version}/pgvectorscale-${version}-pg${PG_VERSION}-amd64.zip"
  curl -fsI "$url" >/dev/null
}

pgroonga_deb_exists() {
  local version="$1"
  local base="https://packages.groonga.org/debian/pool/${PGROONGA_SUITE}/main/p/postgresql-${PG_VERSION}-pgdg-pgroonga"
  local file="postgresql-${PG_VERSION}-pgdg-pgroonga_${version}-1"
  curl -fsI "${base}/${file}_amd64.deb" >/dev/null
  curl -fsI "${base}/${file}_arm64.deb" >/dev/null
}

CURRENT_PARADEDB="$(current_arg PARADEDB_VERSION)"
CURRENT_VCHORD="$(current_arg VCHORD_VERSION)"
CURRENT_PGVECTORSCALE="$(current_arg PGVECTORSCALE_VERSION)"
CURRENT_PGROONGA="$(current_arg PGROONGA_VERSION)"

if [[ -n "${PARADEDB_VERSION_OVERRIDE:-}" ]]; then
  NEW_PARADEDB="$PARADEDB_VERSION_OVERRIDE"
else
  NEW_PARADEDB="$(latest_release_tag "$PARADEDB_REPO")"
fi

if [[ -n "${VCHORD_VERSION_OVERRIDE:-}" ]]; then
  NEW_VCHORD="$VCHORD_VERSION_OVERRIDE"
else
  NEW_VCHORD="$(latest_release_tag "$VCHORD_REPO")"
fi

if [[ -n "${PGVECTORSCALE_VERSION_OVERRIDE:-}" ]]; then
  NEW_PGVECTORSCALE="$PGVECTORSCALE_VERSION_OVERRIDE"
else
  NEW_PGVECTORSCALE="$(latest_release_tag "$PGVECTORSCALE_REPO")"
fi

if [[ -n "${PGROONGA_VERSION_OVERRIDE:-}" ]]; then
  NEW_PGROONGA="$PGROONGA_VERSION_OVERRIDE"
else
  NEW_PGROONGA="$(latest_release_tag "$PGROONGA_REPO")"
fi

echo "ParadeDB:     ${CURRENT_PARADEDB} -> ${NEW_PARADEDB}"
echo "VectorChord:  ${CURRENT_VCHORD} -> ${NEW_VCHORD}"
echo "pgvectorscale: ${CURRENT_PGVECTORSCALE} -> ${NEW_PGVECTORSCALE}"
echo "PGroonga:     ${CURRENT_PGROONGA} -> ${NEW_PGROONGA}"
echo "Postgres:     ${PG_VERSION}"

IMAGE_TAG="${NEW_PARADEDB}-pg${PG_VERSION}"
if ! dockerhub_tag_exists "$IMAGE_TAG"; then
  echo "ParadeDB image tag not published yet: paradedb/paradedb:${IMAGE_TAG}" >&2
  exit 1
fi

if ! vchord_deb_exists "$NEW_VCHORD"; then
  echo "VectorChord deb not published yet for pg${PG_VERSION}: ${NEW_VCHORD}" >&2
  exit 1
fi

if ! pgvectorscale_zip_exists "$NEW_PGVECTORSCALE"; then
  echo "pgvectorscale zip not published yet for pg${PG_VERSION}: ${NEW_PGVECTORSCALE}" >&2
  exit 1
fi

if ! pgroonga_deb_exists "$NEW_PGROONGA"; then
  echo "PGroonga deb not published yet for pg${PG_VERSION} (${PGROONGA_SUITE}): ${NEW_PGROONGA}" >&2
  exit 1
fi

changed_items=()
if [[ "$CURRENT_PARADEDB" != "$NEW_PARADEDB" ]]; then
  changed_items+=("ParadeDB to ${NEW_PARADEDB}")
fi
if [[ "$CURRENT_VCHORD" != "$NEW_VCHORD" ]]; then
  changed_items+=("VectorChord to ${NEW_VCHORD}")
fi
if [[ "$CURRENT_PGVECTORSCALE" != "$NEW_PGVECTORSCALE" ]]; then
  changed_items+=("pgvectorscale to ${NEW_PGVECTORSCALE}")
fi
if [[ "$CURRENT_PGROONGA" != "$NEW_PGROONGA" ]]; then
  changed_items+=("PGroonga to ${NEW_PGROONGA}")
fi

if [[ ${#changed_items[@]} -eq 0 ]]; then
  echo "already up to date"
  CHANGED=false
else
  CHANGED=true
  tmp="$(mktemp)"
  sed -E \
    -e "s/^ARG PARADEDB_VERSION=.*/ARG PARADEDB_VERSION=${NEW_PARADEDB}/" \
    -e "s/^ARG VCHORD_VERSION=.*/ARG VCHORD_VERSION=${NEW_VCHORD}/" \
    -e "s/^ARG PGVECTORSCALE_VERSION=.*/ARG PGVECTORSCALE_VERSION=${NEW_PGVECTORSCALE}/" \
    -e "s/^ARG PGROONGA_VERSION=.*/ARG PGROONGA_VERSION=${NEW_PGROONGA}/" \
    "$DOCKERFILE" >"$tmp"
  mv "$tmp" "$DOCKERFILE"

  if [[ -f "$README" ]]; then
    python3 - "$README" "$NEW_PARADEDB" "$NEW_VCHORD" "$NEW_PGVECTORSCALE" "$NEW_PGROONGA" "$PG_VERSION" <<'PY'
import pathlib, re, sys
path, paradedb, vchord, pgvectorscale, pgroonga, pg = (
    pathlib.Path(sys.argv[1]),
    sys.argv[2],
    sys.argv[3],
    sys.argv[4],
    sys.argv[5],
    sys.argv[6],
)
text = path.read_text()
block = (
    "<!-- VERSIONS:START -->\n"
    f"- ParadeDB: `{paradedb}`\n"
    f"- VectorChord: `{vchord}`\n"
    f"- pgvectorscale: `{pgvectorscale}`\n"
    f"- PGroonga: `{pgroonga}`\n"
    f"- PostgreSQL: `{pg}`\n"
    "<!-- VERSIONS:END -->"
)
updated, n = re.subn(
    r"<!-- VERSIONS:START -->.*?<!-- VERSIONS:END -->",
    block,
    text,
    count=1,
    flags=re.S,
)
if n:
    path.write_text(updated)
PY
  fi
fi

printf -v CHANGED_SUMMARY '%s, ' "${changed_items[@]}"
CHANGED_SUMMARY="${CHANGED_SUMMARY%, }"
if [[ -n "$CHANGED_SUMMARY" ]]; then
  SUMMARY="Bump ${CHANGED_SUMMARY} (pg${PG_VERSION})"
else
  SUMMARY="No version changes (pg${PG_VERSION})"
fi

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    echo "changed=${CHANGED}"
    echo "paradedb=${NEW_PARADEDB}"
    echo "vchord=${NEW_VCHORD}"
    echo "pgvectorscale=${NEW_PGVECTORSCALE}"
    echo "pgroonga=${NEW_PGROONGA}"
    echo "pg=${PG_VERSION}"
    echo "summary=${SUMMARY}"
  } >>"$GITHUB_OUTPUT"
fi

echo "$SUMMARY"
