package com.veradroid.mini;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.DialogInterface;
import android.content.Intent;
import java.text.SimpleDateFormat;
import java.util.Date;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewTreeObserver;
import android.view.Window;
import android.view.WindowManager;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.SeekBar;
import android.widget.TextView;
import android.widget.Toast;
import java.util.Locale;
import java.util.Map;

public class MiniPanelActivity extends Activity {
    private static final long USER_EDIT_GUARD_MS = 1500L;
    private static final String DEFAULT_BUILD = "0.3.0";
    private static final int[] FLASH_PRESETS = {0, 1, 5, 10, 15, 20, 50, 100};   // 1 = 每页全刷（#376）
    private static final int[] ROTATE_PRESETS = {0, 90, 180, 270};

    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable statusRefreshTask = new Runnable() {
        @Override
        public void run() {
            if (!isFinishing()) {
                loadState();
                refreshUi();
            }
        }
    };

    private int smoothMode = 2;      // 3=清晰, 2=均衡, 4=极速
    private float contrast = 1.3f;   // 1.0..2.5
    private boolean invertOn = false;
    private int flashPages = 8;      // 0=关闭, 5/10/15/20页
    private int rotateDeg = 0;       // 0=竖屏, 90=横屏, 180=倒置, 270=反横
    private boolean wifiOn = false;
    private String wifiSsid = "";
    private boolean wifiConnected = false;
    private boolean directBoot = false;
    private boolean accelHw = false;
    private boolean autoRotate = true;
    private boolean pageKeysHw = false;
    private boolean pageKeysSwap = false;
    private boolean animOn = false;
    private boolean wereadCoverOn = true;
    private boolean saverTransOn = false;
    private boolean nativePanelOn = false;
    private boolean clockOverlayOn = false;
    private long lastClockSetAt = 0L;
    private long lastAnimSetAt = 0L;
    private long lastPageKeysSwapSetAt = 0L;
    private long lastWereadCoverSetAt = 0L;
    private long lastSaverTransSetAt = 0L;
    private long lastNativePanelSetAt = 0L;
    private int batteryPct = -1;
    private boolean batteryCharging = false;
    private boolean hasLight = true;
    private int lightLevel = 0;
    private int lightMax = 24;
    private boolean hasWarmth = false;
    private int warmthLevel = 0;
    private String singleApp = KfbBridge.DEFAULT_SINGLE_APP;
    private String miniBuild = DEFAULT_BUILD;
    private int memFreeMb = -1;
    private int diskFreeMb = -1;
    private boolean turboOn = true;

    private long lastLightSetAt = 0L;
    private long lastWarmthSetAt = 0L;
    private long lastModeSetAt = 0L;
    private long lastContrastSetAt = 0L;
    private long lastInvertSetAt = 0L;
    private long lastFlashSetAt = 0L;
    private long lastRotateSetAt = 0L;
    private long lastWifiSetAt = 0L;
    private long lastDirectBootSetAt = 0L;
    private boolean updatingSeekBars = false;

    private TextView txtTitle;
    private TextView txtBattery;
    private TextView txtTurboStatus;
    private View lightRow;
    private TextView txtLight;
    private SeekBar seekLight;
    private View warmthRow;
    private TextView txtWarmth;
    private SeekBar seekWarmth;
    private TextView btnClearMode;
    private TextView btnBalancedMode;
    private TextView btnFastMode;
    private TextView txtContrast;
    private TextView btnInvert;
    private TextView btnAutoFlash;
    private TextView btnRotate;
    private TextView btnWifi;
    private TextView btnDirectBoot;
    private TextView btnAutoRotate;
    private TextView btnAnim;
    private TextView btnWereadCover;
    private TextView btnSaverTrans;
    private TextView btnNativePanel;
    private TextView btnClock;
    private TextView btnClockPos;
    private String clockPosCur = "tr";
    private static String clockPosName(String p) { return "tl".equals(p) ? "左上" : "bl".equals(p) ? "左下" : "br".equals(p) ? "右下" : "右上"; }
    // 面板占的矩形（屏幕像素）告诉宿主：显示桥按局部快刷画面板，底下的字会透进来、关掉后框会留影子（#144）。
    // 宿主等这一块画完，用 FBInk 对它单独做一次 GC16 整块刷新。
    private LinearLayout panelCard;
    private String lastRect;
    private boolean closeCleanSent = false;
    private boolean fullRequested = false;
    private final Runnable rectTask = new Runnable() {
        @Override
        public void run() {
            sendPanelRect();
        }
    };
    private TextView btnPageKeysSwap;
    private TextView btnUploadDiag;
    private TextView btnCheckUpdate;
    private TextView btnCleanCache;
    private TextView btnMoreToggle;
    private LinearLayout moreContainer;
    private boolean moreExpanded = false;
    private TextView txtDiagStatus;

    private boolean diagUploading = false;
    private long diagStartMtime = 0L;
    private int diagPollAttempts = 0;

    private boolean updateChecking = false;
    private long updateStartMtime = 0L;
    private int updatePollAttempts = 0;

    private boolean cacheCleaning = false;
    private long cleanStartMtime = 0L;
    private int cleanPollAttempts = 0;

    private final Runnable diagPollTask = new Runnable() {
        @Override
        public void run() {
            if (isFinishing() || !diagUploading) return;
            diagPollAttempts++;
            String res = KfbBridge.readDiagResult();
            long mt = KfbBridge.getDiagResultMtime();
            boolean fresh = (res != null) && (mt > diagStartMtime || diagPollAttempts >= 2);
            if (fresh && (res.startsWith("OK:") || res.startsWith("ERR:"))) {
                diagUploading = false;
                if (btnUploadDiag != null) {
                    btnUploadDiag.setText("上传日志");
                    styleButton(btnUploadDiag, false);
                }
                if (res.startsWith("OK:")) {
                    String id = res.substring(3).trim();
                    String msg = "日志已上传，编号 #" + id;
                    if (txtDiagStatus != null) {
                        txtDiagStatus.setText(msg);
                        txtDiagStatus.setVisibility(View.VISIBLE);
                    }
                    InkUi.toast(MiniPanelActivity.this, msg, true);
                } else {
                    String err = res.substring(4).trim();
                    if (err.isEmpty()) err = "请检查 Wi-Fi 连接";
                    String msg = "上传失败：" + err;
                    if (txtDiagStatus != null) {
                        txtDiagStatus.setText(msg);
                        txtDiagStatus.setVisibility(View.VISIBLE);
                    }
                    InkUi.toast(MiniPanelActivity.this, msg, true);
                }
                return;
            }
            if (diagPollAttempts >= 60) {
                diagUploading = false;
                if (btnUploadDiag != null) {
                    btnUploadDiag.setText("上传日志");
                    styleButton(btnUploadDiag, false);
                }
                String msg = "上传超时，请检查 Wi-Fi 后重试";
                if (txtDiagStatus != null) {
                    txtDiagStatus.setText(msg);
                    txtDiagStatus.setVisibility(View.VISIBLE);
                }
                InkUi.toast(MiniPanelActivity.this, msg, true);
                return;
            }
            handler.postDelayed(this, 1000L);
        }
    };

