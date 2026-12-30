#!/bin/bash
# Stands in for ssh in tests and in a trial: says what macOS's ssh says, to the same places, and goes nowhere. What it does is in the
# name of the host: slow-reach.example, fail-refused.example, ask-password.example … `quick-` in front leaves the pauses out.
log=/dev/stderr
while [ $# -gt 0 ]; do case "$1" in
  -E) log=$2; shift 2 ;; -o|-p|-i) [ "$1" = -p ] && port=$2; shift 2 ;; --) shift; break ;; *) shift ;;
esac; done
to=${1##*@}; files=${2:-}; port=${port:-22}; ip=203.0.113.7
exec 9>>"$log"
nap() { case "$to" in quick-*) sleep 0.02 ;; *) sleep "$1" ;; esac; }
d() { printf 'debug1: %s:%s():100 (bin=/usr/bin/ssh, pid=1): %s\r\n' "$1" "$2" "$3" >&9; }      # a detail
e() { printf '%s:%s():200 (bin=/usr/bin/ssh, pid=1): %s\r\n' "$1" "$2" "$3" >&9; }              # an error from a file that is asked about
p() { printf '%s\r\n' "$1" >&9; }                                                              # any other line
address() { d ssh.c load_public_identity_files "identity file ~/.ssh/demo type 2"; nap 0.3; d sshconnect.c ssh_connect_direct "Connecting to $to port $port."; }
reach() { address; nap 0.4; d sshconnect.c ssh_connect_direct "Connecting to $to [$ip] port $port."; }
answer() { reach; nap 0.4; d sshconnect.c ssh_connect_direct "Connection established."; d kex.c kex_exchange_identification "Local version string SSH-2.0-OpenSSH_10.6"; }
key() { answer; nap 0.4; d kex.c kex_exchange_identification "Remote protocol version 2.0, remote software version OpenSSH_9.6"; d kex.c kex_send_kexinit "SSH2_MSG_KEXINIT sent"; }
sign() { key; nap 0.4; d sshconnect.c check_host_key "Host '$to' is known and matches the ED25519 host key."; d kex.c kex_input_newkeys "SSH2_MSG_NEWKEYS received"; d sshconnect2.c authmethod_get "Next authentication method: publickey"; }
welcome() { e sshconnect2.c ssh_userauth2 "Authenticated to $to ([$ip]:$port) using \"publickey\"."; d ssh.c ssh_session2 "Requesting no-more-sessions@openssh.com"; }
shell() { nap 0.5; [ "$files" = sftp ] && { p "Connection closed by $ip port $port"; exit 255; }; exec 9>&-; printf 'Welcome to %s\r\n' "$to"; PS1='demo$ ' exec /bin/sh -i; }
wait_here() { exec sleep 600; }
case "${to#quick-}" in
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
  ask-password*) sign; nap 0.3
    for i in 1 2 3; do
      [ $i -gt 1 ] && e sshconnect2.c userauth_passwd "Permission denied, please try again."
      stty -echo; printf "demo@%s's password: " "$to"; read -r a; stty echo; printf '\r\n'
      [ "$a" = demo ] && { nap 1; welcome; shell; }
      sleep 0.15   # the server is asked before the next line can be said, however quick it is
    done
    e sshconnect2.c userauth "demo@$to: Permission denied (publickey,password)."; exit 255 ;;
  banner*) sign; printf 'Only for people who work here.\r\n' >&2; nap 1.5; welcome; shell ;;
  *) sign; nap 0.3; welcome; shell ;;
esac
