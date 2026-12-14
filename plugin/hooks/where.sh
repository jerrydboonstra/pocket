#!/usr/bin/env bash
# UserPromptSubmit: one line of context when `pocket where` says the user is on the phone; nothing otherwise. Exit 0 always.
command -v pocket >/dev/null 2>&1 || exit 0
out=$(pocket where 2>/dev/null)
case $out in 'phone '*) echo "Device hint (pocket): the user is likely on their phone (${out#phone }). They may not have read your last reply." ;; esac
exit 0