    private final Runnable updatePollTask = new Runnable() {
        @Override
        public void run() {
            if (isFinishing() || !updateChecking) return;
            updatePollAttempts++;
            String res = KfbBridge.readUpdateResult();
            long mt = KfbBridge.getUpdateResultMtime();
            // Never read a stale ERR|/OK| left over from a previous run (mt <= updateStartMtime, or 1s tmpfs mtime granularity on first poll).
            boolean fresh = (res != null) && (updateStartMtime == 0L || mt > updateStartMtime);
            if (fresh && updatePollAttempts <= 1 && res.startsWith("ERR|") && updateStartMtime > 0L && mt <= updateStartMtime + 1000L) {
                handler.postDelayed(this, 1000L);
                return;
            }
            if (fresh && res.startsWith("RUN|")) {
                String progress = res.substring(4).trim();
                if (!progress.isEmpty() && txtDiagStatus != null) {
                    txtDiagStatus.setText(progress);
                    txtDiagStatus.setVisibility(View.VISIBLE);
                }
                resetIdleClose();
                handler.postDelayed(this, 1000L);
                return;
            }
            if (fresh && (res.startsWith("OK|") || res.startsWith("ERR|"))) {
                updateChecking = false;
                if (btnCheckUpdate != null) {
                    btnCheckUpdate.setEnabled(true);
                    btnCheckUpdate.setText("检查更新");
                    styleButton(btnCheckUpdate, false);
                }
                String msg;
                if (res.startsWith("OK|uptodate|")) {
                    String ver = res.substring("OK|uptodate|".length()).trim();
                    if (ver.isEmpty()) ver = miniBuild;
                    msg = "已是最新版本 (" + ver + ")";
                } else if (res.startsWith("OK|updated|")) {
                    String ver = res.substring("OK|updated|".length()).trim();
                    if (ver.isEmpty()) ver = miniBuild;
                    miniBuild = ver;
                    refreshUi();
                    msg = "已更新至 " + ver + "，返回 Kindle 重新进入 Mini 即可生效";
                } else if (res.startsWith("ERR|")) {
                    String err = res.substring(4).trim();
                    if (err.isEmpty()) err = "请检查 Wi-Fi 连接";
                    msg = "更新失败：" + err;
                } else {
                    msg = "更新失败：返回格式异常";
                }
                if (txtDiagStatus != null) {
                    txtDiagStatus.setText(msg);
                    txtDiagStatus.setVisibility(View.VISIBLE);
                }
                InkUi.toast(MiniPanelActivity.this, msg, true);
                return;
            }
            if (updatePollAttempts >= 150) {
                updateChecking = false;
                if (btnCheckUpdate != null) {
                    btnCheckUpdate.setEnabled(true);
                    btnCheckUpdate.setText("检查更新");
                    styleButton(btnCheckUpdate, false);
                }
                String msg = "更新失败：检查更新超时，请检查 Wi-Fi 后重试";
                if (txtDiagStatus != null) {
                    txtDiagStatus.setText(msg);
                    txtDiagStatus.setVisibility(View.VISIBLE);
                }
                InkUi.toast(MiniPanelActivity.this, msg, true);
                return;
            }
            handler.postDelayed(this, 1000L);
        }
    };

    private final Runnable cleanPollTask = new Runnable() {
        @Override
        public void run() {
            if (isFinishing() || !cacheCleaning) return;
            cleanPollAttempts++;
            String res = KfbBridge.readCleanResult();
            long mt = KfbBridge.getCleanResultMtime();
            boolean fresh = (res != null) && (mt > cleanStartMtime || cleanPollAttempts >= 2);
            if (fresh && (res.startsWith("OK|") || res.startsWith("ERR|"))) {
                cacheCleaning = false;
                if (btnCleanCache != null) {
                    btnCleanCache.setEnabled(true);
                    btnCleanCache.setText("清理缓存");
                    styleButton(btnCleanCache, false);
                }
                String msg;
                if (res.startsWith("OK|")) {
                    String mb = res.substring(3).trim();
                    if (mb.isEmpty()) mb = "0";
                    msg = "已释放 " + mb + " MB 缓存（书架与登录不受影响）";
                    requestFreshStatus();
                } else {
                    String err = res.substring(4).trim();
                    if (err.isEmpty()) err = "清理失败";
                    msg = "清理失败：" + err;
                }
                if (txtDiagStatus != null) {
                    txtDiagStatus.setText(msg);
                    txtDiagStatus.setVisibility(View.VISIBLE);
                }
                InkUi.toast(MiniPanelActivity.this, msg, true);
                return;
            }
            if (cleanPollAttempts >= 30) {
                cacheCleaning = false;
                if (btnCleanCache != null) {
                    btnCleanCache.setEnabled(true);
                    btnCleanCache.setText("清理缓存");
                    styleButton(btnCleanCache, false);
                }
                String msg = "清理超时，请稍后重试";
                if (txtDiagStatus != null) {
                    txtDiagStatus.setText(msg);
                    txtDiagStatus.setVisibility(View.VISIBLE);
                }
                InkUi.toast(MiniPanelActivity.this, msg, true);
                return;
            }
            handler.postDelayed(this, 500L);
        }
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        overridePendingTransition(0, 0);
        loadState();
        setupWindow();
        setContentView(buildUi());
        refreshUi();
        requestFreshStatus();
        if (StatusOverlayService.enabled()) StatusOverlayService.send(this, StatusOverlayService.ACTION_HIDE);
        if (panelCard != null) {
            panelCard.getViewTreeObserver().addOnGlobalLayoutListener(new ViewTreeObserver.OnGlobalLayoutListener() {
                @Override
                public void onGlobalLayout() {
                    // 展开 / 收起“更多设置”也会变大小：等布局稳定 350 ms 再报
                    handler.removeCallbacks(rectTask);
                    if (!closeCleanSent && !isFinishing()) handler.postDelayed(rectTask, 350L);
                }
            });
        }
    }

    private String currentRect() {
        if (panelCard == null || panelCard.getWidth() <= 0 || panelCard.getHeight() <= 0) return null;
        int[] loc = new int[2];
        panelCard.getLocationOnScreen(loc);
        int m = dp(4);   // 边框和影子
        int x = Math.max(0, loc[0] - m);
        int y = Math.max(0, loc[1] - m);
        return x + " " + y + " " + (panelCard.getWidth() + 2 * m) + " " + (panelCard.getHeight() + 2 * m);
    }

    private void sendPanelRect() {
        if (closeCleanSent || isFinishing()) return;
        String r = currentRect();
        if (r == null || r.equals(lastRect)) return;
        KfbBridge.sendCmd("panelclean " + (lastRect == null ? "open " : "layout ") + r);
        lastRect = r;
    }

    private void sendCloseClean() {
        if (closeCleanSent) return;
        closeCleanSent = true;
        handler.removeCallbacks(rectTask);
        // 点了“全刷清残影”：整屏闪刷已经在做了，只让宿主恢复翻页动画等，不再单刷这一块
        KfbBridge.sendCmd(!fullRequested && lastRect != null ? "panelclean close " + lastRect : "panelclean close");
        boolean clockOn = SystemClock.uptimeMillis() - lastClockSetAt < 15000L ? clockOverlayOn : StatusOverlayService.enabled();
        if (clockOn) StatusOverlayService.send(this, StatusOverlayService.ACTION_SHOW, true);
    }

