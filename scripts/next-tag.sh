#!/usr/bin/env bash
# Print the next release tag: <X-rN>-<suffix>.<N> (the default variant's tag),
# where N is one more than the highest N already published on GHCR for
# this upstream release, across all variants (they share the counter). The
# other variants' tags for the same N: `release-plan.sh variant-tags <tag>`.
#
#   scripts/next-tag.sh [repository]      default: IMAGE_REPO from tag-scheme.sh
#
# Anonymous registry access is enough (public package). A package that is
# missing or private is an error, not N=1 (scripts/registry.sh).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/tag-scheme.sh
. "${root}/scripts/tag-scheme.sh"
# shellcheck source=scripts/registry.sh
. "${root}/scripts/registry.sh"
repo="${1:-${IMAGE_REPO}}"

release="$("${root}/scripts/release-plan.sh" upstream-tag)"

# Build the variant-base and infix groups from tag-scheme.sh so adding a new
# variant or infix there automatically flows into tag discovery.
bases=()
infixes=()
for v in "${VARIANTS[@]}"; do
  b="${VARIANT_BASE[${v}]}"
  if [[ "${b}" != default && " ${bases[*]} " != *" ${b} "* ]]; then bases+=("${b}"); fi
  inf="${VARIANT_INFIX[${v}]}"
  if [[ -n "${inf}" && " ${infixes[*]} " != *" ${inf} "* ]]; then infixes+=("${inf}"); fi
done
base_re=""
(( ${#bases[@]} )) && base_re="(-($(IFS='|'; printf '%s' "${bases[*]}"))\\.[0-9]+)?"
infix_re=""
(( ${#infixes[@]} )) && infix_re="($(IFS='|'; printf '%s' "${infixes[*]}"))?"
re="^${release//./\\.}${base_re}${infix_re}-${TAG_SUFFIX}\\.[1-9][0-9]*$"

# Any failure aborts (never guess N, or a later run could overwrite a tag).
if ! token="$(registry_token "${repo}")" || ! tags="$(registry_tags "${repo}" "${token}")"; then
  echo "refusing to guess the next tag" >&2
  exit 1
fi
max=0
while read -r name; do
  if [[ "${name}" =~ ${re} ]]; then
    n="${name##*.}"
    (( n > max )) && max="${n}"
  fi
done <<<"${tags}"

printf '%s-%s.%d\n' "${release}" "${TAG_SUFFIX}" "$((max + 1))"
