#!/bin/bash
# Stands in for ssh in tests and in a trial: says what macOS's ssh says, to the same places, and goes nowhere. What it does is in the
# name of the host: slow-reach.example, fail-refused.example, ask-password.example … `quick-` in front leaves the pauses out.
log=/dev/stderr; tries=3; batch=
[ -e "$0.spy" ] && { printf 'args: %s\n' "$*"; env; } >> "$0.spy"      # a test looks for what should not be there
while [ $# -gt 0 ]; do case "$1" in
  -E) log=$2; shift 2 ;; -F) conf=$2; shift 2 ;; -o|-p|-i) [ "$1" = -p ] && port=$2; [ "$1" = -i ] && key=$2; case "$2" in BatchMode=yes) batch=1 ;; StrictHostKeyChecking=yes) strict=1 ;; NumberOfPasswordPrompts=*) tries=${2#*=} ;; esac; shift 2 ;; --) shift; break ;; *) shift ;;
esac; done
to=${1##*@}; case "$1" in *@*) user=${1%@*} ;; *) user=demo ;; esac; files=${2:-}; port=${port:-22}; ip=203.0.113.7
exec 9>>"$log"
nap() { case "$to" in quick-*) sleep 0.02 ;; *) sleep "$1" ;; esac; }
d() { printf 'debug1: %s:%s():100 (bin=/usr/bin/ssh, pid='$$'): %s\r\n' "$1" "$2" "$3" >&9; }      # a detail
e() { printf '%s:%s():200 (bin=/usr/bin/ssh, pid='$$'): %s\r\n' "$1" "$2" "$3" >&9; }              # an error from a file that is asked about
p() { printf '%s\r\n' "$1" >&9; }                                                              # any other line
address() { d ssh.c load_public_identity_files "identity file ~/.ssh/demo type 2"; nap 0.3; d sshconnect.c ssh_connect_direct "Connecting to $to port $port."; }
reach() { address; nap 0.4; d sshconnect.c ssh_connect_direct "Connecting to $to [$ip] port $port."; }
answer() { reach; nap 0.4; d sshconnect.c ssh_connect_direct "Connection established."; d kex.c kex_exchange_identification "Local version string SSH-2.0-OpenSSH_10.6"; }
key() { answer; nap 0.4; d kex.c kex_exchange_identification "Remote protocol version 2.0, remote software version OpenSSH_9.6"; d sshconnect.c ssh_login "Authenticating to $to:$port as '$user'"; d kex.c kex_send_kexinit "SSH2_MSG_KEXINIT sent"; }
sign() { key; nap 0.4; d sshconnect.c verify_host_key "Server host key: ssh-ed25519 SHA256:demo"; d sshconnect.c check_host_key "Host '$to' is known and matches the ED25519 host key."; d kex.c kex_input_newkeys "SSH2_MSG_NEWKEYS received"; d sshconnect2.c authmethod_get "Next authentication method: publickey"; }
welcome() { e sshconnect2.c ssh_userauth2 "Authenticated to $to ([$ip]:$port) using \"${way:-publickey}\"."; d ssh.c ssh_session2 "Requesting no-more-sessions@openssh.com"; }
# Asks on the terminal, as ssh does, wherever its input comes from. The answer is in $a.
method() { way=$1; d sshconnect2.c input_userauth_failure "Authentications that can continue: publickey,password,keyboard-interactive"; d sshconnect2.c authmethod_get "Next authentication method: $1"; }
secret() { [ -n "$batch" ] && denied; stty -echo </dev/tty; printf '%s' "$1" >/dev/tty; IFS= read -r a </dev/tty; stty echo </dev/tty; printf '\r\n' >/dev/tty; }
denied() { e sshconnect2.c userauth "$user@$to: Permission denied (publickey,password)."; exit 255; }
passwords() {   # $1: what is asked; $2: said before each time but the first
  i=0; while [ $i -lt $tries ]; do
    [ $i -gt 0 ] && [ -n "$2" ] && e sshconnect2.c userauth_passwd "$2"
    secret "$1"; [ "$a" = demo ] && { right=1; nap 1; return; }
    sleep 0.15; i=$((i + 1))   # the server is asked before the next line can be said, however quick it is
  done; }
