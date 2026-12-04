#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

"$ROOT/scripts/build.sh"

mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Zapret.app"
cp -R "$ROOT/dist/Zapret.app" "$HOME/Applications/Zapret.app"

echo "✓ Установлено: $HOME/Applications/Zapret.app"
echo "  Если macOS ругается на неизвестного разработчика:"
echo "  ПКМ по приложению → Открыть → Открыть"
open "$HOME/Applications/Zapret.app"
