# shellcheck shell=bash
# Sourced by bin/mini and by test/run. bash 3.2 (macOS) runs this.
#
# A "mini" pane is a pane P (say %5) that is drawn at a smaller font. P is
# moved into a hidden window, and a stand-in pane (%9) that waits and prints
# nothing takes its slot. The hidden window is sized slot / scale, and the
# stand-in carries @tmuxy-pane-mirror %5, so tmuxy draws %5's screen scaled
# into the stand-in's box and sends its keys to %5.

MINI_IDX=7300
MINI_HOOKS="window-layout-changed client-resized pane-exited after-kill-pane window-unlinked"
MINI_DEFAULT_SCALE=0.5
MINI_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)

die() {
  echo "mini: $1" >&2
  exit "${2:-1}"
}

# --- talking to tmux --------------------------------------------------------

# The tmux server: a socket path, from the caller (a hook passes
# #{socket_path}), TMUXY_MINI_SOCKET, or the TMUX of the pane we run in.
mini_socket() {
  local sock=${1:-${TMUXY_MINI_SOCKET:-}}
  [ -n "$sock" ] || { sock=${TMUX:-}; sock=${sock%%,*}; }
  [ -n "$sock" ] || die "no tmux server: run it inside tmux, or give the socket" 4
  MINI_SOCK=$sock
  MINI_TMUX=${TMUX_BIN:-tmux} # the client for reads
  # The tmux a run-shell job runs: by path, as the server's PATH may differ.
  MINI_INNER_TMUX=$(command -v tmux 2>/dev/null || echo tmux)
}

# A read: safe beside a control client (display-message, list-*, show-*).
tm() {
  "$MINI_TMUX" -S "$MINI_SOCK" "$@"
}

# A mutation. A tmux client that changes things while a control-mode client
# is attached can crash the server (docs/TMUX.md), so every mutation goes
# through `tmux run-shell`, which runs it inside the server, as the tmuxy CLI
# does. THE ONLY PLACE a plugin command mutates tmux. Prints what the
# command printed; fails with its output when it fails.
#
# run-shell format-expands its string against the active pane, so every # is
# doubled: the inner tmux gets #{pane_id} and so on as written.
tm_do() {
  local inner arg out status=0
  inner=$(printf '%q -S %q' "$MINI_INNER_TMUX" "$MINI_SOCK")
  for arg in "$@"; do inner="$inner $(printf '%q' "$arg")"; done
  inner="$inner 2>&1"
  out=$(tm run-shell -- "${inner//#/##}" 2>&1) || status=$?
  printf '%s\n' "$out"
  return $status
}

# `tm_do`, discarding what it prints, dying when it fails.
tm_must() {
  local out
  out=$(tm_do "$@") || die "tmux $1 failed: $out"
}

pane_exists() {
  tm display-message -p -t "$1" '#{pane_id}' >/dev/null 2>&1
}

pane_fmt() { # pane, format
  tm display-message -p -t "$1" "$2" 2>/dev/null
}

valid_pane() {
  [[ ${1:-} =~ ^%[0-9]+$ ]]
}

# --- settings -----------------------------------------------------------------

valid_scale() {
  [[ $1 =~ ^(0?\.[0-9]+|1(\.0+)?)$ ]] &&
    awk -v s="$1" 'BEGIN { exit !(s >= 0.25 && s <= 1) }'
}

