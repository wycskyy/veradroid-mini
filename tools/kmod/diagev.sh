#!/bin/bash
# diagev.sh: per diagnostic -> serial prefix | firmware | uname-r uname-v | binder loaded by kmod | Android boot completed
cd $CLOUD_DIR/diagnostics
for f in *.tgz; do
    p=${f:0:6}
    all=$(tar -xzOf "$f" 2>/dev/null | tr -d '\0')
    fw=$(printf '%s' "$all" | grep -aoE "Kindle 5\.[0-9.]+" | head -1)
    k=$(printf '%s' "$all" | grep -aoE "(Linux kindle |kernel=)[0-9]\.[0-9]+\.[0-9]+-lab126( #[0-9]+ [A-Z ]*PREEMPT [A-Za-z]{3} [A-Za-z]{3} +[0-9]+ [0-9:]+ UTC [0-9]{4})?" | head -1 | sed -E 's/^(Linux kindle |kernel=)//')
    kb=$(printf '%s' "$all" | grep -ac "kmod: loaded binder")
    bc=$(printf '%s' "$all" | grep -acE "after_boot: boot completed|boot_completed=1")
    nb=$(printf '%s' "$all" | grep -ac "no binder device")
    echo "$p|$fw|$k|$kb|$bc|$nb"
done
