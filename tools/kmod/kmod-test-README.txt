VeraDroid Kindle 8（KT3）binder 模块真机测试包
================================================

适用：Kindle 入门款 8 代（序列号 G000K9 / G000KA），内核 3.10.53-lab126
      （固件 5.16.2.1.1：uname -v = "#8 PREEMPT Tue Aug 1 12:47:03 UTC 2023"）。
来源：亚马逊官方 GPL 源码 Kindle_src_5.16.2.1.1_4097490002.tar.gz（linux-3.10.53）+ 这台机器自己的内核配置编译。
      模块：binder.ko（设备名 vndbinder）、uinput.ko、zram.ko。没有 MODVERSIONS，vermagic 与内核完全一致。
已验证：build host 上的 KT3 5.16.2.1.1 模拟器（官方固件原样）里加载、binder 往返测试、zram 交换、卸载都通过。
        真机还没有试过，这就是请你帮忙的部分。

做法（全部在内存里，不写系统分区；重启也会清掉）：
1. 把整个 vd-kmod-test 文件夹拷到 Kindle 的 USB 盘根目录（/mnt/us/vd-kmod-test）。
2. SSH / KTerm 里以 root 执行：
       cd /mnt/us/vd-kmod-test && sh kmod-test.sh
3. 把生成的 /mnt/us/vd-kmod-test/kmod-test.log 发回来。
   正常的结果：三个 insmod rc=0、/proc/misc 里有 vndbinder 和 uinput、"protocol version 7 (32-bit ABI, ok)"、
   "bindertest rc=0"、"zram swap on"、最后 "modules still loaded: 0"。

如果你之前手动放过 kmod/3.10.53-lab126/kt3-5162/ 里的模块：那一份 insmod 报 Invalid module format，后来能加载的那份
BINDER_VERSION 一直返回 -22（dmesg "ioctl c0046209 ... returned -22"），是亚马逊改了内核 put_user 的调用约定所致；
这一份改走 copy_to_user，模拟器里协议版本读出来是 7。测试前请先 rmmod 掉旧的 binder（kmod-test.sh 会提示已加载）。

SHA256SUMS 里是每个文件的校验值。