# The scale setting: TMUXY_MINI_SCALE, else the command's context (the
# setting tmuxy gives it), else 0.5.
setting_scale() {
  local s=${TMUXY_MINI_SCALE:-}
  if [ -z "$s" ] && [ -n "${TMUXY_PLUGIN_CONTEXT_JSON:-}" ]; then
    s=$(printf '%s' "$TMUXY_PLUGIN_CONTEXT_JSON" |
      sed -n 's/.*"scale"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
  fi
  printf '%s\n' "${s:-$MINI_DEFAULT_SCALE}"
}

# floor(cells / scale), at least 1 and at most tmux's own limit.
scaled() { # cells, scale
  awk -v c="$1" -v s="$2" 'BEGIN { n = int(c / s + 1e-9); if (n < 1) n = 1; if (n > 10000) n = 10000; print n }'
}

# --- the lock -------------------------------------------------------------------
# on, off and sync change several things in a row; a hook's sync must not run
# in the middle of an `on`. A sync that finds the lock taken leaves a note
# and the holder runs it once it is done.

lock_path() {
  printf '%s/tmuxy-mini-%s-%s\n' "${TMPDIR:-/tmp}" "$(id -u)" "$(printf '%s' "$MINI_SOCK" | cksum | cut -d' ' -f1)"
}

# lock_take wait|try
lock_take() {
  local lock tries=0
  lock=$(lock_path)
  while ! mkdir "$lock" 2>/dev/null; do
    # a holder that died leaves its lock behind
    if [ -n "$(find "$lock" -maxdepth 0 -mmin +1 2>/dev/null)" ]; then
      rmdir "$lock" 2>/dev/null || true
      continue
    fi
    if [ "$1" = try ]; then
      : >"$lock.pending"
      return 1
    fi
    tries=$((tries + 1))
    [ "$tries" -lt 100 ] || die "another mini command has run for too long"
    sleep 0.1
  done
}

lock_drop() {
  rmdir "$(lock_path)" 2>/dev/null || true
}

# --- what exists -----------------------------------------------------------------

# One line per stand-in: "<stand-in> <real pane>".
standins() {
  tm list-panes -a -F '#{pane_id} #{@tmuxy-pane-mirror}' 2>/dev/null | awk '$2 ~ /^%[0-9]+$/'
}

# One line per mini window: "<window> <stand-in>".
mini_windows() {
  tm list-windows -a -F '#{window_id} #{@tmuxy-mini-of}' 2>/dev/null | awk '$2 ~ /^%[0-9]+$/'
}

real_of() { # a stand-in's real pane, "" when it is not one
  local m
  m=$(pane_fmt "$1" '#{@tmuxy-pane-mirror}') || return 0
  [[ $m =~ ^%[0-9]+$ ]] && printf '%s\n' "$m"
  return 0
}

standin_of() { # a real pane's stand-in, "" when none
  standins | awk -v n="$1" '$2 == n { print $1; exit }'
}

# --- pane groups ------------------------------------------------------------------
# A tmuxy pane group is options on its members: @tmuxy-group-id, and
# @tmuxy-group-pos for the order. The member shown is in the tab, the others in
# the stash session, and tmuxy switches them with swap-pane. While a pane is
# mini its stand-in IS the member: it carries those options and what tmuxy arms
# a member with (remain-on-exit and a pane-died hook, which brings a sibling
# into the slot when the member ends). What belongs to the program stays on the
# real pane: @tmuxy-label (`pane send -t <label>` must reach the program),
# @tmuxy-pane-state, the title.

STASH_SESSION=__tmuxy_stash

group_of() { # a pane's group, "" when it is in none
  local g
  g=$(pane_fmt "$1" '#{@tmuxy-group-id}') || return 0
  [[ $g =~ ^g[0-9]+$ ]] && printf '%s\n' "$g"
  return 0
}

# Give every member of a group its place. A member without one is ordered by
# its pane id, which a stand-in does not share with its pane.
group_number() { # group
  local pane i=0 list=()
  while read -r pane; do
    [ "$i" = 0 ] || list+=(\;)
    list+=(set-option -p -t "$pane" @tmuxy-group-pos "$i")
    i=$((i + 1))
  done < <(tm list-panes -a -F '#{pane_id} #{@tmuxy-group-id} #{@tmuxy-group-pos}' |
    awk -v g="$1" '$2 == g && !seen[$1]++ { print ($3 == "" ? 4294967295 : $3), substr($1, 2) }' | sort -n -k1,1 -k2,2 | awk '{ print "%" $2 }')
  [ "$i" = 0 ] || tm_must "${list[@]}"
}

# Move what tmuxy arms a member with. Its hook names the pane it is on, so the
# id in it changes too.
group_arm_move() { # from, to
  local from=$1 to=$2 line name value list=()
  while read -r line; do
    name=${line%% *}
    value=${line#* }
    [[ $value =~ ^(.*[^0-9%])$from([^0-9].*)?$ ]] || continue
    list+=(set-option -p -t "$to" remain-on-exit on \;
      set-hook -p -t "$to" "$name" "${BASH_REMATCH[1]}$to${BASH_REMATCH[2]:-}" \;
      set-hook -pu -t "$from" "$name" \;)
  done < <(tm show-hooks -p -t "$from" pane-died 2>/dev/null)
  [ ${#list[@]} -gt 0 ] || return 0
  tm_must "${list[@]}" set-option -pu -t "$from" remain-on-exit
}

# A stand-in whose pane is gone. In a group it ends as any member does: its
# program stops and tmuxy's hook shows a sibling in its slot, where a killed
# pane would take the slot, and the group's place in the tab, with it.
standin_end() { # stand-in
  local dead pid
  if [ -n "$(group_of "$1")" ] && tm show-hooks -p -t "$1" pane-died 2>/dev/null | grep -q ' '; then
    read -r dead pid < <(pane_fmt "$1" '#{pane_dead} #{pane_pid}')
    [ "$dead" != 1 ] || return 0 # tmuxy's hook is closing it
    if [[ ${pid:-} =~ ^[0-9]+$ ]] && [ "$pid" -gt 1 ]; then
      kill -TERM -- "-$pid" 2>/dev/null && return 0
    fi
  fi
  tm_do kill-pane -t "$1" >/dev/null || true
}

# --- hooks -----------------------------------------------------------------------

hooks_installed() {
  # session hooks (-g) and window hooks (-gw: layout-changed, pane-exited)
  { tm show-hooks -g; tm show-hooks -gw; } 2>/dev/null | grep -c "\[$MINI_IDX\]" || true
}

# The command a hook runs: this checkout's bin/mini, with the socket. Each
# `on` installs it again, since an update moves the plugin to another dir.
hook_command() {
  case $MINI_DIR in
    *[\'\"\\\$\#]*) die "the plugin's directory has a character a hook cannot carry: $MINI_DIR" ;;
  esac
  # tmux reads the double quotes, the shell the single ones.
  printf '%s\n' "run-shell -b \"'$MINI_DIR/bin/mini' sync '#{socket_path}'\""
}

# Our own array index only: the user's hooks, at any other index, stay.
hooks_install() {
  local h cmd
  cmd=$(hook_command)
  for h in $MINI_HOOKS; do
    tm_must set-hook -g "$h[$MINI_IDX]" "$cmd"
  done
}

hooks_remove() {
  local h
  [ "$(hooks_installed)" -gt 0 ] || return 0
  for h in $MINI_HOOKS; do
    tm_do set-hook -gu "$h[$MINI_IDX]" >/dev/null || true
  done
}

# --- on -------------------------------------------------------------------------

mini_on() { # real pane
  local n=$1 scale s h idx pane_idx win_id sess_id cols rows hcols hrows active out flag group give=() drop=()
  valid_pane "$n" || die "'$n' is not a pane id (%N)" 2
  scale=$(setting_scale)
  valid_scale "$scale" || die "scale '$scale' is not between 0.25 and 1" 2
  pane_exists "$n" || die "no pane $n" 3
  [ -z "$(real_of "$n")" ] || die "$n is a mini's stand-in already; use off" 2
  [ -z "$(standin_of "$n")" ] || die "$n is already mini (stand-in $(standin_of "$n"))" 0
  [ "$(pane_fmt "$n" '#{@tmuxy-window-type}')" != hidden ] || die "$n is in a hidden window" 2
  [ "$(pane_fmt "$n" '#{session_name}')" != "$STASH_SESSION" ] || die "$n is not the member its pane group shows: switch to it first" 2

  read -r cols rows active pane_idx win_id sess_id < <(pane_fmt "$n" '#{pane_width} #{pane_height} #{pane_active} #{pane_index} #{window_id} #{session_id}')
  [[ $win_id =~ ^@[0-9]+$ ]] || die "no pane $n" 3
  flag=-v
  [ "$rows" -ge 2 ] || flag=-h
  [ "${cols}x${rows}" != "1x1" ] || die "$n is too small to draw as a mini"

  # One command list, so tmuxy never draws a step of it: not the split in
  # $n's tab, nor the new window untagged (a tab for a moment). In order:
  # split the stand-in beside $n, break it out to a free index, tag that
  # window hidden and the stand-in a mirror, swap ($n goes into the hidden
  # window, the stand-in takes its slot) and size the hidden window to what
  # the slot shows at this scale. Never new-window: it crashes tmux 3.5a.
  # The stand-in's id is not known until the list has run: until the break it
  # is the pane after $n, then the only pane of the hidden window.
  # It starts in $n's folder, so a tab named after the active pane's folder
  # keeps its name once the stand-in is the active pane.
  idx=$(tm list-windows -t "$sess_id" -F '#{window_index}' | sort -n | tail -n 1)
  idx=$((idx + 1))
  hcols=$(scaled "$cols" "$scale")
  hrows=$(scaled "$rows" "$scale")
  h="$sess_id:$idx"
  # In a pane group the stand-in takes $n's place in it, in the same list.
  group=$(group_of "$n")
  if [ -n "$group" ]; then
    group_number "$group"
    give=(set-option -p -t "$h" @tmuxy-group-id "$group" \;
      set-option -p -t "$h" @tmuxy-group-pos "$(pane_fmt "$n" '#{@tmuxy-group-pos}')" \;)
    drop=(set-option -pu -t "$n" @tmuxy-group-id \; set-option -pu -t "$n" @tmuxy-group-pos \;
      set-option -g @tmuxy-group-rev "mini-$$-$n" \;)
  fi
  out=$(tm_do splitw -d "$flag" -c "$(pane_fmt "$n" '#{pane_current_path}')" -P -F '#{pane_id}' -t "$n" -- "'$MINI_DIR/bin/stand-in'" \; \
    breakp -d -s "$win_id.$((pane_idx + 1))" -n tmuxy-mini -t "$h" \; \
    set-option -w -t "$h" @tmuxy-window-type hidden \; \
    set-option -w -F -t "$h" @tmuxy-mini-of '#{pane_id}' \; \
    set-option -w -t "$h" @tmuxy-mini-scale "$scale" \; \
    set-option -p -t "$h" @tmuxy-pane-mirror "$n" \; \
    ${give[@]+"${give[@]}"} \
    swap-pane -d -s "$n" -t "$h" \; \
    ${drop[@]+"${drop[@]}"} \
    resize-window -t "$h" -x "$hcols" -y "$hrows") || {
    s=$(printf '%s\n' "$out" | grep -E '^%[0-9]+$' | head -n 1)
    [ -z "$s" ] || tm_do kill-pane -t "$s" >/dev/null || true
    die "could not make $n mini: $out"
  }
  s=$(printf '%s\n' "$out" | grep -E '^%[0-9]+$' | head -n 1)
  valid_pane "$s" || die "could not make the stand-in: $out"
  [ -z "$group" ] || group_arm_move "$n" "$s"
  [ "$active" != 1 ] || tm_must select-pane -t "$s"

  hooks_install
  echo "$n is mini: stand-in $s, ${hcols}x${hrows} behind ${cols}x${rows}"
}

# --- off ------------------------------------------------------------------------

mini_off() { # a real pane or its stand-in
  local p=$1 n s active win out group pos list
  valid_pane "$p" || die "'$p' is not a pane id (%N)" 2
  pane_exists "$p" || die "no pane $p" 3
  n=$(real_of "$p")
  if [ -n "$n" ]; then
    s=$p
  else
    s=$(standin_of "$p")
    [ -n "$s" ] || die "$p is not mini" 2
    n=$p
  fi
  pane_exists "$n" || die "the pane behind $s is gone (mini sync cleans up)" 3
  active=$(pane_fmt "$s" '#{pane_active}')
  win=$(pane_fmt "$n" '#{window_id}')

  # $n goes back to the stand-in's slot; the stand-in lands in the hidden
  # window, alone, and goes with it.
  # Its place in a pane group is read now: it may have moved, joined or left
  # one while it was mini.
  list=(swap-pane -d -s "$s" -t "$n")
  group=$(group_of "$s")
  if [ -n "$group" ]; then
    group_number "$group"
    pos=$(pane_fmt "$s" '#{@tmuxy-group-pos}')
    list+=(\; set-option -p -t "$n" @tmuxy-group-id "$group"
      \; set-option -p -t "$n" @tmuxy-group-pos "$pos"
      \; set-option -pu -t "$s" @tmuxy-group-id \; set-option -pu -t "$s" @tmuxy-group-pos
      \; set-option -g @tmuxy-group-rev "mini-$$-$s")
  fi
  tm_must "${list[@]}"
  [ -z "$group" ] || group_arm_move "$s" "$n"
  [ "$active" != 1 ] || tm_must select-pane -t "$n"
  out=$(tm_do kill-window -t "$win") || true
  # the window is the stand-in's alone now; if tmux held it, kill the pane
  pane_exists "$s" && tm_do kill-pane -t "$s" >/dev/null || true
  echo "$n is back at full size"
  mini_gc_hooks
}

# Hooks stay while a mini exists.
mini_gc_hooks() {
  if [ -z "$(standins)" ] && [ -z "$(mini_windows)" ]; then
    hooks_remove
  fi
}

# --- sync -----------------------------------------------------------------------

# A window's size to match its stand-in's slot.
size_hidden() { # stand-in, real pane, scale
  local s=$1 n=$2 scale=$3 cols rows hw hcols hrows have
  read -r cols rows < <(pane_fmt "$s" '#{pane_width} #{pane_height}')
  [ -n "$cols" ] || return 0
  hw=$(pane_fmt "$n" '#{window_id}')
  [ "$(pane_fmt "$n" '#{@tmuxy-window-type}')" = hidden ] || return 0
  hcols=$(scaled "$cols" "$scale")
  hrows=$(scaled "$rows" "$scale")
  have=$(pane_fmt "$n" '#{window_width}x#{window_height}')
  [ "$have" = "${hcols}x${hrows}" ] || tm_do resize-window -t "$hw" -x "$hcols" -y "$hrows" >/dev/null || true
}

mini_sync() {
  local s n w of scale all
  all=" $(tm list-panes -a -F '#{pane_id}' 2>/dev/null | tr '\n' ' ')"
  # a stand-in whose pane is gone goes; the others follow their slot
  while read -r s n; do
    [ -n "$s" ] || continue
    case $all in
      *" $n "*)
        scale=$(pane_fmt "$n" '#{@tmuxy-mini-scale}')
        valid_scale "${scale:-}" || scale=$(pane_fmt "$(pane_fmt "$n" '#{window_id}')" '#{@tmuxy-mini-scale}')
        valid_scale "${scale:-}" || scale=$MINI_DEFAULT_SCALE
        size_hidden "$s" "$n" "$scale"
        ;;
      *) standin_end "$s" ;;
    esac
  done < <(standins)
  # a hidden window whose stand-in is gone goes, and its pane with it
  all=" $(tm list-panes -a -F '#{pane_id}' 2>/dev/null | tr '\n' ' ')"
  while read -r w of; do
    [ -n "$w" ] || continue
    case $all in
      *" $of "*) ;;
      *) tm_do kill-window -t "$w" >/dev/null || true ;;
    esac
  done < <(mini_windows)
  mini_gc_hooks
}

mini_status() { # [pane]
  local p=${1:-} s n scale line found=0
  while read -r s n; do
    [ -n "$s" ] || continue
    if [ -n "$p" ] && [ "$p" != "$s" ] && [ "$p" != "$n" ]; then continue; fi
    found=1
    scale=$(pane_fmt "$n" '#{@tmuxy-mini-scale}')
    line=$(pane_fmt "$s" '#{pane_width}x#{pane_height}')
    if pane_exists "$n"; then
      echo "$n: mini, stand-in $s, ${line} shows $(pane_fmt "$n" '#{window_width}x#{window_height}') (scale ${scale:-?})"
    else
      echo "$n: gone; stand-in $s waits for mini sync"
    fi
  done < <(standins)
  if [ "$found" = 0 ]; then
    if [ -n "$p" ]; then echo "$p: not mini"; else echo "no mini panes"; fi
  fi
  echo "hooks: $(hooks_installed) installed"
}

mini_toggle() {
  local p=$1
  valid_pane "$p" || die "'$p' is not a pane id (%N)" 2
  pane_exists "$p" || die "no pane $p" 3
  if [ -n "$(real_of "$p")" ] || [ -n "$(standin_of "$p")" ]; then
    mini_off "$p"
  else
    mini_on "$p"
  fi
}
