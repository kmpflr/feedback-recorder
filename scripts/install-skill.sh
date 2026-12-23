#!/bin/zsh
# Install the portable feedback or meeting notes skill for either coding agent.
set -euo pipefail
caller="$PWD"
cd "$(dirname "$0")/.."

agent="${1:-}"
if [[ "$agent" == "--help" || "$agent" == "-h" || -z "$agent" ]]; then
  echo 'Usage: scripts/install-skill.sh codex|claude-code|both [--skill feedback|meeting-notes] [--dest <skill-folder>]'
  echo 'Installs the feedback skill unless told otherwise.'
  echo 'Codex: ~/.agents/skills/<skill>; Claude Code: ~/.claude/skills/<skill>'
  [[ -n "$agent" ]] && exit 0 || exit 2
fi
shift
custom_destination=""
skill="feedback"
while (( $# )); do
  if (( $# < 2 )) || [[ -z "$2" ]]; then echo "$1 needs a value." >&2; exit 2; fi
  case "$1" in
    --dest)
      if [[ "$agent" == "both" ]]; then echo 'Use --dest <skill-folder> with one agent only.' >&2; exit 2; fi
      custom_destination="$2"
      [[ "$2" == /* ]] || custom_destination="$caller/$2" ;;
    --skill) skill="$2" ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
  shift 2
done
case "$skill" in
  feedback) files=(skill/SKILL.md skill/session_tail.py skill/add_vocab.py) ;;
  meeting-notes) files=(skill-meeting-notes/SKILL.md skill-meeting-notes/session_tail.py) ;;
  *) echo "Unknown skill: $skill" >&2; exit 2 ;;
esac

install_for() {
  local target="$1" destination="$2"
  [[ -n "$custom_destination" ]] && destination="$custom_destination"
  if [[ "$destination" -ef "${files[1]:h}" ]]; then
    echo "$skill for $target is linked to this checkout: $destination"
    return
  fi
  mkdir -p "$destination"
  # An installed skill may have been edited since. Keep that version beside the new one.
  if [[ -f "$destination/SKILL.md" ]] && ! cmp -s "$files[1]" "$destination/SKILL.md"; then
    local kept="$destination/SKILL.md.replaced-$(date +%Y%m%d-%H%M%S)"
    cp "$destination/SKILL.md" "$kept"
    echo "Kept the SKILL.md that was there as $kept"
  fi
  cp $files "$destination/"
  chmod +x "$destination"/*.py
  echo "Installed $skill for $target: $destination"
}

case "$agent" in
  codex) install_for Codex "$HOME/.agents/skills/$skill" ;;
  claude-code) install_for 'Claude Code' "$HOME/.claude/skills/$skill" ;;
  both)
    install_for Codex "$HOME/.agents/skills/$skill"
    install_for 'Claude Code' "$HOME/.claude/skills/$skill"
    ;;
  *) echo "Unknown agent: $agent" >&2; exit 2 ;;
esac
