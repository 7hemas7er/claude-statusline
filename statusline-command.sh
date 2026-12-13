#!/usr/bin/env bash
# ~/.claude/statusline-command.sh
# Riga 1 della statusline: identita' PS1 (user@host:dir) + modello + contesto.
# Prima usava gsd-statusline.js (plugin GSD); dal 2026-11-01 il segmento contesto
# e' nativo, letto dal JSON che Claude Code passa in stdin. Se gsd-statusline.js
# torna a esistere, viene usato al posto del segmento nativo.

# printf di bash usa il separatore decimale della locale: con it_IT/de_DE "1.23"
# dal JSON e' un numero non valido. Forza il punto, mantenendo l'UTF-8 per i testi.
if [ -n "${LC_ALL:-}" ]; then export LC_CTYPE="$LC_ALL"; unset LC_ALL; fi
export LC_NUMERIC=C

# Toglie i caratteri di controllo dai testi che arrivano dal repo o dal filesystem:
# nomi di cartella e STATE.md possono contenere sequenze per il terminale.
clean() { printf '%s' "$1" | jq -Rrs 'gsub("\\p{Cc}"; "")' 2>/dev/null; }

# Numero di token da "400000", "400k", "1M", "1.5M". Con $2=flag un numero nudo da
# 100 a 1000 vale migliaia, come per --autocompact e /autocompact.
parse_tokens() {
  awk -v v="$1" -v flag="${2:-}" 'BEGIN{
    v = tolower(v)
    if (v !~ /^[0-9]+(\.[0-9]+)?[km]?$/) exit
    n = v + 0
    if (v ~ /k$/) n *= 1000
    else if (v ~ /m$/) n *= 1000000
    else if (flag != "" && n >= 100 && n <= 1000) n *= 1000
    printf "%d", n }'
}

fmt_tokens() {
  awk -v n="$1" 'BEGIN{
    if (n >= 1000000) { s = sprintf("%.1f", n / 1000000); sub(/\.0$/, "", s); printf "%sM", s }
    else printf "%dk", n / 1000 }'
}

# Valore di --autocompact nella riga di comando di Claude Code, risalendo i processi
# genitori (statusline-git.sh, la shell di Claude Code, claude).
autocompact_flag() {
  local p=$PPID args i
  for i in 1 2 3 4 5; do
    [ -n "$p" ] && [ "$p" -gt 1 ] 2>/dev/null || return
    args=$(ps -o args= -p "$p" 2>/dev/null)
    case "$args" in
      *--autocompact=*) args=${args#*--autocompact=}; printf '%s' "${args%% *}"; return ;;
      *"--autocompact "*) args=${args#*--autocompact }; printf '%s' "${args%% *}"; return ;;
    esac
    p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')
  done
}

