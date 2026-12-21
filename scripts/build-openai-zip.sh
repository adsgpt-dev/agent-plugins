#!/usr/bin/env bash
# Builds the ZIP that OpenAI's plugin portal takes for a plugin of this marketplace: the plugin's
# folder as a committed ref has it (not the working tree), with only what OpenAI reads — the Codex
# manifest, the MCP server, the skills, the logo, the README, the privacy policy and the license.
# The Codex manifest leaves out what the Claude directory refuses in a plugin's text and Codex finds
# on its own; the ZIP's manifest adds it for OpenAI: skills, mcpServers, and composerIcon and logo
# with the plugin's Claude icon as assets/logo.png.
#
# Usage: scripts/build-openai-zip.sh [plugin] [ref]
#   plugin  folder under plugins/ (default: adsgpt)
#   ref     branch, tag or commit to build from (default: main)
#
# Writes <plugin>-<version>.zip in the current directory, with the version of the Codex manifest.
set -euo pipefail

plugin="${1:-adsgpt}"
ref="${2:-main}"
root="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
folder="plugins/$plugin"
files=(.codex-plugin .mcp.json skills README.md PRIVACY.md LICENSE)

git -C "$root" rev-parse --verify --quiet "$ref^{commit}" > /dev/null || {
  echo "No such ref: $ref" >&2
  exit 1
}
git -C "$root" cat-file -e "$ref:$folder/.codex-plugin/plugin.json" 2> /dev/null || {
  echo "No Codex manifest at $folder/.codex-plugin/plugin.json in $ref" >&2
  exit 1
}

version="$(git -C "$root" show "$ref:$folder/.codex-plugin/plugin.json" |
  sed -n 's/^  "version": "\(.*\)",$/\1/p')"
out="$PWD/$plugin-$version.zip"

# A tree path makes the plugin's folder the root of the ZIP; each listed file must exist.
for file in "${files[@]}" .claude-plugin/icon.png; do
  git -C "$root" cat-file -e "$ref:$folder/$file" 2> /dev/null || {
    echo "Missing $folder/$file in $ref" >&2
    exit 1
  }
done
git -C "$root" archive --format=zip -o "$out" "$ref:$folder" "${files[@]}"

# The full manifest and the logo replace the plain manifest in the ZIP.
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/.codex-plugin" "$tmp/assets"
git -C "$root" show "$ref:$folder/.claude-plugin/icon.png" > "$tmp/assets/logo.png"
git -C "$root" show "$ref:$folder/.codex-plugin/plugin.json" |
  jq '. + {skills: "./skills/", mcpServers: "./.mcp.json"}
    | .interface += {composerIcon: "./assets/logo.png", logo: "./assets/logo.png"}' \
    > "$tmp/.codex-plugin/plugin.json"
(cd "$tmp" && zip -q "$out" .codex-plugin/plugin.json assets/logo.png)

echo "Built $out from $ref ($(git -C "$root" rev-parse --short "$ref")), version $version:"
unzip -Z1 "$out" | grep -v '/$' | sed 's/^/  /'
