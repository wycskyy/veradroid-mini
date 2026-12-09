#!/bin/sh
# 屏保轮询的“powerd 卡死强制唤醒”兜底（host/boot/lib/sleep.sh sleep_poll_saver），用假时钟 / 假 CPU tick 跑三种情形：
#   stuck   powerd 真卡死、CPU 一直醒着        -> 必须强制唤醒（12-05 加回兜底的初衷：KS3/KSC 没有 isScreenSaver、PW4 卡屏保）
#   suspend 两次轮询之间设备真的挂起过         -> 超时不算，不能强制唤醒（12-08 耗电统计的误触发）
#   usb     刚插拔过 USB（60 秒内）            -> 超时不算，不能强制唤醒（12-08 oa1 拔线 9 秒后误触发）
#   usb_then_stuck 插拔一分钟后 powerd 仍卡死  -> 照样强制唤醒
# 用法：sh tests/sleep_stuck_test.sh   全过返回 0
REPO_DIR=$(cd "$(dirname "$0")/.." && pwd)
PASS=0; FAIL=0
run_case() { # 名字 期望(wake|stay)
    T=$(mktemp -d); W=$T/w; X=$T/x; mkdir -p $W $X/ctl
    CASE=$1 WANT=$2 W=$W X=$X REPO_DIR=$REPO_DIR sh -c '
        t() { :; }
        . "$REPO_DIR/host/boot/lib/sleep.sh"
        # ---- 假环境 ----
        # 时钟 / tick / 调用次数放文件里：sleep_raw_state 在 $(...) 子 shell 里跑，变量改了带不回来
        NCPU=1; F=$W/fake; echo "1000 0 0" > $F
        ld() { read -r UP TK CALLS < $F; }; sv() { echo "$UP $TK $CALLS" > $F; }
        sleep_ncpu() { sn_n=$NCPU; }
        sw_now() { ld; sw_n=$UP; }
        sleep_cpu_tick() { ld; sct_t=$TK; }
        awake() { ld; UP=$((UP + $1)); TK=$((TK + $1 * 100 * NCPU)); sv; }    # 醒着过了 $1 秒
        sleep() { case "$CASE" in suspend) ld; UP=$((UP + 600)); TK=$((TK + 20)); sv ;; *) awake "$1" ;; esac; }   # 轮询间隔（suspend：中间睡了 10 分钟）
        MAXC=30; [ "$CASE" = usb ] && MAXC=6                            # usb：只看插拔后的头一分钟（6 轮 x 9 秒）
        sleep_raw_state() { awake 8; ld; CALLS=$((CALLS + 1)); sv; [ $CALLS -gt $MAXC ] && rm -f $W/sleep.pid; echo __TIMEOUT__; }   # lipc 8 秒超时
        vd_timeout() { echo err; }                                   # isScreenSaver 读不到（KS3/KSC）
        sleep_plog() { :; }
        sleep_apply() { echo "APPLY $1"; rm -f $W/sleep.pid; }
        usleep() { :; }
        case "$CASE" in usb*) echo 1000 > $W/usb.evt ;; esac
        me=$$; echo $$ > $W/sleep.pid; echo saver > $W/sleep.cur; : > $W/saver_frozen
        out=$(sleep_poll_saver; echo "rc=$?")
        case "$out" in *"APPLY active"*) got=wake ;; *) got=stay ;; esac
        [ "$got" = "$WANT" ] && echo "PASS $CASE ($got)" || echo "FAIL $CASE: want $WANT got $got [$out]"
    ' > $T/res 2>&1
    cat $T/res
    grep -q "^PASS" $T/res && PASS=$((PASS + 1)) || FAIL=$((FAIL + 1))
    rm -rf "$T"
}
run_case stuck wake
run_case suspend stay
run_case usb stay
run_case usb_then_stuck wake     # 一分钟过后 powerd 还卡着：照样强制唤醒
echo "=== sleep_stuck_test: PASS=$PASS FAIL=$FAIL ==="
[ "$FAIL" -eq 0 ]
