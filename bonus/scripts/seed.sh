#!/usr/bin/env bash
# Runs inside the GitLab container. Only the commit SHA goes to stdout.
set -euo pipefail
work=$(mktemp -d)
api=http://127.0.0.1/api/v4
project=$api/projects/root%2Frmoutaou-iot
cleanup() {
  if [[ -f "$work/header" ]]; then
    curl -fsS -X DELETE -H @"$work/header" "$api/personal_access_tokens/self" >/dev/null ||
      echo "Check the temporary iot-seed token in GitLab" >&2
  fi
  rm -rf "$work"
}
trap cleanup EXIT
cd "$work"
tar -xf -
export PATH="/opt/gitlab/embedded/bin:$PATH"

# Preserve existing GitLab commits when setup is run again.
head_sha() {
  curl -fsS "$project/repository/branches/main" | ruby -rjson -e 'puts JSON.parse(STDIN.read).dig("commit","id")'
}
if head_sha 2>/dev/null; then exit 0; fi
token=$(gitlab-rails runner '
  user = User.find_by!(username: "root")
  pat = user.personal_access_tokens.create!(name: "iot-seed", scopes: ["api"], expires_at: Date.tomorrow)
  puts pat.token
')
printf 'PRIVATE-TOKEN: %s\n' "$token" > header
if ! curl -fsS -H @header "$project" >/dev/null 2>&1; then
  curl -fsS -H @header -d 'name=rmoutaou-iot&visibility=public' "$api/projects" >/dev/null
fi

ruby -rjson -e '
  actions = ARGV.map { |path| {action: "create", file_path: path, content: File.read(path)} }
  puts JSON.generate(branch: "main", commit_message: "Deploy playground v1", actions: actions)
' deployment.yaml service.yaml > commit.json
curl -fsS -H @header -H 'Content-Type: application/json' --data-binary @commit.json \
  "$project/repository/commits" >/dev/null
head_sha