    private static final long IDLE_CLOSE_MS = 45000L;
    private final Runnable idleCloseTask = new Runnable() {
        @Override
        public void run() {
            if (isFinishing() || diagUploading || updateChecking) return;
            closePanel();
        }
    };

    private void resetIdleClose() {
        handler.removeCallbacks(idleCloseTask);
        handler.postDelayed(idleCloseTask, IDLE_CLOSE_MS);
    }

    @Override
    public void onUserInteraction() {
        super.onUserInteraction();
        resetIdleClose();
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        loadState();
        refreshUi();
        requestFreshStatus();
        resetIdleClose();
    }

    @Override
    protected void onResume() {
        super.onResume();
        requestFreshStatus();
        resetIdleClose();
    }

    @Override
    protected void onStop() {
        super.onStop();
        // 被别的界面盖住 / 被系统收掉（不是自己关的）：也要告诉宿主面板没了
        if (isFinishing()) sendCloseClean();
    }

    @Override
    protected void onPause() {
        super.onPause();
        handler.removeCallbacks(idleCloseTask);
        handler.removeCallbacks(statusRefreshTask);
        handler.removeCallbacks(diagPollTask);
        handler.removeCallbacks(updatePollTask);
        handler.removeCallbacks(cleanPollTask);
    }

    @Override
    public void onBackPressed() {
        closePanel();
    }

    @Override
    public void finish() {
        sendCloseClean();
        handler.removeCallbacks(idleCloseTask);
        handler.removeCallbacks(statusRefreshTask);
        handler.removeCallbacks(diagPollTask);
        handler.removeCallbacks(updatePollTask);
        handler.removeCallbacks(cleanPollTask);
        super.finish();
        overridePendingTransition(0, 0);
    }

    private void closePanel() {
        sendCloseClean();
        handler.removeCallbacks(idleCloseTask);
        handler.removeCallbacks(statusRefreshTask);
        handler.removeCallbacks(diagPollTask);
        handler.removeCallbacks(updatePollTask);
        handler.removeCallbacks(cleanPollTask);
        try {
            finishAndRemoveTask();
        } catch (Throwable ignored) {
            finish();
        }
        overridePendingTransition(0, 0);
    }

    private void requestFreshStatus() {
        KfbBridge.sendCmd("status");
        handler.removeCallbacks(statusRefreshTask);
        handler.postDelayed(statusRefreshTask, 300L);
        handler.postDelayed(statusRefreshTask, 900L);
    }

