package com.veradroid.mini;

import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.PixelFormat;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.util.DisplayMetrics;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.File;
import java.util.Map;

/**
 * 微信读书预编译时的全屏锁（宿主 compile.sh 的 COMPILE_LOCK，默认开）。
 * 编的时候微信读书不能用（用着编会被叫停、反复重来，或者拿到半截的代码闪退），所以直接盖一层全屏、吃掉所有点击，
 * 显示进度条、已用时间和预计剩余时间，编完自己撤掉、再把微信读书打开。
 * 宿主写 /dev/kfb/ctl/compile.lockui（KEY=value）：stage=compile|download|wait  start=<开始的秒>  est=<预计秒数>  hint=<怎么先回 Kindle>
 * 文件没了就收起。宿主的“回 Kindle”手势在 Android 之前处理，这层盖着也照样能回去。
 * 墨水屏：每 5 秒才更新一次文字，而且只有文字真变了才重画，显示桥只收到很小的变化。
 */
public class CompileLockService extends Service {
    static final File LOCK_FILE = new File("/dev/kfb/ctl/compile.lockui");
    private static final long TICK_MS = 5000L;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private WindowManager wm;
    private View root;
    private TextView title, sub, line1, line2, hintView;
    private Bar bar;
    private boolean added = false;
    private String lastKey = "";

    static boolean locked() {
        return LOCK_FILE.isFile();
    }

    static void start(Context ctx) {
        if (ctx == null) return;
        try {
            ctx.startService(new Intent(ctx, CompileLockService.class));
        } catch (Throwable ignored) {
        }
    }

