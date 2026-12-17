# SPDX-License-Identifier: GPL-3.0-or-later
# 阅读时长（功能清单 R16，反馈 #386）：Mini 只跑一个阅读应用，宿主自己就能判断“在读”，不在 Android 里多起常驻服务。
#  - 在读 = 开机完成、没冻结（不是回到 Kindle）、不在屏保、没在重启，最前面是单应用（$X/fg 空也算），
#    而且 5 分钟内摸过屏 / 按过翻页键 / 蓝牙翻页器（$X/lasttouch、$W/lastinput）。阅读空闲冻结（idlefz）照样算：
#    那是停在一页上看，没有翻页而已。
#  - 看门狗每轮（Android 在用时 20 秒一轮）调 rd_tick：两轮之间超过 90 秒（中间休眠 / 卡住）的那段不算。
#  - 攒在 $W/rd.cur（tmpfs）里，满 5 分钟、或者不读了（回 Kindle、屏保、停容器）才往 $SYS/reading.log 追加一行
#    “开始时间(秒) 读了几秒”，不为每一轮写用户分区。不到 5 秒的（误开一下）不记。超过 64 KB 截掉前一半。
#  - 只存本机。$X/reading.log（和正在攒的 $X/reading.cur）是给面板“阅读与耗电统计”读的副本（容器里 /dev/kfb/reading.log）；
#    面板把它按天并进和完整版一样的 usage_stats（read.YYYYMMDD.ms），换成完整版时可以带过去。
rd_up() { cut -d. -f1 /proc/uptime; }
rd_wall() { date +%s; }
rd_mtime() { stat -c %Y "$1" 2>/dev/null || echo 0; }
rd_mirror() {
    [ -d $X ] || return 0
    tail -c 65536 $SYS/reading.log > $X/reading.log.tmp 2>/dev/null && chmod 644 $X/reading.log.tmp && mv -f $X/reading.log.tmp $X/reading.log
    rm -f $X/reading.log.tmp 2>/dev/null; return 0
}
rd_append() { # 开始时间 秒数
    [ "${2:-0}" -ge 5 ] 2>/dev/null || return 0
    rd_f=$SYS/reading.log
    [ "$( { wc -c < $rd_f; } 2>/dev/null || echo 0)" -gt 65536 ] && { tail -c 32768 $rd_f | sed 1d > $rd_f.tmp 2>/dev/null && mv -f $rd_f.tmp $rd_f; }
    echo "$1 $2" >> $rd_f
    rd_mirror
}
# 不读了：把攒着的写出去
rd_flush() {
    [ -f $W/rd.cur ] || return 0
    set -- $(cat $W/rd.cur 2>/dev/null)
    rm -f $W/rd.cur $X/reading.cur
    [ -n "$2" ] && rd_append "$1" "$2"
    return 0
}
rd_reading() { # 现在的墙上时间
    [ -f $W/booted ] && [ ! -f $W/frozen ] && [ ! -f $W/saver_frozen ] && [ ! -f $W/restarting ] || return 1
    rr_fg=; [ -r $X/fg ] && read -r rr_fg < $X/fg 2>/dev/null
    [ -z "$rr_fg" ] || [ "$rr_fg" = "${SINGLE_APP:-com.tencent.weread.eink}" ] || return 1
    rr_t=$(rd_mtime $X/lasttouch); rr_i=$(rd_mtime $W/lastinput); [ "$rr_i" -gt "$rr_t" ] && rr_t=$rr_i
    [ "$rr_t" -gt 0 ] && [ $(($1 - rr_t)) -le "${READ_IDLE_S:-300}" ]
}
rd_tick() {
    if [ -f $W/frozen ] || [ -f $W/saver_frozen ]; then rd_flush; return 0; fi   # 冻着时什么都不读，不多起进程
    rt_now=$(rd_up); rt_wall=$(rd_wall)
    case "$rt_now$rt_wall" in ''|*[!0-9]*) return 0 ;; esac
    [ -f $X/reading.log ] || [ ! -f $SYS/reading.log ] || rd_mirror
    if ! rd_reading "$rt_wall"; then rd_flush; return 0; fi
    set -- $(cat $W/rd.cur 2>/dev/null)
    rt_s=$1; rt_n=${2:-0}
    if [ -n "$3" ] && [ $((rt_now - $3)) -gt 0 ] && [ $((rt_now - $3)) -le 90 ]; then
        rt_n=$((rt_n + rt_now - $3))
    else
        [ -n "$rt_s" ] && rd_append "$rt_s" "$rt_n"     # 中间断过（休眠 / 卡住）：前一段收尾，这一轮重新起算
        rt_s=$rt_wall; rt_n=0
    fi
    if [ $rt_n -ge 300 ]; then rd_append "$rt_s" "$rt_n"; rt_s=$rt_wall; rt_n=0; fi
    echo "$rt_s $rt_n $rt_now" > $W/rd.cur
    echo "$rt_s $rt_n" > $X/reading.cur 2>/dev/null    # 还没写出去的这一段，面板显示“今天”时加上（只是 tmpfs）
}
