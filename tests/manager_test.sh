#!/bin/sh
# Mini 管理器（host/manager/veradroid-mini-manager.sh）和 KUAL 插件在电脑上跑一遍（2026-12-17）：
#  - 卸载 / 彻底卸载 / 彻底重装在 KUAL 里要点两次（10 秒到 2 分钟内），第一次什么都不删；--yes 跳过
#  - KUAL 外壳：装在 Kindle 上的管理器不认识参数时用插件自带的
#  - KUAL 菜单每项都是管理器认识的参数，都关菜单（不然 KUAL 盖住画在屏幕上的结果）
#  - VeraDroid-Mini KUAL 插件的“卸载”（VD_PURGE=1）也要点两次
cd "$(dirname "$0")/.." || exit 2
fail=0
F() { echo "FAIL $*"; fail=1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
MGR=$PWD/host/manager/veradroid-mini-manager.sh
KBIN=$PWD/host/manager/kual/veradroid-mini-manager/bin/veradroid-mini-manager.sh
MENU=host/manager/kual/veradroid-mini-manager/menu.json
sh -n "$MGR" || F "sh -n manager"; sh -n "$KBIN" || F "sh -n wrapper"
python3 -m json.tool "$MENU" >/dev/null || F "menu.json invalid"

mini() { K=$T/k$1; rm -rf "$K"; mkdir -p "$K/veradroid-mini/boot" "$K/veradroid-mini/backup"; echo b > "$K/veradroid-mini/backup/book"; : > "$K/img"; }
run() {
    VD=$K/veradroid-mini SYS=$K/sys SYSTEM_IMG=$K/img W=$K/w US_ROOT=$K/us BASE_US=$K/base MAINLINE_VD=$K/none MGR_NO_EINK=1 \
    MGR_CONFIRM_FILE=$K/confirm sh "$MGR" "$@" < /dev/null > "$K/log" 2>&1
}
mini 1; run --uninstall-all
[ -f "$K/veradroid-mini/backup/book" ] || F "first tap of uninstall-all must not delete"
grep -q '需要确认' "$K/log" || F "first tap should ask: $(cat "$K/log")"
run --uninstall-all
[ -f "$K/veradroid-mini/backup/book" ] || F "second tap within 10 s must not delete"
echo "uninstall-all $(( $(date +%s) - 20 ))" > "$K/confirm"; run --uninstall-all
[ -d "$K/veradroid-mini" ] && F "confirmed uninstall-all should remove the Mini dir: $(tail -2 "$K/log")"
mini 2; echo "uninstall $(( $(date +%s) - 20 ))" > "$K/confirm"; run --uninstall-all
[ -f "$K/veradroid-mini/backup/book" ] || F "another action's confirmation must not count"
mini 3; run --uninstall-all --yes
[ -d "$K/veradroid-mini" ] && F "--yes should skip the confirmation"
mini 4; run --clean-install
[ -f "$K/img" ] || F "first tap of clean-install must not delete the system image"
mini 5; run --bogus; [ $? = 2 ] || F "unknown option should exit 2"
# 卸载器故意留下装着书的镜像（退出码 0）：不报错；再点（没有 boot/ 了，走旧方式）也不删镜像和 backup/；彻底卸载才删
lowspace() { mini "$1"; echo books > "$K/img"; printf '#!/bin/sh\nrm -rf "%s/veradroid-mini/boot"\nexit %s\n' "$K" "${2:-0}" > "$K/veradroid-mini/boot/uninstall.sh"; }
lowspace 6; run --uninstall --yes; rc=$?
[ "$rc" = 0 ] || F "kept image with uninstaller rc 0 must not be an error (rc $rc): $(tail -2 "$K/log")"
grep -q '再点一次' "$K/log" && F "kept image must not ask to tap again"
run --uninstall --yes
[ -s "$K/img" ] || F "second uninstall must not delete the image with the books"
[ -f "$K/veradroid-mini/backup/book" ] || F "plain uninstall without uninstaller must keep backup/"
lowspace 7 1; run --uninstall --yes; [ $? = 1 ] || F "uninstaller rc 1 should be reported"
lowspace 9; mkdir -p "$K/sb/loop3/loop"; echo "/mnt/base-us/img" > "$K/sb/loop3/loop/backing_file"
( MGR_SYSBLOCK=$K/sb; export MGR_SYSBLOCK; run --uninstall-all --yes ); rc=$?
[ -s "$K/img" ] || F "uninstall-all must not delete an image still held by a loop device"
{ [ "$rc" = 1 ] && grep -q '重启' "$K/log"; } || F "uninstall-all with a busy image should ask for a reboot (rc $rc)"
lowspace 8; run --uninstall-all --yes
[ -e "$K/img" ] && F "uninstall-all should delete the kept image"
[ -d "$K/veradroid-mini" ] && F "uninstall-all should delete the Mini dir"

# KUAL 菜单
for a in $(sed -n 's/.*"params": *"\(--[a-z-]*\)".*/\1/p' "$MENU"); do
    grep -q -e "^    $a)" "$MGR" || F "menu item $a not handled by the manager"
done
grep -q '"exitmenu": false' "$MENU" && F "every KUAL item should close the menu"

# KUAL 外壳
W=$T/ext/veradroid-mini-manager; mkdir -p "$W/bin"
printf '#!/bin/sh\necho bundled "$@"\n#    --status)\n#    --uninstall-all)\n' > "$W/veradroid-mini-manager.sh"
OLD=$T/old.sh; printf '#!/bin/sh\necho old "$@"\n#    --status)\n#    --wipe)\n' > "$OLD"
sed -e "s#/mnt/base-us/veradroid-mini/manager/veradroid-mini-manager.sh#$OLD#g" -e '/^if \[ "$(id -u/,/^fi$/d' "$KBIN" > "$W/bin/w.sh"
o=$(sh "$W/bin/w.sh" --status); [ "$o" = "bundled --status" ] || F "wrapper should prefer the bundled manager (got $o)"
o=$(sh "$W/bin/w.sh" --wipe); [ "$o" = "old --wipe" ] || F "wrapper should fall back to the installed one for options only it knows (got $o)"
if [ "$(id -u)" != 0 ]; then
    for n in 1 2; do printf '#!/bin/sh\necho su%s >> %s/wsu.log\n[ "$2" = "id -u" ] && { echo 0; exit 0; }\nFAKE_UID=0 exec sh -c "$2"\n' "$n" "$T" > "$T/wsu$n"; chmod +x "$T/wsu$n"; done
    printf '#!/bin/sh\necho subad >> %s/wsu.log\n[ "$2" = "id -u" ] && { echo 1000; exit 0; }\nexit 1\n' "$T" > "$T/wsubad"; chmod +x "$T/wsubad"
    sed -e "s#/var/local/mkk/su /var/local/kmc/bin/su /var/local/kmc/kindlehf/bin/su /usr/bin/su /bin/su#$T/wsubad $T/wsu1 $T/wsu2#" -e 's/sleep 6; exit 1/exit 1/' \
        -e 's/"$(id -u 2>\/dev\/null)" != 0/"${FAKE_UID:-$(id -u)}" != 0/' "$KBIN" > "$W/bin/s.sh"
    printf '#!/bin/sh\necho "bundled [$1] [$2]"\nexit 3\n#    --status)\n' > "$W/veradroid-mini-manager.sh"
    o=$(sh "$W/bin/s.sh" --status "a b'c" 2>&1); rc=$?
    [ "$rc" = 3 ] || F "wrapper should pass the exit code through su (got $rc)"
    [ "$(tr '\n' ' ' < "$T/wsu.log")" = "subad su1 su1 " ] || F "wrapper should probe su then run once (got $(tr '\n' ' ' < "$T/wsu.log"))"
    case "$o" in "bundled [--status] [a b'c]") ;; *) F "arguments must survive su (got $o)" ;; esac
