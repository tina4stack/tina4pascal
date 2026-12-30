#!/bin/sh
# What one program copies is what another one pastes.   tests/cli/test_clipboard.sh
# macOS: as an app started from the Dock, which has no locale. Linux: on an X display (xvfb-run), read with xclip.
set -e
here=$(cd "$(dirname "$0")/.." && pwd); src="$here/../src"; d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
if [ "$(uname)" = Linux ]; then
  fpc -Mdelphi -Fu"$src" -FU"$d" -FE"$d" "$here/clipboard_app.pas" > "$d/log" 2>&1 || { tail -5 "$d/log"; exit 1; }
  for how in short long; do
    (cd "$d" && exec ./clipboard_app $how) & app=$!
    n=0; until [ -s "$d/said" ] || [ $n = 50 ]; do sleep 0.1; n=$((n + 1)); done; sleep 0.3
    timeout 10 xclip -o -selection clipboard > "$d/got" || true
    timeout 10 xclip -o -selection clipboard -t TARGETS | grep -q UTF8_STRING || { echo "  FAIL $how: it doesn't say what it has"; kill $app; exit 1; }
    cmp -s "$d/said" "$d/got" && echo "  ok   $how text, letter for letter" || { echo "  FAIL $how text: $(head -c 80 "$d/got")"; kill $app; exit 1; }
    printf other | xclip -selection clipboard; sleep 0.3
    [ "$(timeout 10 xclip -o -selection clipboard)" = other ] || { echo "  FAIL another program can't copy after it"; kill $app; exit 1; }
    kill $app; wait $app 2>/dev/null || true; rm "$d/said"
  done
  exit 0
fi
fpc -Mdelphi -Fu"$src" -FU"$d" -FE"$d" "$here/test_clipboard.pas" > "$d/log" 2>&1 || { tail -5 "$d/log"; exit 1; }
printf '#!/bin/sh\nexec /usr/bin/pbcopy -pboard ruler\n' > "$d/pbcopy"; chmod +x "$d/pbcopy"
for how in short long; do
  env -i PATH="$d:/usr/bin:/bin" TMPDIR="$d/" "$d/test_clipboard" $how > "$d/said" || { cat "$d/said"; exit 1; }
  LC_CTYPE=UTF-8 /usr/bin/pbpaste -pboard ruler > "$d/got"
  cmp -s "$d/said" "$d/got" && echo "  ok   $how text, letter for letter" || { echo "  FAIL $how text: $(head -c 80 "$d/got")"; exit 1; }
done
