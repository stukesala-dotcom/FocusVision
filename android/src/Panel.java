package app.focusvision.mobile;
import android.app.*;
import android.content.*;
import android.graphics.*;
import android.graphics.drawable.*;
import android.os.*;
import android.view.*;
import android.widget.*;
import java.text.SimpleDateFormat;
import java.util.*;
import java.util.concurrent.*;

public final class Panel extends Activity {
  static final int INK = 0xff112e33, SEA = 0xff075953, MINT = 0xffaff4d1, PAPER = 0xfff1f5f1,
                   MUTED = 0xff557072;
  final Handler h = new Handler(Looper.getMainLooper());
  final ExecutorService io = Executors.newSingleThreadExecutor();
  TextView state, detail, time, last, total, health, lastEvent;
  LinearLayout page;
  Button primary;
  boolean resumed, checking;
  int dp(int n) {
    return Math.round(n * getResources().getDisplayMetrics().density);
  }
  GradientDrawable bg(int color, int radius) {
    GradientDrawable b = new GradientDrawable();
    b.setColor(color);
    b.setCornerRadius(dp(radius));
    return b;
  }
  LinearLayout box(LinearLayout parent, int color, int pad, boolean row) {
    LinearLayout l = new LinearLayout(this);
    l.setOrientation(row ? 0 : 1);
    l.setGravity(Gravity.CENTER_VERTICAL);
    l.setBackground(bg(color, 22));
    l.setPadding(dp(pad), dp(pad), dp(pad), dp(pad));
    LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
    lp.topMargin = dp(12);
    parent.addView(l, lp);
    return l;
  }
  TextView text(LinearLayout p, String s, int size, int color, boolean bold) {
    TextView v = new TextView(this);
    v.setText(s);
    v.setTextSize(size);
    v.setTextColor(color);
    v.setLineSpacing(dp(2), 1);
    if (bold)
      v.setTypeface(Typeface.DEFAULT_BOLD);
    v.setPadding(0, dp(3), 0, dp(3));
    p.addView(v);
    return v;
  }
  Button button(LinearLayout p, String title, View.OnClickListener cb, boolean major) {
    Button b = new Button(this);
    b.setBackground(bg(major ? SEA : 0xffdfede7, 14));
    b.setTextColor(major ? Color.WHITE : SEA);
    b.setText(title);
    b.setAllCaps(false);
    b.setTextSize(16);
    b.setFilterTouchesWhenObscured(true);
    b.setOnClickListener(cb);
    LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, dp(50));
    lp.topMargin = dp(10);
    p.addView(b, lp);
    return b;
  }
  TextView stat(LinearLayout p, String name) {
    LinearLayout l = new LinearLayout(this);
    l.setOrientation(1);
    p.addView(l, new LinearLayout.LayoutParams(0, -2, 1));
    text(l, name, 13, MUTED, false);
    return text(l, "—", 19, INK, true);
  }
  SharedPreferences prefs() {
    return getSharedPreferences("metrics", 0);
  }
  @Override
  public void onCreate(Bundle saved) {
    super.onCreate(saved);
    getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
    getWindow().setStatusBarColor(PAPER);
    getWindow().setNavigationBarColor(PAPER);
    ScrollView scroll = new ScrollView(this);
    scroll.setBackgroundColor(PAPER);
    scroll.setFillViewport(true);
    scroll.setOnApplyWindowInsetsListener((v, i) -> {
      Insets a = i.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
      v.setPadding(a.left, a.top, a.right, a.bottom);
      return WindowInsets.CONSUMED;
    });
    page = new LinearLayout(this);
    page.setOrientation(1);
    page.setPadding(dp(20), dp(18), dp(20), dp(32));
    scroll.addView(page);
    LinearLayout top = box(page, Color.TRANSPARENT, 0, true);
    ImageView logo = new ImageView(this);
    logo.setImageResource(getApplicationInfo().icon);
    top.addView(logo, dp(34), dp(34));
    text(top, "  专注守护", 25, INK, true);
    LinearLayout hero = box(page, SEA, 22, false);
    state = text(hero, "正在检查", 17, MINT, true);
    time = text(hero, "--:--", 46, Color.WHITE, true);
    time.setTypeface(Typeface.MONOSPACE, 1);
    detail = text(hero, "距离下次审核  /  每 2 分钟", 14, 0xffdbf5ea, false);
    LinearLayout facts = box(page, Color.WHITE, 18, true);
    last = stat(facts, "上次成功");
    total = stat(facts, "今日成功次数");
    LinearLayout net = box(page, Color.WHITE, 18, false);
    health = text(net, "检查连接中…", 16, INK, true);
    lastEvent = text(net, "", 14, MUTED, false);
    controls(net);
    LinearLayout info = box(page, Color.TRANSPARENT, 3, false);
    text(info, "画面与隐私", 16, INK, true);
    text(info,
        "仅在亮屏解锁时，每 2 分钟将主屏截图缩小后发送到 "
        + "OpenAI。可见的消息和通知也会入图。请在查看敏感内容前关闭服务。截图不在本机保存。",
        14, MUTED, false);
    text(info, "连续两次判断同一张截图仍可能误判。系统保护的画面可能无法审核。", 13, MUTED, false);
    text(info, "FOCUS VISION    /    2.0", 11, MUTED, true);
    setContentView(scroll);
    getWindow().getInsetsController().setSystemBarsAppearance(24, 24);
  }
  void controls(LinearLayout net) {
    EditText key = new EditText(this);
    key.setHint("输入自己的 OpenAI API 密钥");
    key.setSingleLine(true);
    key.setInputType(129);
    key.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
    net.addView(key);
    text(net,
        "使用纯色图片验证。密钥经 Android Keystore "
        + "加密后存放在本机，不经过他人电脑。建议使用单独的受限密钥。",
        13, MUTED, false);
    button(net, "验证并保存", v -> {
      if (checking)
        return;
      String k = key.getText().toString().trim();
      key.setText("");
      checking = true;
      v.setEnabled(false);
      health.setText("正在验证…");
      io.execute(() -> {
        boolean ok = Bridge.verify(getApplicationContext(), k);
        h.post(() -> {
          checking = false;
          v.setEnabled(true);
          health.setText(ok ? "已验证，请开启送审" : "验证失败，检查密钥及网络");
        });
      });
    }, false);
    CheckBox lock = new CheckBox(this);
    lock.setText("双重命中后锁屏（默认仅提醒）");
    lock.setTextColor(INK);
    lock.setChecked(Bridge.prefs(this).getBoolean("lock", false));
    lock.setOnCheckedChangeListener(
        (v, on) -> Bridge.prefs(this).edit().putBoolean("lock", on).apply());
    net.addView(lock);
    text(net, "成人内容评分两次均达到 0.90 才触发。锁屏后可以正常解锁。", 13, MUTED, false);
    primary = button(page, "开始", v -> {
      SharedPreferences prefs = Bridge.prefs(this);
      if (prefs.getBoolean("allow", false)) {
        prefs.edit().putBoolean("allow", false).apply();
        return;
      }
      if (!prefs.contains("blob")) {
        health.setText("请先验证密钥");
        return;
      }
      new AlertDialog.Builder(this)
          .setTitle("开启全屏自动审核？")
          .setMessage("亮屏解锁后每 2 分钟截取整个主屏幕，发送到 "
                      + "OpenAI，包含聊天和通知。系统无障碍服务只用于截图和可选锁屏。开启后会持续运"
                      + "行，直到手动暂停。请确保有权提交可见内容。")
          .setNegativeButton("取消", null)
          .setPositiveButton("同意并开启",
              (d, i) -> {
                prefs.edit().putBoolean("allow", true).apply();
                if (!Watch.enabled)
                  settings();
              })
          .show();
    }, true);
    button(page, "管理系统无障碍授权", v -> settings(), false);
    button(page, "暂停并清除密钥", v -> {
      if (!checking) {
        Bridge.prefs(this).edit().clear().apply();
        lock.setChecked(false);
        check();
      }
    }, false);
  }
  void settings() {
    startActivity(new Intent(android.provider.Settings.ACTION_ACCESSIBILITY_SETTINGS));
  }
  void check() {
    health.setText(Bridge.prefs(this).contains("blob") ? "OpenAI · 密钥已保存" : "OpenAI · 未配置");
  }
  static String fmt(long t, String pattern) {
    return new SimpleDateFormat(pattern, Locale.CHINA).format(new Date(t));
  }
  Runnable timer = new Runnable() {
    public void run() {
      if (!resumed)
        return;
      boolean allow = Bridge.prefs(Panel.this).getBoolean("allow", false);
      boolean on = Watch.enabled && allow;
      long secs = Math.max(0, (Watch.due - SystemClock.elapsedRealtime() + 999) / 1000);
      state.setText(!on       ? "○  自动审核未启用"
              : Watch.failed  ? "●  等待重试"
              : Watch.sending ? "●  正在送审"
                              : "●  自动审核中");
      time.setText(on ? String.format(Locale.ROOT, "%02d:%02d", secs / 60, secs % 60) : "--:--");
      detail.setText(!on      ? "开启后，亮屏解锁时自动运行"
              : Watch.sending ? "正在等待审核结果"
              : Watch.failed  ? "距离下次重试"
                              : "距离下次审核  /  每 2 分钟");
      long t = prefs().getLong("last", 0);
      last.setText(t == 0 ? "暂无"
              : fmt(t, "yyyyMMdd").equals(fmt(System.currentTimeMillis(), "yyyyMMdd"))
              ? fmt(t, "HH:mm:ss")
              : fmt(t, "MM/dd HH:mm"));
      total.setText(String.valueOf(prefs().getInt(fmt(System.currentTimeMillis(), "yyyyMMdd"), 0)));
      lastEvent.setText(!allow ? "送审已关闭"
              : on             ? Watch.status
                               : "请在无障碍设置中选择「亮屏全屏审核 · OpenAI」。");
      primary.setText(allow ? "暂停自动审核" : "开启自动审核");
      h.postDelayed(this, 500);
    }
  };
  @Override
  protected void onResume() {
    super.onResume();
    resumed = true;
    timer.run();
    check();
  }
  @Override
  protected void onPause() {
    super.onPause();
    resumed = false;
    h.removeCallbacks(timer);
  }
  @Override
  protected void onDestroy() {
    io.shutdownNow();
    super.onDestroy();
  }
}