    private final Runnable tick = new Runnable() {
        @Override
        public void run() {
            if (!locked()) {
                finishLock();
                return;
            }
            update();
            handler.postDelayed(this, TICK_MS);
        }
    };

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        if (!locked()) {
            stopSelf();
            return START_NOT_STICKY;
        }
        show();
        handler.removeCallbacks(tick);
        handler.post(tick);
        return START_STICKY;
    }

    @Override
    public void onDestroy() {
        handler.removeCallbacks(tick);
        removeView();
        super.onDestroy();
    }

    private int dp(float v) {
        DisplayMetrics dm = getResources().getDisplayMetrics();
        return (int) TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, dm);
    }

    private TextView text(float sp, boolean bold) {
        TextView t = new TextView(this);
        t.setTextColor(Color.BLACK);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setGravity(Gravity.CENTER_HORIZONTAL);
        if (bold) t.getPaint().setFakeBoldText(true);
        return t;
    }

    private void show() {
        if (added) return;
        wm = (WindowManager) getSystemService(Context.WINDOW_SERVICE);
        if (wm == null) return;
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setGravity(Gravity.CENTER);
        box.setBackgroundColor(Color.WHITE);
        int pad = dp(32);
        box.setPadding(pad, pad, pad, pad);

        title = text(26, true);
        title.setText("微信读书正在预编译");
        sub = text(16, false);
        sub.setText("编完以后打开书、翻页会快很多。\n编的时候不能使用，编完会自动打开微信读书。");
        sub.setLineSpacing(0, 1.2f);
        bar = new Bar(this);
        line1 = text(20, true);
        line2 = text(16, false);
        hintView = text(13, false);
        hintView.setTextColor(0xFF555555);

        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        box.addView(title, lp);
        LinearLayout.LayoutParams lps = new LinearLayout.LayoutParams(lp);
        lps.topMargin = dp(16);
        box.addView(sub, lps);
        LinearLayout.LayoutParams lpb = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(28));
        lpb.topMargin = dp(40);
        box.addView(bar, lpb);
        LinearLayout.LayoutParams lp1 = new LinearLayout.LayoutParams(lp);
        lp1.topMargin = dp(20);
        box.addView(line1, lp1);
        LinearLayout.LayoutParams lp2 = new LinearLayout.LayoutParams(lp);
        lp2.topMargin = dp(10);
        box.addView(line2, lp2);
        // 想先回 Kindle：点这个按钮（编译暂停，下次进来接着编）；宿主手势也照样能用
        Button exit = new Button(this);
        exit.setText("回到 Kindle（编译暂停，下次进来接着编）");
        exit.setTextColor(Color.BLACK);
        exit.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
        exit.setAllCaps(false);
        android.graphics.drawable.GradientDrawable bg = new android.graphics.drawable.GradientDrawable();
        bg.setColor(Color.WHITE);
        bg.setStroke(dp(2), Color.BLACK);
        exit.setBackground(bg);
        exit.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                KfbBridge.sendCmd("exit");
            }
        });
        LinearLayout.LayoutParams lpe = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(56));
        lpe.topMargin = dp(48);
        box.addView(exit, lpe);
        LinearLayout.LayoutParams lph = new LinearLayout.LayoutParams(lp);
        lph.topMargin = dp(16);
        box.addView(hintView, lph);

        // 吃掉所有点击：编完之前下面的应用一下都碰不到
        box.setOnTouchListener(new View.OnTouchListener() {
            @Override
            public boolean onTouch(View v, MotionEvent e) {
                return true;
            }
        });

        WindowManager.LayoutParams p = new WindowManager.LayoutParams(
                WindowManager.LayoutParams.MATCH_PARENT,
                WindowManager.LayoutParams.MATCH_PARENT,
                WindowManager.LayoutParams.TYPE_SYSTEM_ERROR,
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN
                        | WindowManager.LayoutParams.FLAG_FULLSCREEN
                        | WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON,
                PixelFormat.OPAQUE);
        p.gravity = Gravity.TOP | Gravity.LEFT;
        p.setTitle("VeraDroidCompileLock");
        try {
            wm.addView(box, p);
            root = box;
            added = true;
            // 盖上以后整屏刷一次：显示桥只刷 Android 画面里变了的地方，之前页面（安装提示的进度条等）的残影
            // 有时会留在锁屏上（PW3 模拟器 2026-12-10：副标题上压着一条黑色圆角条）
            handler.postDelayed(new Runnable() {
                @Override
                public void run() {
                    if (added) KfbBridge.sendCmd("clear");
                }
            }, 1500L);
        } catch (Throwable ignored) {
            root = null;
            added = false;
        }
    }

    private static String mmss(long s) {
        if (s < 0) s = 0;
        if (s >= 3600) return String.format("%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60);
        return String.format("%d:%02d", s / 60, s % 60);
    }

    private static long num(Map<String, String> m, String k) {
        try {
            String v = m.get(k);
            return v == null ? 0L : Long.parseLong(v.trim());
        } catch (Throwable e) {
            return 0L;
        }
    }

    private void update() {
        if (!added) show();
        if (!added) return;
        Map<String, String> m = KfbBridge.readKvFile(LOCK_FILE);
        String stage = m.get("stage");
        if (stage == null) stage = "compile";
        long now = System.currentTimeMillis() / 1000L;
        long start = num(m, "start");
        long est = num(m, "est");
        long el = start > 0 ? Math.max(0L, now - start) : 0L;
        int pct;
        String l1, l2;
        if ("download".equals(stage)) {
            pct = -1;
            l1 = "正在下载预编译好的代码";
            l2 = "已用 " + mmss(el) + "（下载好就不用在机器上编了）";
        } else if ("wait".equals(stage)) {
            pct = -1;
            String msg = m.get("msg");
            l1 = msg != null && !msg.isEmpty() ? msg : "马上开始";
            l2 = "已用 " + mmss(el);
        } else if (est > 0) {
            // 进度按这台机器上次编微信读书用的时间（没有记录就按应用大小）估：最多显示到 99%，超过预计就说“快好了”
            pct = (int) Math.min(99L, el * 100L / est);
            l1 = "进度 " + pct + "%";
            long left = est - el;
            l2 = left > 0 ? "已用 " + mmss(el) + " · 预计还要 " + mmss(left)
                          : "已用 " + mmss(el) + " · 比预计慢一点，快好了";
        } else {
            pct = -1;
            l1 = "正在编译";
            l2 = "已用 " + mmss(el);
        }
        String hint = m.get("hint");
        if (hint == null) hint = "";
        String key = pct + "|" + l1 + "|" + l2 + "|" + hint;
        if (key.equals(lastKey)) return;
        lastKey = key;
        bar.setPct(pct);
        line1.setText(l1);
        line2.setText(l2);
        hintView.setText(hint);
    }

    private void removeView() {
        if (added && wm != null && root != null) {
            try {
                wm.removeViewImmediate(root);
            } catch (Throwable ignored) {
            }
        }
        added = false;
        root = null;
    }

    /** 编完：撤掉这一层，再把微信读书打开（Kiosk 是桌面，它负责打开单应用） */
    private void finishLock() {
        handler.removeCallbacks(tick);
        removeView();
        try {
            Intent home = new Intent(this, KioskActivity.class);
            home.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_NO_ANIMATION);
            startActivity(home);
        } catch (Throwable ignored) {
        }
        stopSelf();
    }

    /** 进度条：黑框 + 黑色填充；pct < 0 时只画框（不知道进度的阶段） */
    static final class Bar extends View {
        private final Paint frame = new Paint();
        private final Paint fill = new Paint();
        private int pct = -1;

        Bar(Context c) {
            super(c);
            frame.setColor(Color.BLACK);
            frame.setStyle(Paint.Style.STROKE);
            frame.setStrokeWidth(4f);
            fill.setColor(Color.BLACK);
            fill.setStyle(Paint.Style.FILL);
        }

        void setPct(int p) {
            if (p == pct) return;
            pct = p;
            invalidate();
        }

        @Override
        protected void onDraw(Canvas c) {
            float w = getWidth(), h = getHeight();
            c.drawColor(Color.WHITE);
            c.drawRect(2f, 2f, w - 2f, h - 2f, frame);
            if (pct > 0) c.drawRect(8f, 8f, 8f + (w - 16f) * pct / 100f, h - 8f, fill);
        }
    }
}
