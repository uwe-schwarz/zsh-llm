#!/usr/bin/env zsh
# Smoke test for the real ZLE entry point in share/zsh-llm.zsh.
# Drives an isolated interactive `zsh -f` through a pseudo-terminal and puts a
# fake `zsh-llm` alone on PATH: no provider, credentials, user startup files
# or history file are involved. Run: zsh test/zle-widget-smoke.zsh

emulate -R zsh
setopt err_exit no_unset pipe_fail
zmodload zsh/zpty

root=${0:A:h:h}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/zsh-llm-zle-smoke.XXXXXX")
cleanup() {
  zpty -d smoke 2>/dev/null || true
  rm -r -- $tmp
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

mkdir -- $tmp/bin $tmp/home
# Fake helper: records its arguments and input, then fails or prints a marker command.
cat >$tmp/bin/zsh-llm <<EOF
#!/bin/sh
[ "\$1" = --stdin ] || exit 2
IFS= read -r request
printf '%s %s\n' "\$*" "\$request" >>'$tmp/calls'
read -r mode <'$tmp/mode'
if [ "\$mode" = fail ]; then
  printf 'fake provider failure\n' >&2
  exit 3
fi
printf 'touch %s\n' '$tmp/executed'
EOF
chmod +x $tmp/bin/zsh-llm

fail() { print -u2 -r -- "FAIL: $*"; exit 1 }

drain() { local out; while zpty -rt smoke out 2>/dev/null; do :; done }

wait_for() {
  local i
  for i in {1..200}; do
    drain
    [[ -e $1 ]] && return 0
    sleep 0.05
  done
  fail "timed out waiting for ${1:t}"
}

# exec: the forked zpty child must not run this script's EXIT trap.
zpty smoke "exec env -i HOME=${(q)tmp}/home TERM=dumb ${(q)commands[zsh]} -f -i"
# /etc/zshenv still runs under -f and may reset PATH, so set it afterwards.
# Probe widget (^T) records BUFFER and CURSOR, then clears the line so no
# keystroke can ever submit it.
zpty -w smoke "unset HISTFILE; path=(${(q)tmp}/bin); bindkey -e; PS1='> '; source ${(q)root}/share/zsh-llm.zsh"
zpty -w smoke "__smoke_probe() { print -r -- \$CURSOR >|${(q)tmp}/cursor; print -r -- \$BUFFER >|${(q)tmp}/buffer; zle kill-whole-line; : >|${(q)tmp}/probed }"
zpty -w smoke "zle -N __smoke_probe; bindkey '^T' __smoke_probe; : >|${(q)tmp}/ready"
wait_for $tmp/ready

# run_case MODE TEXT LEFT: type TEXT, move LEFT chars back, press Alt-\, probe.
run_case() {
  print -r -- $1 >|$tmp/mode
  rm -f -- $tmp/probed $tmp/calls
  local keys=$2
  repeat $3 keys+=$'\x02'
  zpty -wn smoke "$keys"$'\e\\\x14'
  wait_for $tmp/probed
  probe_cursor=$(<$tmp/cursor)
  probe_buffer=$(<$tmp/buffer)
  calls=
  if [[ -e $tmp/calls ]]; then calls=$(<$tmp/calls); fi
}

text='list big files'
run_case fail $text 4
[[ $probe_buffer == $text ]] || fail "failure changed buffer to: $probe_buffer"
[[ $probe_cursor == $(( ${#text} - 4 )) ]] || fail "failure moved cursor to $probe_cursor"
[[ $calls == "--stdin $text" ]] || fail "unexpected helper call: $calls"
print 'ok - provider failure keeps buffer and cursor'

run_case ok 'make marker' 2
expected="touch $tmp/executed"
[[ $probe_buffer == $expected ]] || fail "success buffer is: $probe_buffer"
[[ $probe_cursor == ${#expected} ]] || fail "success cursor is $probe_cursor"
[[ $calls == '--stdin make marker' ]] || fail "unexpected helper call: $calls"

run_case ok '   ' 1
[[ $probe_buffer == '   ' && $probe_cursor == 2 ]] || fail 'whitespace buffer changed'
[[ -z $calls ]] || fail "whitespace buffer started the helper: $calls"

# Let the shell run one more command line; the suggestion must still not run.
zpty -w smoke ": >|${(q)tmp}/done"
wait_for $tmp/done
[[ ! -e $tmp/executed ]] || fail 'suggestion was executed'
print 'ok - suggestion lands in the buffer without executing'
print 'ok - whitespace-only buffer starts no helper'
