package com.veradroid.mini;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.File;

public class InstallPromptActivity extends Activity {
    static final String EXTRA_PKG = "pkg";
    private static final long POLL_INTERVAL_MS = 2000L;
    private static final String INSTALLING_FLAG_PATH = "/dev/kfb/ctl/installing.apk";
    private static final String STAGING_APK_PATH = "/data/local/tmp/vdinst.apk";

    private final Handler mHandler = new Handler(Looper.getMainLooper());
    private String mTargetPkg;
    private TextView mHeadingView;
    private TextView mBodyView;
    private TextView mSubView;
    private Boolean mShowingInstalling;

    private final Runnable mPollRunnable = new Runnable() {
        @Override
        public void run() {
            if (isFinishing()) return;
            if (!updateState()) {
                mHandler.postDelayed(this, POLL_INTERVAL_MS);
            }
        }
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        mTargetPkg = resolveTargetPkg(getIntent());

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setGravity(Gravity.CENTER);
        root.setBackgroundColor(Color.WHITE);
        int pad = dp(32);
        root.setPadding(pad, pad, pad, pad);

        mHeadingView = new TextView(this);
        mHeadingView.setTextColor(Color.BLACK);
        mHeadingView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 24);
        mHeadingView.setTypeface(Typeface.DEFAULT_BOLD);
        mHeadingView.setGravity(Gravity.CENTER);
        root.addView(mHeadingView);

        mBodyView = new TextView(this);
        mBodyView.setTextColor(Color.BLACK);
        mBodyView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 18);
        mBodyView.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams msgLp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        msgLp.topMargin = dp(20);
        root.addView(mBodyView, msgLp);

        mSubView = new TextView(this);
        mSubView.setText("目标应用包名：" + mTargetPkg);
        mSubView.setTextColor(Color.DKGRAY);
        mSubView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        mSubView.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams subLp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        subLp.topMargin = dp(12);
        root.addView(mSubView, subLp);

        LinearLayout btnRow = new LinearLayout(this);
        btnRow.setOrientation(LinearLayout.HORIZONTAL);
        btnRow.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams rowLp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        rowLp.topMargin = dp(28);

        TextView btnPanel = makeBtn("打开控制面板", true);
        btnPanel.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                startActivity(new Intent(InstallPromptActivity.this, MiniPanelActivity.class));
            }
        });
        btnRow.addView(btnPanel);

        TextView btnRetry = makeBtn("重新检测", false);
        LinearLayout.LayoutParams retryLp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        retryLp.leftMargin = dp(16);
        btnRetry.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                KfbBridge.sendCmd("rescan_apks");
                mShowingInstalling = null;
                if (mHeadingView != null) {
                    mHeadingView.setText("正在重新检测安装包...");
                }
                if (mBodyView != null) {
                    mBodyView.setText("已触发后台重新扫描 veradroid-mini/apks 与 veradroid-mini-apks，请稍候...");
                }
                mHandler.removeCallbacks(mPollRunnable);
                mHandler.postDelayed(mPollRunnable, 1000L);
                updateState();
            }
        });
        btnRow.addView(btnRetry, retryLp);

        root.addView(btnRow, rowLp);
        setContentView(root);
        updateState();
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        mTargetPkg = resolveTargetPkg(intent);
        if (mSubView != null) {
            mSubView.setText("目标应用包名：" + mTargetPkg);
        }
        updateState();
    }

    @Override
    protected void onResume() {
        super.onResume();
        mHandler.removeCallbacks(mPollRunnable);
        if (!updateState()) {
            mHandler.postDelayed(mPollRunnable, POLL_INTERVAL_MS);
        }
    }

    @Override
    protected void onPause() {
        mHandler.removeCallbacks(mPollRunnable);
        super.onPause();
    }

    @Override
    protected void onDestroy() {
        mHandler.removeCallbacks(mPollRunnable);
        super.onDestroy();
    }

    private String resolveTargetPkg(Intent intent) {
        String pkg = intent != null ? intent.getStringExtra(EXTRA_PKG) : null;
        if (pkg == null || pkg.trim().isEmpty()) {
            pkg = KfbBridge.getSingleApp(KfbBridge.readSettings());
        }
        return pkg;
    }

    private boolean isInstallingInBackground() {
        return new File(INSTALLING_FLAG_PATH).exists()
                || new File(STAGING_APK_PATH).exists();
    }

    private boolean tryLaunchTarget() {
        try {
            Intent launch = getPackageManager().getLaunchIntentForPackage(mTargetPkg);
            if (launch != null) {
                launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK
                        | Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
                        | Intent.FLAG_ACTIVITY_NO_ANIMATION);
                startActivity(launch);
                overridePendingTransition(0, 0);
                finish();
                return true;
            }
        } catch (Exception ignored) {
        }
        return false;
    }

    private boolean updateState() {
        if (isFinishing()) return true;
        if (tryLaunchTarget()) {
            return true;
        }
        boolean installing = isInstallingInBackground();
        if (mShowingInstalling == null || mShowingInstalling.booleanValue() != installing) {
            mShowingInstalling = Boolean.valueOf(installing);
            if (installing) {
                mHeadingView.setText("正在安装微信读书...");
                mBodyView.setText("已检测到微信读书安装包，正在后台自动安装与编译优化（老机型首次约需 1–3 分钟）。安装完成后将自动进入阅读界面，请耐心等待，切勿断电或重启。");
            } else {
                mHeadingView.setText("未检测到微信读书安装包");
                mBodyView.setText("请通过 USB 将微信读书 APK 放入 Kindle 的 veradroid-mini/apks 或 veradroid-mini-apks 文件夹后点「重新检测」，或通过控制面板安装。");
            }
        }
        return false;
    }

    private TextView makeBtn(String label, boolean primary) {
        TextView tv = new TextView(this);
        tv.setText(label);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
        tv.setTypeface(Typeface.DEFAULT_BOLD);
        tv.setTextColor(primary ? Color.WHITE : Color.BLACK);
        tv.setPadding(dp(20), dp(12), dp(20), dp(12));
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(primary ? Color.BLACK : Color.WHITE);
        bg.setStroke(dp(2), Color.BLACK);
        bg.setCornerRadius(dp(4));
        tv.setBackground(bg);
        return tv;
    }

    private int dp(int v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }
}