fi

# VeraDroid-Mini KUAL 插件的卸载：点两次
U=installer/kual/extensions/VeraDroid-Mini/uninstall.sh
grep -q 'vd-mini-kual-uninstall.confirm' "$U" || F "KUAL uninstall (VD_PURGE=1) must ask twice"
awk '/vd-mini-kual-uninstall.confirm/{c=NR} /VD_PURGE=1 sh/{p=NR} END{exit !(c && p && c < p)}' "$U" || F "confirmation must come before the purge"

# VeraDroid-Mini KUAL 插件：非 root 时经 su 重跑，跑起来了就不再试下一个 su
SU1=$T/su1; SU2=$T/su2
printf '#!/bin/sh\necho su1 >> %s/su.log\n[ "$2" = "id -u" ] && { echo 0; exit 0; }\nexec sh -c "$2"\n' "$T" > "$SU1"
printf '#!/bin/sh\necho su2 >> %s/su.log\n[ "$2" = "id -u" ] && { echo 0; exit 0; }\nexec sh -c "$2"\n' "$T" > "$SU2"
# 能跑、但给的不是 root 的 su：要跳过
SUBAD=$T/subad; printf '#!/bin/sh\necho bad >> %s/su.log\n[ "$2" = "id -u" ] && { echo 1000; exit 0; }\nexit 1\n' "$T" > "$SUBAD"
chmod +x "$SU1" "$SU2" "$SUBAD"
for k in install start repair uninstall; do
    src=installer/kual/extensions/VeraDroid-Mini/$k.sh
    grep -q 'VD_MINI_SU' "$src" || F "$k.sh: no su retry for non-root KUAL"
    if [ "$(id -u)" != 0 ]; then
        sed -e "s#/var/local/mkk/su /var/local/kmc/bin/su /var/local/kmc/kindlehf/bin/su /usr/bin/su /bin/su#$SUBAD $SU1 $SU2#" -e 's/^    sleep 6$/    :/' "$src" > "$T/k-$k.sh"
        rm -f "$T/su.log"
        PATH=/nonexistent:/usr/bin:/bin sh "$T/k-$k.sh" >/dev/null 2>&1; rc=$?
        [ "$rc" = 1 ] || F "$k.sh: non-root should end with rc 1 (got $rc)"
        [ "$(tr '\n' ' ' < "$T/su.log")" = "bad su1 su1 " ] || F "$k.sh: should skip the non-root su, probe su1 and run once: $(tr '\n' ' ' < "$T/su.log")"
    fi