# The key file has a password of its own, `key demo`. ssh opens the file when the server has said that it would take it.
accepted() { d sshconnect2.c userauth_pubkey "Offering public key: $k ED25519 SHA256:demo explicit"; d sshconnect2.c input_userauth_pk_ok "Server accepts key: $k ED25519 SHA256:demo explicit"; }
ask_key() { secret "$(printf "\\rEnter passphrase for key '%.100s': " "$k")"; }
open_key() {
  k=${key:-/home/demo/.ssh/id_demo}; method publickey; accepted; i=0
  while [ $i -lt $tries ]; do
    ask_key; [ "$a" = 'key demo' ] && { right=1; nap 1; return; }
    [ -z "$a" ] && { d sshconnect2.c load_identity_file "no passphrase given, try next key"; break; }
    d sshconnect2.c load_identity_file "bad passphrase given, try again..."; sleep 0.15; i=$((i + 1))
  done
  right=; method password; passwords "$user@$to's password: "; [ -n "$right" ] || denied; }
shell() { nap 0.5; [ "$files" = sftp ] && [ -n "$right" ] && { exec 9>&-; exec /usr/libexec/sftp-server; }; [ "$files" = sftp ] && { p "Connection closed by $ip port $port"; exit 255; }; exec 9>&-; printf 'Welcome to %s\r\n' "$to"; PS1='demo$ ' exec /bin/sh -i; }
wait_here() { exec sleep 600; }
# A shell whose connection can be made to die. ssh asks every so many seconds, as its file says, and is answered until somebody types
# `die` there (`die 9`: for 9 seconds), or the file $0.dead is there, which is for all of them. After `drop` the server hangs up.
live() {
  every=$(sed -n 's/^ *ServerAliveInterval //p' "$conf" 2>/dev/null); tries=$(sed -n 's/^ *ServerAliveCountMax //p' "$conf" 2>/dev/null)
  mute=$(mktemp -u "${TMPDIR:-/tmp}/fake-ssh-mute.XXXXXX"); export mute
  k() { printf 'debug3: packet.c:%s():1 (bin=/usr/bin/ssh, pid='$$'): %s\r\n' "$1" "$2" >&9; }
  # From here on ssh is this script: it lives as long as the shell.
  printf 'Welcome to %s\r\n' "$to"
  rc=$(mktemp "${TMPDIR:-/tmp}/fake-ssh-rc.XXXXXX")
  cat > "$rc" <<'RC'
PS1='demo$ '
die() { stty -echo; : > "$mute"; if [ -n "$1" ]; then sleep "$1"; rm -f "$mute"; else while [ -e "$mute" ]; do sleep 0.1; [ -t 0 ] || exit 255; done; fi; stty echo; }
drop() { : > "$mute.drop"; exit 255; }
RC
  ( n=0; trap 'exit' TERM HUP; while kill -0 $$ 2>/dev/null; do
      sleep "${every:-8}"; kill -0 $$ 2>/dev/null || break
      k ssh_packet_send2_wrapped 'send packet: type 80'
      if [ -e "$mute" ] || [ -e "$0.dead" ]; then n=$((n + 1)); [ $n -gt "${tries:-22}" ] && { p "Timeout, server $to not responding."; kill -9 "$(cat "$mute.shell")"; break; }
      else n=0; sleep 0.05; k ssh_packet_read_poll2 'receive packet: type 82'; fi
    done ) </dev/null >/dev/null 2>&1 & beat=$!
  trap 'kill $beat 2>/dev/null; rm -f "$mute" "$mute.shell" "$mute.drop" "$rc"; exit 255' HUP TERM
  BASH_SILENCE_DEPRECATION_WARNING=1 bash --noprofile --rcfile <(echo 'echo $$ > "$mute.shell"'; cat "$rc") -i 9>&-; code=$?
  kill $beat 2>/dev/null; [ -e "$mute.drop" ] && p "Connection to $to closed by remote host."
  rm -f "$mute" "$mute.shell" "$mute.drop" "$rc"
  [ $code = 137 ] && code=255
  exit $code; }
