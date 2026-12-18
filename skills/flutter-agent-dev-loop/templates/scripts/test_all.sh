#!/usr/bin/env bash
# Run every test suite in the repo, keep going past failures, then list what
# failed and exit 1. `flutter test` at the root only runs the root test/
# directory, so packages and non-Dart tests run nowhere else unless listed here.
#
#   bash scripts/test_all.sh                     # everything
#   bash scripts/test_all.sh test/foo_test.dart  # args go to the root app's run only
#
# Edit the EXTRA section for anything else you test (Python helpers, a
# format check, a content audit).
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
failed=()

echo "▶ format check"
dart format --output=none --set-exit-if-changed lib test >/dev/null || failed+=("format (run: dart format lib test)")

echo "▶ analyze"
flutter analyze --no-fatal-infos >/dev/null || failed+=("analyze (run: flutter analyze)")

echo "▶ app: flutter test $*"
flutter test "$@" || failed+=("app")

# Packages under packages/ (pub workspace members or path deps).
for pubspec in packages/*/pubspec.yaml; do
  [[ -f "$pubspec" ]] || continue
  dir=$(dirname "$pubspec")
  [[ -d "$dir/test" ]] || continue
  if grep -qE '^ +sdk: flutter' "$pubspec"; then runner=(flutter test); else runner=(dart test); fi
  echo "▶ $dir: ${runner[*]}"
  (cd "$dir" && "${runner[@]}") || failed+=("$dir")
done

# ---- EXTRA: project-specific suites ----------------------------------------
# echo "▶ scripts: python3 -m unittest discover scripts"
# python3 -m unittest discover -s scripts -p 'test_*.py' || failed+=("scripts")

if [[ ${#failed[@]} -gt 0 ]]; then
  echo "✘ failed:"; printf '   - %s\n' "${failed[@]}"
  exit 1
fi
echo "✔ all passed"
