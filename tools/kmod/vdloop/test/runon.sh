#!/bin/sh
# runon.sh <tag> <local-file-to-push:remote-path>... -- <remote command>: push files then run, output to stdout
T=$1; shift
E=$(cat $WORK/qa/run-$T/ssh)
while [ "$1" != "--" ]; do $E "cat > ${1#*:}" < "${1%%:*}"; shift; done; shift
$E -n "$*"