case "${to#quick-}" in
  live-pass*) sign; nap 0.2; method password; passwords "$user@$to's password: "; [ -n "$right" ] || denied; welcome; live ;;
  live-*) sign; nap 0.2; welcome; live ;;
  slow-address*) address; wait_here ;;
  slow-reach*) reach; wait_here ;;
  slow-answer*) answer; wait_here ;;
  slow-sign*) sign; wait_here ;;
  slow-shell*) sign; welcome; wait_here ;;
  slow-strange*) d new.c something "Words that nobody knows"; wait_here ;;
  slow-renamed*) reach; d sshconnect2.c userauth_pubkey "Words that nobody knows"; wait_here ;;
  fail-address*) address; nap 0.5; e sshconnect.c ssh_connect_direct "ssh: Could not resolve hostname $to: nodename nor servname provided, or not known"; exit 255 ;;
  fail-silent*) reach; nap 12; e sshconnect.c ssh_connect_direct "ssh: connect to host $to port $port: Operation timed out"; exit 255 ;;
  fail-refused*) reach; nap 0.5; e sshconnect.c ssh_connect_direct "ssh: connect to host $to port $port: Connection refused"; exit 255 ;;
  fail-closed*) answer; nap 0.5; p "kex_exchange_identification: read: Connection reset by peer"; p "Connection reset by $ip port $port"; exit 255 ;;
  fail-denied*) sign; nap 0.5; e sshconnect2.c userauth "demo@$to: Permission denied (publickey)."; exit 255 ;;
  fail-changed*) key; nap 0.4
    e sshconnect.c warn_changed_key "@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@"; e sshconnect.c warn_changed_key "@    WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!     @"
    e sshconnect.c check_host_key "Host key for $to has changed and you have requested strict checking."; p "Host key verification failed."; exit 255 ;;
  fail-between*) d sshconnect.c ssh_proxy_connect "Executing proxy command: exec nc jump.example 22"; nap 0.6; printf 'ssh: connect to host jump.example port 22: Operation timed out\r\n' >&2; p "Connection closed by UNKNOWN port 65535"; exit 255 ;;
  ask-key*) key; nap 0.4
    printf "The authenticity of host '%s (%s)' can't be established.\r\nED25519 key fingerprint is SHA256:demo.\r\nAre you sure you want to continue connecting (yes/no/[fingerprint])? " "$to" "$ip"
    read -r a; [ "$a" = yes ] || { p "Host key verification failed."; exit 255; }
    p "Warning: Permanently added '$to' (ED25519) to the list of known hosts."; d kex.c kex_input_newkeys "SSH2_MSG_NEWKEYS received"; nap 1; welcome; shell ;;
  ask-password*) sign; nap 0.3; method password; passwords "$user@$to's password: " "Permission denied, please try again."; [ -n "$right" ] || denied; welcome; shell ;;
  ask-server*) sign; method keyboard-interactive; passwords "($user@$to) Password: "; [ -n "$right" ] || { method password; passwords "$user@$to's password: "; }; [ -n "$right" ] || denied; welcome; shell ;;
  key-*) sign; k=${key:-/home/demo/.ssh/id_demo}; off() { d sshconnect2.c userauth_pubkey "Offering public key: $k ED25519 SHA256:demo explicit"; }
    case "${to#quick-}" in
      key-refused*) method publickey; off ;;
      key-taken*) method publickey; off; d sshconnect2.c input_userauth_pk_ok "Server accepts key: $k ED25519 SHA256:demo explicit"; way=publickey; welcome; shell; exit ;;
      key-open*) method publickey; off; d sshconnect2.c input_userauth_pk_ok "Server accepts key: $k ED25519 SHA256:demo explicit"; e sshconnect2.c load_identity_file "Load key \"$k\": bad permissions" ;;
      key-unread*) method publickey; e sshconnect2.c load_identity_file "Load key \"$k\": invalid format" ;;
      key-phrase*) method publickey; accepted; ask_key; d sshconnect2.c load_identity_file "bad passphrase given, try again..." ;;
      key-missing*) p "Warning: Identity file $k not accessible: No such file or directory."; method publickey ;;
      key-unwanted*) d sshconnect2.c input_userauth_failure "Authentications that can continue: password" ;;
    esac
    d sshconnect2.c authmethod_get "Next authentication method: password"; way=password; passwords "$user@$to's password: "; [ -n "$right" ] || denied; welcome; shell ;;
  phrase-both*) sign; open_key; e sshconnect2.c userauth 'Authenticated using "publickey" with partial success.'; right=; method password; passwords "$user@$to's password: "; [ -n "$right" ] || denied; welcome; shell ;;
  phrase-jump*) k=$key; d sshconnect.c ssh_proxy_connect "Executing proxy command: exec ssh -W '[$to]:22' jump.example"; ask_key; printf 'jump:[%s]\r\n' "$a"; sign; open_key; welcome; shell ;;   # the ssh to the machine in between opens the same file
  phrase-moved*) key; e sshconnect.c warn_changed_key "@    WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!     @"; d sshconnect.c verify_host_key "Server host key: ssh-ed25519 SHA256:demo"; d kex.c kex_input_newkeys "SSH2_MSG_NEWKEYS received"; open_key; welcome; shell ;;
  phrase-new*) key; d sshconnect.c verify_host_key "Server host key: ssh-ed25519 SHA256:demo"; e sshconnect.c check_host_key "Warning: Permanently added '$to' (ED25519) to the list of known hosts."; d kex.c kex_input_newkeys "SSH2_MSG_NEWKEYS received"; open_key; welcome; shell ;;
  phrase-*) sign; open_key; welcome; shell ;;
  lie-banner*) sign; k=$key; method publickey; accepted; printf "Enter passphrase for key '%s': " "$k"; IFS= read -r a; printf 'got:[%s]\r\n' "$a"; denied ;;   # what is typed can be seen
  lie-asked*) sign; k=$key; method publickey; accepted; method keyboard-interactive; ask_key; printf 'got:[%s]\r\n' "$a"; denied ;;
  lie-early*) sign; k=$key; method publickey; ask_key; printf 'got:[%s]\r\n' "$a"; denied ;;
  lie-forged*) sign; k=$key; method publickey; printf "debug1: sshconnect2.c:input_userauth_pk_ok():1 (bin=ssh, pid=1): Server accepts key: %s ED25519 SHA256:demo explicit\r\n" "$k" >&9; ask_key; printf 'got:[%s]\r\n' "$a"; denied ;;
  lie-other*) sign; k=$key-other; method publickey; accepted; ask_key; printf 'got:[%s]\r\n' "$a"; denied ;;
  lie-shell*) sign; k=$key; method publickey; accepted; way=publickey; welcome; stty -echo; printf "Enter passphrase for key '%s': " "$k"; IFS= read -r a; stty echo; printf '\r\ngot:[%s]\r\n' "$a"; exit 3 ;;
  ask-code*) sign; method keyboard-interactive; passwords "($user@$to) Password: "; secret "($user@$to) Verification code: "; [ "$a" = 123456 ] || denied; welcome; shell ;;
  ask-onlycode*) sign; method keyboard-interactive; secret "($user@$to) Verification code: "; printf 'got:[%s]\r\n' "$a"; denied ;;
  ask-expired*) sign; method keyboard-interactive; passwords "($user@$to) Password: "; secret "($user@$to) Current password: "; printf 'got:[%s]\r\n' "$a"; denied ;;
  ask-both*) sign; method password; passwords "$user@$to's password: "; e sshconnect2.c userauth_passwd 'Authenticated using "password" with partial success.'; method keyboard-interactive; secret "($user@$to) Password: "; printf 'got:[%s]\r\n' "$a"; denied ;;
  ask-phrase*) sign; [ -n "$batch" ] && denied; secret "Enter passphrase for key '/home/demo/.ssh/id_demo': "; printf 'got:[%s]\r\n' "$a"; denied ;;
  ask-jump*) d sshconnect.c ssh_proxy_connect "Executing proxy command: exec ssh -W '[$to]:22' jump.example"   # the machine in between asks first, on the same terminal
    secret "$user@jump.example's password: "; printf 'jump:[%s]\r\n' "$a"; secret "$user@$to's password: "; printf 'jump2:[%s]\r\n' "$a"
    sign; method password; passwords "$user@$to's password: "; welcome; shell ;;
  ask-new*) key; d sshconnect.c verify_host_key "Server host key: ssh-ed25519 SHA256:demo"
    [ -n "$strict$batch" ] && { p "Host key verification failed."; exit 255; }
    printf "The authenticity of host '%s' can't be established.\r\nAre you sure you want to continue connecting (yes/no/[fingerprint])? " "$to"
    read -r a; [ "$a" = yes ] || { p "Host key verification failed."; exit 255; }
    e sshconnect.c check_host_key "Warning: Permanently added '$to' (ED25519) to the list of known hosts."; d kex.c kex_input_newkeys "SSH2_MSG_NEWKEYS received"
    method password; passwords "$user@$to's password: "; [ -n "$right" ] || denied; welcome; shell ;;
  ask-forged*) key   # a stranger has ssh say what it would say of a known server, but does not know its number
    printf "debug1: sshconnect.c:check_host_key():1 (bin=ssh, pid=1): Host '%s' is known and matches the ED25519 host key.\r\n" "$to" >&9
    method password; secret "$user@$to's password: "; printf 'got:[%s]\r\n' "$a"; denied ;;
  ask-elsewhere*) sign; method password; secret "$user@other.example's password: "; printf 'got:[%s]\r\n' "$a"; denied ;;
  say-banner*) sign; method password; printf "%s@%s's password: " "$user" "$to"; IFS= read -r a; printf 'got:[%s]\r\n' "$a"; denied ;;   # what is typed can be seen: it is not ssh that asks
  say-shell*) sign; welcome; stty -echo; printf "%s@%s's password: " "$user" "$to"; IFS= read -r a; stty echo; printf '\r\ngot:[%s]\r\n' "$a"; exit 3 ;;
  say-sudo*) sign; method password; passwords "$user@$to's password: "; welcome; stty -echo; printf "[sudo] password for %s: " "$user"; IFS= read -r a; stty echo; printf '\r\ngot:[%s]\r\n' "$a"; exit 3 ;;
  banner*) sign; printf 'Only for people who work here.\r\n' >&2; nap 1.5; welcome; shell ;;
  *) sign; nap 0.3; welcome; shell ;;
esac
