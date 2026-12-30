#!/bin/bash
# SOSA™ Compliance Linter
# Usage: ./scripts/sosa-lint.sh [--json] [/path/to/agent-or-plugin]

set -e
JSON=false
if [[ ${1:-} == --json ]]; then
  JSON=true
  shift
elif [[ ${2:-} == --json ]]; then
  JSON=true
fi
TARGET="${1:-.}"
ERRORS=0
WARNINGS=0
PILLARS=
FINDINGS=
VERDICT=PASS

human() {
  if ! "$JSON"; then echo "$@"; fi
}

# Escape strings in Bash so the CLI needs no JSON tooling.
json_string() {
  local text=$1 i ch
  printf '"'
  for ((i = 0; i < ${#text}; i++)); do
    ch=${text:i:1}
    case "$ch" in
      '"'|'\') printf '\\%s' "$ch" ;;
      [[:cntrl:]]) printf '\\u%04x' "'$ch" ;;
      *) printf '%s' "$ch" ;;
    esac
  done
  printf '"'
}

finding() {
  local level=$1 message=$2 file=${3:-$TARGET}
  if [[ $level == error ]]; then
    human "  ❌ $message"
    ERRORS=$((ERRORS + 1))
    VERDICT=FAIL
  else
    human "  ⚠️  $message"
    WARNINGS=$((WARNINGS + 1))
  fi
  if "$JSON"; then
    FINDINGS+="${FINDINGS:+,}{\"level\":\"$level\",\"file\":$(json_string "$file"),\"message\":$(json_string "$message")}"
  fi
}

finish_pillar() {
  PILLARS+="${PILLARS:+,}\"$1\":{\"verdict\":\"$VERDICT\",\"findings\":[$FINDINGS]}"
  FINDINGS=
  VERDICT=PASS
}

human "🔍 SOSA™ Compliance Lint — $(date)"
human "Target: $TARGET"
human "---"

# Pillar 1: Supervised — check for approval/escalation patterns
human ""
human "📋 Pillar 1: Supervised"
if grep -rq "approval\|escalat\|human.*confirm\|trust.*gradient" "$TARGET" 2>/dev/null; then
  human "  ✅ Supervision patterns found"
else
  finding warning "No supervision/approval patterns detected"
fi
finish_pillar supervised

# Pillar 2: Orchestrated — check for bloated descriptions
human ""
human "📋 Pillar 2: Orchestrated"
SKILL_FILES=$(find "$TARGET" -name "SKILL.md" -o -name "role-spec.*" -o -name "agent-spec.*" 2>/dev/null | wc -l)
if [ "$SKILL_FILES" -gt 0 ]; then
  human "  ✅ Found $SKILL_FILES role spec file(s)"
else
  finding error "No role spec files found (SKILL.md, role-spec.*, agent-spec.*)"
fi

for f in $(find "$TARGET" -name "SKILL.md" -o -name "*.md" 2>/dev/null); do
  WC=$(wc -w < "$f" 2>/dev/null || echo 0)
  if [ "$WC" -gt 3000 ]; then
    finding warning "$f is $WC words (>3000) — consider trimming" "$f"
  fi
done
finish_pillar orchestrated

# Pillar 3: Secured — check for hardcoded secrets
human ""
human "📋 Pillar 3: Secured"
if grep -rqE "(api[_-]?key|password|secret|token)\s*[:=]\s*['\"][^'\"]{8,}" "$TARGET" --include="*.py" --include="*.js" --include="*.ts" --include="*.json" --include="*.yml" --include="*.yaml" 2>/dev/null; then
  finding error "Potential hardcoded secrets detected!"
else
  human "  ✅ No hardcoded secrets found"
fi
finish_pillar secured

# Pillar 4: Agents — check for formal agent definition
human ""
human "📋 Pillar 4: Agents"
if grep -rq "tools\|tool.*manifest\|capability" "$TARGET" 2>/dev/null; then
  human "  ✅ Tool/capability declarations found"
else
  finding warning "No tool manifest or capability declarations detected"
fi
finish_pillar agents

# Summary
if "$JSON"; then
  LEVEL=compliant
  if [ "$ERRORS" -gt 0 ]; then LEVEL=non-compliant; fi
  printf '{"target":%s,"pillars":{%s},"errors":%d,"warnings":%d,"level":"%s"}\n' \
    "$(json_string "$TARGET")" "$PILLARS" "$ERRORS" "$WARNINGS" "$LEVEL"
fi
human ""
human "---"
human "SOSA™ Lint Results:"
human "  Errors:   $ERRORS"
human "  Warnings: $WARNINGS"

if [ "$ERRORS" -gt 0 ]; then
  human "  ❌ FAILED — fix errors before merging"
  exit 1
else
  human "  ✅ PASSED"
  exit 0
fi