    private void setupWindow() {
        Window w = getWindow();
        if (w != null) {
            w.clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
            w.setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT);
        }
    }

    private void loadState() {
        long now = SystemClock.uptimeMillis();
        Map<String, String> s = KfbBridge.readSettings();
        Map<String, String> st = KfbBridge.readStatus(this);
        singleApp = KfbBridge.getSingleApp(s);
        if (now - lastModeSetAt > USER_EDIT_GUARD_MS) {
            smoothMode = parseInt(s.get("KFB_SMOOTH"), 2);
        }
        if (now - lastContrastSetAt > USER_EDIT_GUARD_MS) {
            contrast = clampContrast(parseFloat(s.get("KFB_CONTRAST"), 1.3f));
        }
        if (now - lastInvertSetAt > USER_EDIT_GUARD_MS) {
            String invVal = s.get("KFB_INVERT");
            if (invVal == null) invVal = st.get("invert");
            invertOn = "1".equals(invVal);
        }
        if (now - lastFlashSetAt > USER_EDIT_GUARD_MS) {
            flashPages = Math.max(0, parseInt(s.get("KFB_FLASH"), 8));
        }
        if (now - lastRotateSetAt > USER_EDIT_GUARD_MS) {
            int rd = parseInt(s.get("KFB_ROTATE"), 0);
            rotateDeg = (rd == 90 || rd == 180 || rd == 270) ? rd : 0;
        }
        accelHw = "1".equals(s.get("ACCEL_HW"));
        autoRotate = !"0".equals(s.get("KFB_AUTO_ROTATE"));
        pageKeysHw = "1".equals(s.get("PAGE_KEYS_HW"));
        if (now - lastPageKeysSwapSetAt > USER_EDIT_GUARD_MS) {
            pageKeysSwap = "1".equals(s.get("PAGE_KEYS_SWAP"));
        }
        if (now - lastAnimSetAt > USER_EDIT_GUARD_MS) {
            animOn = parseInt(s.get("KFB_ANIM_MODE"), 0) != 0;
        }
        if (now - lastWereadCoverSetAt > USER_EDIT_GUARD_MS) {
            String wc = readFirstLine("/dev/kfb/weread-cover");
            if ("0".equals(wc) || "1".equals(wc)) {
                wereadCoverOn = "1".equals(wc);
            } else {
                wereadCoverOn = !"0".equals(s.get("KFB_SAVER_WEREAD_COVER"));
            }
        }
        if (now - lastSaverTransSetAt > USER_EDIT_GUARD_MS) {
            String stv = readFirstLine("/dev/kfb/saver-trans");
            if ("0".equals(stv) || "1".equals(stv)) {
                saverTransOn = "1".equals(stv);
            } else {
                saverTransOn = "1".equals(s.get("KFB_SAVER_TRANS"));
            }
        }
        if (now - lastNativePanelSetAt > USER_EDIT_GUARD_MS) {
            String npv = readFirstLine("/dev/kfb/native-panel");
            if ("0".equals(npv) || "1".equals(npv)) {
                nativePanelOn = "1".equals(npv);
            } else {
                nativePanelOn = "1".equals(s.get("NATIVE_PANEL")) || "1".equals(s.get("MINI_NATIVE_PANEL"));
            }
        }
        if (now - lastClockSetAt > USER_EDIT_GUARD_MS) {
            clockOverlayOn = "1".equals(s.get("CLOCK_OVERLAY"));
        }
        if (now - lastWifiSetAt > USER_EDIT_GUARD_MS) {
            wifiOn = "1".equals(st.get("wifi"));
        }
        String ssidRaw = st.get("ssid");
        wifiSsid = ssidRaw != null ? ssidRaw.trim() : "";
        String lanRaw = st.get("lanip");
        wifiConnected = (lanRaw != null && !lanRaw.trim().isEmpty()) || !wifiSsid.isEmpty();
        if (now - lastDirectBootSetAt > USER_EDIT_GUARD_MS) {
            directBoot = "1".equals(st.get("directboot"));
        }

        int parsedBat = parseInt(st.get("battery"), -1);
        if (parsedBat >= 0 && parsedBat <= 100) {
            batteryPct = parsedBat;
            batteryCharging = "1".equals(st.get("charging"));
        }

        hasLight = !"0".equals(st.get("haslight"));
        int parsedMax = parseInt(st.get("lightmax"), 24);
        lightMax = (parsedMax > 0 && parsedMax <= 100) ? parsedMax : 24;
        if (now - lastLightSetAt > USER_EDIT_GUARD_MS && st.containsKey("light")) {
            lightLevel = clampRange(parseInt(st.get("light"), lightLevel), 0, lightMax);
        }

        hasWarmth = "1".equals(st.get("haswarmth"));
        if (now - lastWarmthSetAt > USER_EDIT_GUARD_MS && st.containsKey("warmth")) {
            warmthLevel = clampRange(parseInt(st.get("warmth"), warmthLevel), 0, lightMax);
        }

        String mb = st.get("minibuild");
        if (mb != null && !mb.trim().isEmpty()) {
            miniBuild = mb.trim();
        }
        String mf = st.get("memfree_mb");
        if (mf == null) mf = st.get("memavail_mb");
        memFreeMb = parseInt(mf, memFreeMb);
        diskFreeMb = parseInt(st.get("diskfree_mb"), diskFreeMb);
        String tb = st.get("turbo");
        if (tb != null) {
            turboOn = !"0".equals(tb.trim());
        }
    }

    private View buildUi() {
        FrameLayout backdrop = new FrameLayout(this);
        backdrop.setBackgroundColor(Color.TRANSPARENT);
        backdrop.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                closePanel();
            }
        });

        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setClickable(true);
        GradientDrawable cardBg = new GradientDrawable();
        cardBg.setCornerRadius(dp(10));   // 和完整版桌面同一套：圆角细框
        cardBg.setColor(Color.WHITE);
        cardBg.setStroke(dp(2), Color.BLACK);
        card.setBackground(cardBg);
        panelCard = card;
        int pad = dp(10);
        card.setPadding(pad, pad, pad, pad);

        // Header row: title + battery + FULL refresh + close
        LinearLayout header = new LinearLayout(this);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);

        LinearLayout titleBox = new LinearLayout(this);
        titleBox.setOrientation(LinearLayout.VERTICAL);

        txtTitle = new TextView(this);
        txtTitle.setText("VeraDroid Mini " + miniBuild);
        txtTitle.setTextColor(Color.BLACK);
        txtTitle.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
        txtTitle.setTypeface(Typeface.DEFAULT_BOLD);
        titleBox.addView(txtTitle);

        txtBattery = new TextView(this);
        txtBattery.setTextColor(Color.BLACK);
        txtBattery.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        txtBattery.setTypeface(Typeface.DEFAULT_BOLD);
        titleBox.addView(txtBattery);

        LinearLayout.LayoutParams titleLp = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
        header.addView(titleBox, titleLp);

        TextView btnFull = makeButton("全刷清残影", false);
        btnFull.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                fullRequested = true;
                KfbBridge.sendCmd("clear");
                closePanel();
            }
        });
        header.addView(btnFull);

        TextView btnClose = makeButton("关闭", false);
        btnClose.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                closePanel();
            }
        });
        LinearLayout.LayoutParams closeLp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        closeLp.leftMargin = dp(8);
        header.addView(btnClose, closeLp);
        card.addView(header);

        txtTurboStatus = new TextView(this);
        txtTurboStatus.setTextColor(Color.BLACK);
        txtTurboStatus.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
        txtTurboStatus.setMaxLines(2);
        LinearLayout.LayoutParams turboLp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        turboLp.topMargin = dp(4);
        card.addView(txtTurboStatus, turboLp);

        // Row 0: Backlight (frontlight) control
        LinearLayout lightContainer = makeRow(dp(10));
        lightRow = lightContainer;
        TextView btnLightMinus = makeCompactButton("背光 -");
        btnLightMinus.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                stepLight(-1);
            }
        });
        lightContainer.addView(btnLightMinus);

        LinearLayout lightMid = new LinearLayout(this);
        lightMid.setOrientation(LinearLayout.VERTICAL);
        lightMid.setGravity(Gravity.CENTER_HORIZONTAL);
        txtLight = new TextView(this);
        txtLight.setGravity(Gravity.CENTER);
        txtLight.setTextColor(Color.BLACK);
        txtLight.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        txtLight.setTypeface(Typeface.DEFAULT_BOLD);
        lightMid.addView(txtLight);

        seekLight = new SeekBar(this);
        InkUi.styleSeekBar(this, seekLight);   // 墨水屏外观：白底黑框轨道、黑色进度、方块拖块
        seekLight.setMax(lightMax);
        seekLight.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override
            public void onProgressChanged(SeekBar seekBar, int progress, boolean fromUser) {
                if (updatingSeekBars || !fromUser) return;
                lightLevel = clampRange(progress, 0, lightMax);
                txtLight.setText(formatLightText(lightLevel, lightMax));
            }

            @Override
            public void onStartTrackingTouch(SeekBar seekBar) {}

            @Override
            public void onStopTrackingTouch(SeekBar seekBar) {
                if (updatingSeekBars) return;
                setLightLevel(seekBar.getProgress());
            }
        });
        lightMid.addView(seekLight, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        LinearLayout.LayoutParams midLp = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
        midLp.leftMargin = dp(8);
        midLp.rightMargin = dp(8);
        lightContainer.addView(lightMid, midLp);

        TextView btnLightPlus = makeCompactButton("背光 +");
        btnLightPlus.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                stepLight(1);
            }
        });
        lightContainer.addView(btnLightPlus);
        card.addView(lightContainer);

        // Optional Row 0b: Warmth control (only shown when hardware supports it)
        LinearLayout warmthContainer = makeRow(dp(8));
        warmthRow = warmthContainer;
        TextView btnWarmMinus = makeCompactButton("暖光 -");
        btnWarmMinus.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                stepWarmth(-1);
            }
        });
        warmthContainer.addView(btnWarmMinus);

        LinearLayout warmthMid = new LinearLayout(this);
        warmthMid.setOrientation(LinearLayout.VERTICAL);
        warmthMid.setGravity(Gravity.CENTER_HORIZONTAL);
        txtWarmth = new TextView(this);
        txtWarmth.setGravity(Gravity.CENTER);
        txtWarmth.setTextColor(Color.BLACK);
        txtWarmth.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        txtWarmth.setTypeface(Typeface.DEFAULT_BOLD);
        warmthMid.addView(txtWarmth);

        seekWarmth = new SeekBar(this);
        InkUi.styleSeekBar(this, seekWarmth);   // 墨水屏外观：白底黑框轨道、黑色进度、方块拖块
        seekWarmth.setMax(lightMax);
        seekWarmth.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override
            public void onProgressChanged(SeekBar seekBar, int progress, boolean fromUser) {
                if (updatingSeekBars || !fromUser) return;
                warmthLevel = clampRange(progress, 0, lightMax);
                txtWarmth.setText(formatWarmthText(warmthLevel, lightMax));
            }

            @Override
            public void onStartTrackingTouch(SeekBar seekBar) {}

            @Override
            public void onStopTrackingTouch(SeekBar seekBar) {
                if (updatingSeekBars) return;
                setWarmthLevel(seekBar.getProgress());
            }
        });
        warmthMid.addView(seekWarmth, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        LinearLayout.LayoutParams wMidLp = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
        wMidLp.leftMargin = dp(8);
        wMidLp.rightMargin = dp(8);
        warmthContainer.addView(warmthMid, wMidLp);

        TextView btnWarmPlus = makeCompactButton("暖光 +");
        btnWarmPlus.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                stepWarmth(1);
            }
        });
        warmthContainer.addView(btnWarmPlus);
        card.addView(warmthContainer);

        // Row 1: Refresh mode (清晰 / 均衡 / 极速)
        LinearLayout modeRow = makeRow(dp(10));
        btnClearMode = makeFlexButton("清晰", modeRow, 0);
        btnBalancedMode = makeFlexButton("均衡", modeRow, dp(8));
        btnFastMode = makeFlexButton("极速", modeRow, dp(8));

        btnClearMode.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                // 老机型（512 MB 级：PW3 / PW4 / Voyage / Oasis / KT4 等）上“清晰”用最准的灰度刷新，每次刷新明显更慢；
                // 用户诊断里同机型“觉得卡”的一组选清晰的比例高得多，点的时候说一声（只提示，不拦）
                if (smoothMode != 3 && isSlowDevice()) {
                    InkUi.toast(MiniPanelActivity.this, "清晰档在这台机器上刷新会明显变慢，翻页、滚动觉得卡可以换回“均衡”", true);
                }
                setSmoothMode(3);
            }
        });
        btnBalancedMode.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                setSmoothMode(2);
            }
        });
        btnFastMode.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                setSmoothMode(4);
            }
        });
        card.addView(modeRow);

        // Row 2: Contrast - / value / +
        LinearLayout contrastRow = makeRow(dp(8));
        TextView btnMinus = makeFlexButton("对比度 -", contrastRow, 0);
        txtContrast = new TextView(this);
        txtContrast.setGravity(Gravity.CENTER);
        txtContrast.setTextColor(Color.BLACK);
        txtContrast.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        txtContrast.setTypeface(Typeface.DEFAULT_BOLD);
        LinearLayout.LayoutParams valLp = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
        valLp.leftMargin = dp(8);
        contrastRow.addView(txtContrast, valLp);
        TextView btnPlus = makeFlexButton("对比度 +", contrastRow, dp(8));

        btnMinus.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                stepContrast(-0.1f);
            }
        });
        btnPlus.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                stepContrast(0.1f);
            }
        });
        card.addView(contrastRow);

        // Row 2b: Night Mode Invert + Auto Full-Refresh Pages + Screen Rotation
        LinearLayout displayRow = makeRow(dp(8));
        btnInvert = makeFlexButton("反色夜间：关", displayRow, 0);
        btnInvert.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                toggleInvert();
            }
        });
        btnAutoFlash = makeFlexButton("自动全刷：关闭", displayRow, dp(8));
        btnAutoFlash.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                cycleAutoFlash();
            }
        });
        btnRotate = makeFlexButton("方向：竖屏", displayRow, dp(8));
        btnRotate.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                cycleRotate();
            }
        });
        btnWifi = makeFlexButton("Wi-Fi", displayRow, dp(8));
        btnWifi.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                lastWifiSetAt = SystemClock.uptimeMillis();
                wifiOn = !wifiOn;
                KfbBridge.sendCmd(wifiOn ? "wifi 1" : "wifi 0");
                refreshUi();
            }
        });
        card.addView(displayRow);

        // Crisp 1dp hairline divider matching Mainline BlocksPanel card style
        View actionRule = new View(this);
        actionRule.setBackgroundColor(Color.BLACK);
        LinearLayout.LayoutParams ruleLp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, Math.max(1, dp(1)));
        ruleLp.topMargin = dp(10);
        card.addView(actionRule, ruleLp);

        // Row 3: Core Actions — Reopen Reading App + Return to Kindle + Full Exit
        LinearLayout actionRow = makeRow(dp(10));
        TextView btnReopen = makeFlexButton("回阅读应用", actionRow, 0);
        btnReopen.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                Intent launch = getPackageManager().getLaunchIntentForPackage(singleApp);
                if (launch != null) {
                    launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_NO_ANIMATION);
                    try {
                        startActivity(launch);
                    } catch (Throwable ignored) {}
                }
                finish();
                overridePendingTransition(0, 0);
            }
        });
        TextView btnExit = makeFlexButton("返回 Kindle", actionRow, dp(8));
        styleButton(btnExit, true);
        btnExit.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                KfbBridge.sendCmd("exit");
                closePanel();
            }
        });
        TextView btnQuitFull = makeFlexButton("完全退出", actionRow, dp(8));
        btnQuitFull.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                new InkUi.Builder(MiniPanelActivity.this)
                        .title("完全退出 VeraDroid Mini")
                        .message("将彻底关闭 Android 容器并释放全部内存（不保留后台冻结），确定退出吗？")
                        .negative("取消", null)
                        .positive("完全退出", new Runnable() {
                            @Override
                            public void run() {
                                KfbBridge.sendCmd("quit_full");
                                closePanel();
                            }
                        })
                        .show();
            }
        });
        card.addView(actionRow);

        // Row 4: 1-tap expandable "更多设置" drawer (keeps default pull-down ultra-compact)
        LinearLayout moreToggleRow = makeRow(dp(8));
        btnMoreToggle = makeFlexButton("更多设置 +", moreToggleRow, 0);
        btnMoreToggle.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                moreExpanded = !moreExpanded;
                if (moreContainer != null) {
                    moreContainer.setVisibility(moreExpanded ? View.VISIBLE : View.GONE);
                }
                btnMoreToggle.setText(moreExpanded ? "收起更多设置 -" : "更多设置 +");
            }
        });
        card.addView(moreToggleRow);

        // Expandable container for infrequent toggles & maintenance tools (collapsed by default)
        moreContainer = new LinearLayout(this);
        moreContainer.setOrientation(LinearLayout.VERTICAL);
        moreContainer.setVisibility(View.GONE);

        // More Row A: Direct-Boot + Page-Turn Anim + Auto-Rotate (if ACCEL_HW) + Page-Key Swap (if PAGE_KEYS_HW)
        LinearLayout toggleRow = makeRow(dp(8));
        btnDirectBoot = makeFlexButton("开机直进：关", toggleRow, 0);
        btnDirectBoot.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                lastDirectBootSetAt = SystemClock.uptimeMillis();
                directBoot = !directBoot;
                KfbBridge.sendCmd(directBoot ? "directboot 1" : "directboot 0");
                refreshUi();
                handler.removeCallbacks(statusRefreshTask);
                handler.postDelayed(statusRefreshTask, 800L);
            }
        });
        btnAnim = makeFlexButton("翻页动画：关", toggleRow, dp(8));
        btnAnim.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                animOn = !animOn;
                lastAnimSetAt = SystemClock.uptimeMillis();
                KfbBridge.applySetting("KFB_ANIM_MODE", animOn ? "1" : "0");
                refreshUi();
            }
        });
        if (accelHw) {
            btnAutoRotate = makeFlexButton("重力：开", toggleRow, dp(8));
            btnAutoRotate.setOnClickListener(new View.OnClickListener() {
                @Override
                public void onClick(View v) {
                    autoRotate = !autoRotate;
                    KfbBridge.applySetting("KFB_AUTO_ROTATE", autoRotate ? "1" : "0");
                    refreshUi();
                }
            });
        }
        if (pageKeysHw) {
            btnPageKeysSwap = makeFlexButton("翻页键 / 蓝牙翻页器：默认", toggleRow, dp(8));
            btnPageKeysSwap.setOnClickListener(new View.OnClickListener() {
                @Override
                public void onClick(View v) {
                    pageKeysSwap = !pageKeysSwap;
                    lastPageKeysSwapSetAt = SystemClock.uptimeMillis();
                    KfbBridge.applySetting("PAGE_KEYS_SWAP", pageKeysSwap ? "1" : "0");
                    refreshUi();
                }
            });
        }
        moreContainer.addView(toggleRow);

        // More Row B: Cover Screensaver + Transparent Screensaver + 0ms Native Panel
        LinearLayout extraRow = makeRow(dp(8));
        btnWereadCover = makeFlexButton("封面屏保：开", extraRow, 0);
        btnWereadCover.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                wereadCoverOn = !wereadCoverOn;
                lastWereadCoverSetAt = SystemClock.uptimeMillis();
                KfbBridge.sendCmd("wereadcover " + (wereadCoverOn ? "1" : "0"));
                if (wereadCoverOn && saverTransOn) {
                    saverTransOn = false;
                    lastSaverTransSetAt = SystemClock.uptimeMillis();
                    KfbBridge.sendCmd("savertrans 0");
                }
                refreshUi();
            }
        });
        btnSaverTrans = makeFlexButton("透明屏保：关", extraRow, dp(8));
        btnSaverTrans.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                saverTransOn = !saverTransOn;
                lastSaverTransSetAt = SystemClock.uptimeMillis();
                KfbBridge.sendCmd("savertrans " + (saverTransOn ? "1" : "0"));
                refreshUi();
            }
        });
        btnNativePanel = makeFlexButton("极速面板(0ms)：关", extraRow, dp(8));
        btnNativePanel.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                nativePanelOn = !nativePanelOn;
                lastNativePanelSetAt = SystemClock.uptimeMillis();
                KfbBridge.sendCmd("nativepanel " + (nativePanelOn ? "1" : "0"));
                refreshUi();
                String msg = nativePanelOn
                        ? "已开启极速原生面板 (0ms)，下次下拉零内存瞬开；点 Full Panel 可切回完整面板"
                        : "已切回完整面板";
                if (txtDiagStatus != null) {
                    txtDiagStatus.setText(msg);
                    txtDiagStatus.setVisibility(View.VISIBLE);
                }
                InkUi.toast(MiniPanelActivity.this, msg, false);
            }
        });
        moreContainer.addView(extraRow);

        // More Row B2: 阅读时右上角显示时间和电量（#131）
        LinearLayout clockRow = makeRow(dp(8));
        btnClock = makeFlexButton("阅读时显示时间电量：关", clockRow, 0);
        btnClock.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                clockOverlayOn = !clockOverlayOn;
                lastClockSetAt = SystemClock.uptimeMillis();
                KfbBridge.applySetting("CLOCK_OVERLAY", clockOverlayOn ? "1" : "0");
                // 面板开着时浮层先藏着（关面板时会按设置显示 / 收掉）；关的时候马上收掉
                if (!clockOverlayOn) StatusOverlayService.send(MiniPanelActivity.this, StatusOverlayService.ACTION_STOP);
                refreshUi();
            }
        });
        // 时间电量放在哪个角（#188）：点一下换下一个位置
        clockPosCur = StatusOverlayService.pos();
        btnClockPos = makeFlexButton("位置：" + clockPosName(clockPosCur), clockRow, dp(8));
        btnClockPos.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                String cur = clockPosCur;
                String next = "tr".equals(cur) ? "tl" : "tl".equals(cur) ? "bl" : "bl".equals(cur) ? "br" : "tr";
                clockPosCur = next;
                KfbBridge.applySetting("CLOCK_POS", next);
                btnClockPos.setText("位置：" + clockPosName(next));
            }
        });
        moreContainer.addView(clockRow);

        // 阅读与耗电统计（功能清单 R16，反馈 #386）：读书时长按天 / 周、每小时掉电、休眠掉电。数据只在本机（ReadStats）
        LinearLayout statsRow = makeRow(dp(8));
        TextView btnStats = makeFlexButton("阅读与耗电统计", statsRow, 0);
        btnStats.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                showStats();
            }
        });
        moreContainer.addView(statsRow);

        // More Row C: One-Click Diagnostic Log Upload + Online Update Check + Cache Clean
        LinearLayout diagRow = makeRow(dp(8));
        btnUploadDiag = makeFlexButton("上传日志", diagRow, 0);
        btnUploadDiag.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                startDiagUpload();
            }
        });
        btnCheckUpdate = makeFlexButton("检查更新", diagRow, dp(8));
        btnCheckUpdate.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                startUpdateCheck();
            }
        });
        btnCleanCache = makeFlexButton("清理缓存", diagRow, dp(8));
        btnCleanCache.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                startCleanCache();
            }
        });
        moreContainer.addView(diagRow);
        // More Row D: 卸载（FB-385：新固件装不了 KUAL；先选方式再确认，见 MiniUninstall）
        LinearLayout uninstallRow = makeRow(dp(8));
        makeFlexButton("卸载 Mini…", uninstallRow, 0).setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                MiniUninstall.show(MiniPanelActivity.this);
            }
        });
        moreContainer.addView(uninstallRow);
        card.addView(moreContainer);

        txtDiagStatus = new TextView(this);
        txtDiagStatus.setGravity(Gravity.CENTER);
        txtDiagStatus.setTextColor(Color.BLACK);
        txtDiagStatus.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
        txtDiagStatus.setVisibility(View.GONE);
        LinearLayout.LayoutParams diagStatusLp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        diagStatusLp.topMargin = dp(6);
        card.addView(txtDiagStatus, diagStatusLp);

        FrameLayout.LayoutParams cardLp = new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT);
        cardLp.gravity = Gravity.TOP;
        cardLp.leftMargin = dp(8);
        cardLp.rightMargin = dp(8);
        cardLp.topMargin = dp(8);
        backdrop.addView(card, cardLp);
        return backdrop;
    }

    private void showStats() {
        String text = ReadStats.report(this, singleApp);
        // 看统计时面板别到 45 秒自己关掉（对话框上的点按不经过面板的 onUserInteraction），看完再重新计时
        handler.removeCallbacks(idleCloseTask);
        android.app.Dialog d = new InkUi.Builder(this)
                .title("阅读与耗电统计")
                .message(text)
                .scrollable()
                .positive("关闭", null)
                .show();
        if (d == null) {
            resetIdleClose();
            return;
        }
        d.setOnDismissListener(new android.content.DialogInterface.OnDismissListener() {
            @Override
            public void onDismiss(android.content.DialogInterface di) {
                if (!isFinishing()) resetIdleClose();
            }
        });
    }

    private void stepLight(int delta) {
        setLightLevel(lightLevel + delta);
    }

    private void setLightLevel(int val) {
        lightLevel = clampRange(val, 0, lightMax);
        lastLightSetAt = SystemClock.uptimeMillis();
        KfbBridge.sendCmd("light " + lightLevel);
        refreshUi();
    }

    private void stepWarmth(int delta) {
        setWarmthLevel(warmthLevel + delta);
    }

    private void setWarmthLevel(int val) {
        warmthLevel = clampRange(val, 0, lightMax);
        lastWarmthSetAt = SystemClock.uptimeMillis();
        KfbBridge.sendCmd("warmth " + warmthLevel);
        refreshUi();
    }

    private boolean isSlowDevice() {
        try {
            android.app.ActivityManager am = (android.app.ActivityManager) getSystemService(ACTIVITY_SERVICE);
            android.app.ActivityManager.MemoryInfo mi = new android.app.ActivityManager.MemoryInfo();
            am.getMemoryInfo(mi);
            return mi.totalMem > 0 && mi.totalMem < 600L * 1024 * 1024;
        } catch (Throwable t) {
            return false;
        }
    }

    private void setSmoothMode(int mode) {
        smoothMode = mode;
        lastModeSetAt = SystemClock.uptimeMillis();
        KfbBridge.applySetting("KFB_SMOOTH", String.valueOf(mode));
        refreshUi();
    }

    private void stepContrast(float delta) {
        contrast = clampContrast(Math.round((contrast + delta) * 10f) / 10f);
        lastContrastSetAt = SystemClock.uptimeMillis();
        KfbBridge.applySetting("KFB_CONTRAST", String.format(Locale.US, "%.1f", contrast));
        refreshUi();
    }

    private void toggleInvert() {
        invertOn = !invertOn;
        lastInvertSetAt = SystemClock.uptimeMillis();
        KfbBridge.applySetting("KFB_INVERT", invertOn ? "1" : "0");
        refreshUi();
    }

    private void cycleAutoFlash() {
        int next = FLASH_PRESETS[0];
        for (int preset : FLASH_PRESETS) {
            if (preset > flashPages) {
                next = preset;
                break;
            }
        }
        flashPages = next;
        lastFlashSetAt = SystemClock.uptimeMillis();
        KfbBridge.applySetting("KFB_FLASH", String.valueOf(flashPages));
        refreshUi();
    }

    private void cycleRotate() {
        final int prev = rotateDeg;
        final String[] labels = { "竖屏 0°", "横屏 90°", "倒竖 180°", "反横 270°" };
        int curIdx = 0;
        for (int i = 0; i < ROTATE_PRESETS.length; i++) {
            if (ROTATE_PRESETS[i] == prev) {
                curIdx = i;
                break;
            }
        }
        final int prevF = prev;
        new InkUi.Builder(this)
                .title("选择屏幕方向")
                .items(labels, curIdx, new InkUi.OnPick() {
                    @Override
                    public void pick(int which) {
                        if (which < 0 || which >= ROTATE_PRESETS.length) return;
                        final int next = ROTATE_PRESETS[which];
                        if (next == prevF) return;
                        final boolean axisChanged = ((prevF % 180) != (next % 180));
                        final String label = formatRotateName(next);
                        if (axisChanged) {
                            new InkUi.Builder(MiniPanelActivity.this)
                                    .title("切换屏幕方向")
                                    .message("切换为「" + label + "」将重启 Mini（防误触确认），确定继续吗？")
                                    .negative("取消", null)
                                    .positive("确认切换", new Runnable() {
                                        @Override
                                        public void run() {
                                            applyRotate(next, true, label);
                                        }
                                    })
                                    .show();
                        } else {
                            applyRotate(next, false, label);
                        }
                    }
                })
                .negative("取消", null)
                .show();
    }

    private void applyRotate(int next, boolean axisChanged, String label) {
        rotateDeg = next;
        lastRotateSetAt = SystemClock.uptimeMillis();
        KfbBridge.applySetting("KFB_ROTATE", String.valueOf(rotateDeg));
        refreshUi();
        String msg = axisChanged
                ? ("正在切换为" + label + "并重启 Mini...")
                : ("已切换为" + label + "（即时生效）");
        if (txtDiagStatus != null) {
            txtDiagStatus.setText(msg);
            txtDiagStatus.setVisibility(View.VISIBLE);
        }
        InkUi.toast(this, msg, false);
    }

    private void startDiagUpload() {
        if (diagUploading) return;
        diagUploading = true;
        diagStartMtime = KfbBridge.getDiagResultMtime();
        diagPollAttempts = 0;
        if (btnUploadDiag != null) {
            btnUploadDiag.setText("正在上传日志...");
            styleButton(btnUploadDiag, true);
        }
        if (txtDiagStatus != null) {
            txtDiagStatus.setText("正在打包并上传诊断日志，请稍候...");
            txtDiagStatus.setVisibility(View.VISIBLE);
        }
        KfbBridge.sendCmd("diag");
        handler.removeCallbacks(diagPollTask);
        handler.postDelayed(diagPollTask, 1200L);
    }

    private void startUpdateCheck() {
        if (updateChecking) return;
        updateChecking = true;
        updateStartMtime = KfbBridge.getUpdateResultMtime();
        updatePollAttempts = 0;
        if (btnCheckUpdate != null) {
            btnCheckUpdate.setEnabled(false);
            btnCheckUpdate.setText("正在检查更新...");
            styleButton(btnCheckUpdate, true);
        }
        if (txtDiagStatus != null) {
            txtDiagStatus.setText("正在连接更新服务器，请稍候...");
            txtDiagStatus.setVisibility(View.VISIBLE);
        }
        KfbBridge.sendCmd("mini-update");
        handler.removeCallbacks(updatePollTask);
        handler.postDelayed(updatePollTask, 1000L);
    }

    private void startCleanCache() {
        if (cacheCleaning) return;
        cacheCleaning = true;
        cleanStartMtime = KfbBridge.getCleanResultMtime();
        cleanPollAttempts = 0;
        if (btnCleanCache != null) {
            btnCleanCache.setEnabled(false);
            btnCleanCache.setText("正在清理...");
            styleButton(btnCleanCache, true);
        }
        if (txtDiagStatus != null) {
            txtDiagStatus.setText("正在清理微信读书缓存（书架与登录不受影响）...");
            txtDiagStatus.setVisibility(View.VISIBLE);
        }
        KfbBridge.sendCmd("mini-clean-cache");
        handler.removeCallbacks(cleanPollTask);
        handler.postDelayed(cleanPollTask, 500L);
    }

    private void refreshUi() {
        if (txtTitle != null) {
            txtTitle.setText("VeraDroid Mini " + miniBuild + (turboOn ? " Turbo" : ""));
        }
        if (txtTurboStatus != null) {
            String memStr = (memFreeMb >= 0) ? String.valueOf(memFreeMb) : "--";
            String diskStr = (diskFreeMb >= 0) ? String.valueOf(diskFreeMb) : "--";
            txtTurboStatus.setText("VeraDroid Mini " + miniBuild + (turboOn ? " Turbo" : "")
                    + " · 可用内存 " + memStr + " MB · 剩余空间 " + diskStr + " MB");
        }
        String timeStr = new SimpleDateFormat("HH:mm", Locale.US).format(new Date());
        if (batteryPct >= 0) {
            txtBattery.setText(String.format(Locale.US, batteryCharging ? "%s · 充电中 %d%%" : "%s · 电量 %d%%", timeStr, batteryPct));
        } else {
            txtBattery.setText(timeStr + " · 电量 --%");
        }

        updatingSeekBars = true;
        try {
            lightRow.setVisibility(hasLight ? View.VISIBLE : View.GONE);
            if (seekLight.getMax() != lightMax) seekLight.setMax(lightMax);
            seekLight.setProgress(lightLevel);
            txtLight.setText(formatLightText(lightLevel, lightMax));

            warmthRow.setVisibility(hasWarmth ? View.VISIBLE : View.GONE);
            if (seekWarmth.getMax() != lightMax) seekWarmth.setMax(lightMax);
            seekWarmth.setProgress(warmthLevel);
            txtWarmth.setText(formatWarmthText(warmthLevel, lightMax));
        } finally {
            updatingSeekBars = false;
        }

        styleButton(btnClearMode, smoothMode == 3);
        styleButton(btnBalancedMode, smoothMode == 2);
        styleButton(btnFastMode, smoothMode == 4 || smoothMode == 1);
        txtContrast.setText(String.format(Locale.US, "对比度 %.1f", contrast));
        if (btnInvert != null) {
            btnInvert.setText(invertOn ? "反色：开" : "反色：关");
            styleButton(btnInvert, invertOn);
        }
        if (btnAutoFlash != null) {
            btnAutoFlash.setText(formatFlashText(flashPages));
            styleButton(btnAutoFlash, flashPages > 0);
        }
        if (btnRotate != null) {
            btnRotate.setText("方向：" + formatRotateName(rotateDeg));
            styleButton(btnRotate, rotateDeg != 0);
        }
        if (!wifiOn) {
            btnWifi.setText("Wi-Fi：关");
        } else if (!wifiSsid.isEmpty()) {
            btnWifi.setText("Wi-Fi：" + wifiSsid);
        } else if (wifiConnected) {
            btnWifi.setText("Wi-Fi：已连接");
        } else {
            // 老固件（KPW2 等）读不到网络名和 IP：不能说“未连接”（群反馈：明明连着却显示未连接），只说开着
            btnWifi.setText("Wi-Fi：开");
        }
        styleButton(btnWifi, wifiOn);
        if (btnDirectBoot != null) {
            btnDirectBoot.setText(directBoot ? "直进：开" : "直进：关");
            styleButton(btnDirectBoot, directBoot);
        }
        if (btnNativePanel != null) {
            btnNativePanel.setText(nativePanelOn ? "极速面板(0ms)：开" : "极速面板(0ms)：关");
            styleButton(btnNativePanel, nativePanelOn);
        }
        if (btnAutoRotate != null) {
            btnAutoRotate.setText(autoRotate ? "重力：开" : "重力：关");
            styleButton(btnAutoRotate, autoRotate);
        }
        if (btnAnim != null) {
            btnAnim.setText(animOn ? "翻页动画：开" : "翻页动画：关");
            styleButton(btnAnim, animOn);
        }
        if (btnWereadCover != null) {
            btnWereadCover.setText(wereadCoverOn ? "封面屏保：开" : "封面屏保：关");
            styleButton(btnWereadCover, wereadCoverOn);
        }
        if (btnClock != null) {
            btnClock.setText(clockOverlayOn ? "阅读时显示时间电量：开" : "阅读时显示时间电量：关");
            styleButton(btnClock, clockOverlayOn);
        }
        if (btnSaverTrans != null) {
            btnSaverTrans.setText(saverTransOn ? "透明屏保：开" : "透明屏保：关");
            styleButton(btnSaverTrans, saverTransOn);
        }
        if (btnPageKeysSwap != null) {
            btnPageKeysSwap.setText(pageKeysSwap ? "翻页键 / 蓝牙翻页器：对调" : "翻页键 / 蓝牙翻页器：默认");
            styleButton(btnPageKeysSwap, pageKeysSwap);
        }
    }

    private static String formatLightText(int level, int max) {
        if (level <= 0) return String.format(Locale.US, "背光 关闭 (0/%d)", max);
        return String.format(Locale.US, "背光 %d/%d", level, max);
    }

    private static String formatWarmthText(int level, int max) {
        return String.format(Locale.US, "暖光 %d/%d", level, max);
    }

    private static String formatFlashText(int pages) {
        if (pages <= 0) return "全刷：关";
        if (pages == 1) return "全刷：每页";
        return "全刷：" + pages + "页";
    }

    private static String formatRotateName(int deg) {
        switch (deg) {
            case 90: return "横屏";
            case 180: return "倒置";
            case 270: return "反横";
            default: return "竖屏";
        }
    }

    private LinearLayout makeRow(int topMargin) {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = topMargin;
        row.setLayoutParams(lp);
        return row;
    }

    private TextView makeFlexButton(String text, LinearLayout parent, int leftMargin) {
        TextView tv = makeButton(text, false);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
        lp.leftMargin = leftMargin;
        parent.addView(tv, lp);
        return tv;
    }

    private TextView makeCompactButton(String text) {
        TextView tv = makeButton(text, false);
        tv.setPadding(dp(12), dp(8), dp(12), dp(8));
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        return tv;
    }

    private TextView makeButton(String text, boolean active) {
        TextView tv = new TextView(this);
        tv.setText(text);
        tv.setGravity(Gravity.CENTER);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        tv.setTypeface(Typeface.DEFAULT_BOLD);
        tv.setSingleLine(true);
        tv.setEllipsize(android.text.TextUtils.TruncateAt.END);
        tv.setMinimumHeight(dp(40));
        tv.setPadding(dp(6), dp(9), dp(6), dp(9));
        styleButton(tv, active);
        return tv;
    }

    private void styleButton(TextView tv, boolean active) {
        tv.setTextColor(active ? Color.WHITE : Color.BLACK);
        GradientDrawable bg = new GradientDrawable();
        bg.setCornerRadius(dp(10));   // 和完整版桌面同一套：圆角细框
        bg.setColor(active ? Color.BLACK : Color.WHITE);
        bg.setStroke(dp(2), Color.BLACK);
        bg.setCornerRadius(dp(6));
        tv.setBackground(bg);
    }

    private int dp(int v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    private static int parseInt(String s, int fallback) {
        if (s == null) return fallback;
        try { return Integer.parseInt(s.trim()); } catch (Exception e) { return fallback; }
    }

    private static float parseFloat(String s, float fallback) {
        if (s == null) return fallback;
        try { return Float.parseFloat(s.trim()); } catch (Exception e) { return fallback; }
    }

    private static int clampRange(int v, int lo, int hi) {
        if (v < lo) return lo;
        if (v > hi) return hi;
        return v;
    }

    private static float clampContrast(float v) {
        if (v < 1.0f) return 1.0f;
        if (v > 2.5f) return 2.5f;
        return v;
    }

    private static String readFirstLine(String path) {
        java.io.BufferedReader br = null;
        try {
            br = new java.io.BufferedReader(new java.io.FileReader(path));
            String line = br.readLine();
            return line != null ? line.trim() : null;
        } catch (Exception e) {
            return null;
        } finally {
            if (br != null) {
                try { br.close(); } catch (Exception ignored) {}
            }
        }
    }
}