# Finestra di auto-compact della sessione, nell'ordine di precedenza di Claude Code:
# CLAUDE_CODE_AUTO_COMPACT_WINDOW, --autocompact, poi le impostazioni (gestite,
# locali del progetto, del progetto, dell'utente), dove modelSettings.<modello>
# vince sul autoCompactWindow generale dello stesso file. "auto" o nessun valore:
# 400k sui modelli con finestra nativa da 1M, altrimenti la finestra del modello.
# Sempre fra 100k e la finestra del modello. Imposta win e win_src.
compact_window() {
  local size=$1 v="" src="" n f id pd
  case "${DISABLE_COMPACT:-}${DISABLE_AUTO_COMPACT:-}" in
    *1*|*true*) win=$size; win_src="off"; return ;;
  esac
  if [ -n "${CLAUDE_CODE_AUTO_COMPACT_WINDOW:-}" ]; then
    v=$(parse_tokens "$CLAUDE_CODE_AUTO_COMPACT_WINDOW"); src="env"
  fi
  if [ -z "$v" ]; then
    v=$(autocompact_flag)
    if [ -n "$v" ]; then
      [ "$(printf '%s' "$v" | tr 'A-Z' 'a-z')" = auto ] || v=$(parse_tokens "$v" flag)
      src="flag"
    fi
  fi
  if [ -z "$v" ]; then
    id=$(printf '%s' "$input" | jq -r '.model.id // empty' 2>/dev/null)
    id=${id%\[*\]}
    pd=$(printf '%s' "$input" | jq -r '.workspace.project_dir // .workspace.current_dir // empty' 2>/dev/null)
    for f in "/Library/Application Support/ClaudeCode/managed-settings.json" \
             /etc/claude-code/managed-settings.json \
             ${pd:+"$pd/.claude/settings.local.json" "$pd/.claude/settings.json"} \
             "$HOME/.claude/settings.json"; do
      [ -f "$f" ] || continue
      v=$(jq -r --arg m "$id" '
        ((.modelSettings // {})[$m].autoCompactWindow // .autoCompactWindow) // empty
        | tostring' "$f" 2>/dev/null)
      [ -n "$v" ] && { src="settings"; break; }
    done
  fi
  if [ -z "$v" ] || [ "$(printf '%s' "$v" | tr 'A-Z' 'a-z')" = auto ]; then
    win_src="auto"
    if [ "$size" -ge 1000000 ]; then win=400000; else win=$size; fi
    return
  fi
  n=$(parse_tokens "$v")
  if [ -z "$n" ]; then win=$size; win_src="auto"; return; fi
  [ "$n" -lt 100000 ] && n=100000
  [ "$n" -gt "$size" ] && n=$size
  win=$n; win_src=$src
}

input=$(cat)

user=$(whoami)
host=$(hostname -s)
dir=$(printf '%s' "$input" | jq -r '.workspace.current_dir // empty' 2>/dev/null)
[ -z "$dir" ] && dir=$(pwd)
short_dir=$(clean "$(basename "$dir")")

gsd="$HOME/.claude/hooks/gsd-statusline.js"
if [ -f "$gsd" ] && command -v node >/dev/null 2>&1; then
  rest=$(printf '%s' "$input" | node "$gsd" 2>/dev/null)
else
  model=$(printf '%s' "$input" | jq -r '.model.display_name // empty' 2>/dev/null)
  used=$(printf '%s' "$input" | jq -r '.context_window.used_percentage // empty' 2>/dev/null)
  size=$(printf '%s' "$input" | jq -r '.context_window.context_window_size // empty' 2>/dev/null)
  tokens=$(printf '%s' "$input" | jq -r '.context_window.total_input_tokens // empty' 2>/dev/null)
  rest=""
  [ -n "$model" ] && rest="$model"

  # Finestra di auto-compact. context_window_size e' il massimo del modello (1M su
  # Opus 5.5), ma dalla v2.1.336 used_percentage e' calcolato sulla finestra di
  # auto-compact, che il JSON non riporta: va ricavata dalla configurazione.
  win=""; win_src=""
  if [ -n "$size" ] && [ "$size" -gt 0 ] 2>/dev/null; then
    compact_window "$size"
    # Controllo incrociato: se la percentuale di Claude Code non torna con la
    # finestra trovata (per esempio auto-compact spento da /config, o un "auto"
    # diverso da 400k), vale quella che risulta dai suoi numeri, segnata con "~".
    # used_percentage e' arrotondato all'intero, quindi la finestra sta fra lo e hi:
    # si sceglie il numero piu' tondo che ci cade dentro.
    if [ -n "$tokens" ] && [ -n "$used" ]; then
      derived=$(awk -v t="$tokens" -v u="$used" -v w="$win" -v s="$size" 'BEGIN{
        if (u < 5 || t <= 0) exit
        mine = t * 100 / w
        if (mine - u <= 1.5 && u - mine <= 1.5) exit
        d = t * 100 / u; lo = t * 100 / (u + 0.5); hi = t * 100 / (u - 0.5)
        if (d > s * 1.05) exit
        if (hi >= s) { printf "%d", s; exit }
        split("100000 50000 10000 1000", st, " ")
        for (i = 1; i <= 4; i++) {
          c = int(d / st[i] + 0.5) * st[i]
          if (c >= lo && c <= hi) { printf "%d", c; exit }
        }
        printf "%d", d }')
      [ -n "$derived" ] && { win=$derived; win_src="~"; }
    fi
    # Percentuale ricalcolata sui token: Claude Code la arrotonda all'intero.
    if [ -n "$tokens" ] && [ "$tokens" -gt 0 ] 2>/dev/null; then
      used=$(awk -v t="$tokens" -v w="$win" 'BEGIN{printf "%.1f", t * 100 / w}')
    fi
  fi

  if [ -n "$used" ]; then
    # barra a 10 blocchi, colore: verde <50, giallo 50-79, rosso >=80
    filled=$(awk -v u="$used" 'BEGIN{printf "%d", (u+5)/10}')
    [ "$filled" -gt 10 ] && filled=10
    bar=""
    for i in $(seq 1 10); do
      if [ "$i" -le "$filled" ]; then bar="${bar}▰"; else bar="${bar}▱"; fi
    done
    code=$(awk -v u="$used" 'BEGIN{c=32; if(u>=50)c=33; if(u>=80)c=31; print c}')
    ctx=$(printf '\033[%dmctx %s %.0f%%\033[0m' "$code" "$bar" "$used")
    if [ -n "$win" ]; then
      label="/$(fmt_tokens "$win")"
      case "$win_src" in
        auto) label="$label auto" ;;
        "~")  label="~$label" ;;
      esac
      [ "$win" -lt "$size" ] && label="$label · max $(fmt_tokens "$size")"
      ctx="$ctx $(printf '\033[2m%s\033[0m' "$label")"
    fi
    rest="${rest:+$rest } $ctx"
  fi
fi

printf '\033[01;32m%s@%s\033[00m:\033[01;34m%s\033[00m │ %s' "$user" "$host" "$short_dir" "$rest"
