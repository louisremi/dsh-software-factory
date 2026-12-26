# shellcheck shell=bash
# Anonymous lookups in the registry that hosts our image (IMAGE_REGISTRY of
# scripts/tag-scheme.sh, GHCR), sourced by next-tag.sh and release-plan.sh
# after tag-scheme.sh. Needs curl >= 7.84 and jq, no Docker daemon.
#
#   registry_token REPO              a pull token on stdout
#   registry_tags REPO TOKEN         every tag, one per line
#   registry_tag_code REPO TAG TOKEN HTTP status of the tag's manifest (200 taken, 404 free)
#
# The first two fail on anything unexpected and never guess: a missing answer
# read as "no such tag" would let a publish overwrite one. GHCR refuses the
# token for a package that does not exist and for a private one alike, so the
# package must exist and be public before the first release (SETUP.md).

registry_curl() { curl --silent --retry 3 --retry-all-errors --max-time 30 "$@"; }

registry_token() {
  local repo="${1:?repository}" out code token
  out="$(registry_curl --write-out '\n%{http_code}' \
    "https://${IMAGE_REGISTRY}/token?scope=repository:${repo}:pull&service=${IMAGE_REGISTRY}" || true)"
  code="${out##*$'\n'}"
  if [[ "${code}" != 200 ]] || ! token="$(jq -er '.token | strings | select(. != "")' 2>/dev/null <<<"${out%$'\n'*}")"; then
    echo "${IMAGE_REGISTRY} gave no pull token for ${repo} (HTTP ${code:-none}): is the package missing or private?" >&2
    return 1
  fi
  printf '%s\n' "${token}"
}

registry_tags() {
  local repo="${1:?repository}" token="${2:?token}" path out meta code link body next='^<([^>]+)>;.*rel="?next"?'
  path="/v2/${repo}/tags/list?n=1000"
  while [[ -n "${path}" ]]; do
    # Last line: the status, a space, the Link header (empty on the last page).
    out="$(registry_curl --header "Authorization: Bearer ${token}" \
      --write-out '\n%{http_code} %header{link}' "https://${IMAGE_REGISTRY}${path}" || true)"
    meta="${out##*$'\n'}"; body="${out%$'\n'*}"
    code="${meta%% *}"; link="${meta#* }"
    if [[ "${code}" != 200 ]] || ! jq -e '.tags | arrays' >/dev/null 2>&1 <<<"${body}"; then
      echo "${IMAGE_REGISTRY} tag listing failed for ${repo} (HTTP ${code:-none})" >&2
      return 1
    fi
    jq -r '.tags[]' <<<"${body}"
    path=""
    if [[ "${link}" =~ ${next} ]]; then
      path="${BASH_REMATCH[1]#"https://${IMAGE_REGISTRY}"}"
      [[ "${path}" == /v2/* ]] || { echo "${IMAGE_REGISTRY}: unexpected next page '${path}'" >&2; return 1; }
    fi
  done
}

registry_tag_code() {
  local repo="${1:?repository}" tag="${2:?tag}" token="${3:?token}"
  registry_curl --head --output /dev/null --write-out '%{http_code}' \
    --header "Authorization: Bearer ${token}" \
    --header 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json' \
    "https://${IMAGE_REGISTRY}/v2/${repo}/manifests/${tag}" || true
}