done

# 一键排障：先下载最新的，下载不到才用 Kindle 里留着的（书库里那份可能很旧）
R=installer/kual/extensions/VeraDroid-Mini/repair.sh
awk '/curl -fsSL/{c=NR} /exec sh "\$_cand"/{l=NR} END{exit !(c && l && c < l)}' "$R" || F "repair.sh must try the online script before local copies"

# 面板“卸载 Mini…”（FB-385）：Java 经 wa 通道发 uninstall [purge]，宿主只认 wa 来的，purge 变成 VD_PURGE=1
J=android/MiniStub/src/com/veradroid/mini
grep -q 'MiniUninstall.show(' $J/MiniPanelActivity.java || F "panel has no uninstall entry"
grep -q '"uninstall purge" : "uninstall"' $J/MiniUninstall.java || F "MiniUninstall must send uninstall / uninstall purge"
grep -q 'KfbBridge.sendCmd("wa " + id)' $J/HostReq.java && grep -q '"hostreq"' $J/HostReq.java || F "HostReq must write files/hostreq/<id>.req and send wa <id>"
grep -q "uninstall) case \"\$arg\" in '') wa_trusted uninstall ;; purge) wa_trusted uninstall purge ;;" host/boot/lib/webadmin.sh || F "webadmin.sh must pass only '' / purge to uninstall"
grep -q '\[ "\$a" = purge \] && _un_purge=1' host/boot/lib/cmd.sh && grep -q 'VD_PURGE=\$_un_purge exec setsid sh /tmp/vd-uninstall.sh' host/boot/lib/cmd.sh || F "cmd.sh uninstall must map purge to VD_PURGE=1"
grep -q 'case "$c" in install|uninstall|' host/boot/lib/cmd.sh || F "uninstall must stay a token-only verb in cmd.sh"
# 按 cmd.sh 的拆法把“<令牌> uninstall purge”拆开：a 必须是 purge
a="uninstall purge"; c=${a%% *}; case "$a" in *" "*) a=${a#* } ;; *) a= ;; esac; [ "$c $a" = "uninstall purge" ] || F "token line split"
a="uninstall"; c=${a%% *}; case "$a" in *" "*) a=${a#* } ;; *) a= ;; esac; [ "$c/$a" = "uninstall/" ] || F "token line split (no arg)"

# 面板卸载（审查 2026-12-17）：卸载脚本的 kill_tree 不能杀自己和祖先（BusyBox pgrep -P 不排除祖先）；cmd.sh 两次 fork、没有 setsid 也能起
P=$T/proc; mkdir -p "$P/1" "$P/50" "$P/60" "$P/70" "$P/80"
echo "1 (init) S 0" > "$P/1/stat"; echo "50 (sh) S 1" > "$P/50/stat"; echo "60 (sh) S 50" > "$P/60/stat"
echo "70 (sh) S 60" > "$P/70/stat"; echo "80 (sleep) S 50" > "$P/80/stat"
# 50 = veradroid.sh，60 = 命令监听，70 = 卸载脚本自己，80 = veradroid.sh 的另一个子进程
cat > "$T/pgrep" <<'PG'
#!/bin/sh
case "$2" in 50) echo 60; echo 80 ;; 60) echo 70 ;; esac
PG
chmod +x "$T/pgrep"
awk '/^UN_ANC=" "; _ua=\$\$/,/^}$/' host/boot/uninstall.sh | sed -e "s#/proc/#$P/#g" -e 's/\$\$/70/g' -e "s#pgrep -P#$T/pgrep -P#" > "$T/kt.sh"
grep -q 'kill_tree()' "$T/kt.sh" || F "could not extract kill_tree from uninstall.sh"
o=$(sh -c ". '$T/kt.sh'; kill() { echo \"kill \$1\"; }; kill_tree 50" 2>&1)
[ "$o" = "kill 80" ] || F "kill_tree must skip itself and its ancestors (got: $(echo $o))"
grep -q '( ( cd / && VD_PURGE=$_un_purge exec setsid sh /tmp/vd-uninstall.sh ) & )' host/boot/lib/cmd.sh || F "cmd.sh must double-fork the uninstaller"
grep -q 'VD_PURGE=$_un_purge exec sh /tmp/vd-uninstall.sh' host/boot/lib/cmd.sh || F "cmd.sh needs a no-setsid fallback for the uninstaller"

[ "$fail" = 0 ] && echo "PASS manager_test"
exit "$fail"
