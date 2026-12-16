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
  Button primary, change, permissions;
  LinearLayout hero, facts, form, actions;
  TextView steps;
  boolean editing;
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
    steps = text(page, "", 16, SEA, true);
    hero = box(page, SEA, 22, false);
    state = text(hero, "正在检查", 17, MINT, true);
    time = text(hero, "--:--", 46, Color.WHITE, true);
    time.setTypeface(Typeface.MONOSPACE, 1);
    detail = text(hero, "距离下次审核  /  每 2 分钟", 14, 0xffdbf5ea, false);
    facts = box(page, Color.WHITE, 18, true);
    last = stat(facts, "上次成功");
    total = stat(facts, "今日成功次数");
    LinearLayout net = box(page, Color.WHITE, 18, false);
    health = text(net, "检查连接中…", 16, INK, true);
    lastEvent = text(net, "", 14, MUTED, false);
    form = box(page, Color.WHITE, 18, false);
    controls(form);
    button(page, "使用帮助",
        v
        -> new AlertDialog.Builder(this)
            .setTitle("如何使用专注守护")
            .setMessage("1. 选择审核服务，粘贴自己的密钥并验证。\n\n2. "
                        + "点击开始守护，阅读画面说明。在系统无障碍设置中找到「亮屏全屏审核 · "
                        + "专注守护」并允许。\n\n3. "
                        + "返回首页查看倒计时。锁屏时自动暂停，解锁后继续。\n\n想换服务？暂停后点更"
                        + "换服务。")
            .setPositiveButton("知道了", null)
            .show(),
        false);
    button(page, "添加到手机桌面", v -> pinDesktop(), false);
    LinearLayout info = box(page, Color.TRANSPARENT, 3, false);
    text(info, "画面与隐私", 16, INK, true);
    text(info,
        "仅在亮屏解锁时，每 2 分钟将主屏截图缩小后发送到 "
            + "已验证的服务商。可见的消息和通知也会入图。请在查看敏感内容前关闭服务。截图不在本机保"
            + "存。",
        14, MUTED, false);
    text(info, "连续两次判断同一张截图仍可能误判。系统保护的画面可能无法审核。", 13, MUTED, false);
    text(info, "FOCUS VISION    /    2.1", 11, MUTED, true);
    setContentView(scroll);
    getWindow().getInsetsController().setSystemBarsAppearance(24, 24);
  }
  private void pinDesktop() {
    android.content.pm.ShortcutManager mgr =
        getSystemService(android.content.pm.ShortcutManager.class);
    if (!mgr.isRequestPinShortcutSupported()) {
      Toast.makeText(this, "请从应用列表长按图标添加到桌面", Toast.LENGTH_LONG).show();
      return;
    }
    android.content.pm.ShortcutInfo item =
        new android.content.pm.ShortcutInfo.Builder(this, "focus-dashboard")
            .setShortLabel(getApplicationInfo().loadLabel(getPackageManager()))
            .setIcon(
                android.graphics.drawable.Icon.createWithResource(this, getApplicationInfo().icon))
            .setIntent(new Intent(this, Panel.class).setAction(Intent.ACTION_VIEW))
            .build();
    mgr.requestPinShortcut(item, null);
  }
  void controls(LinearLayout net) {
    SharedPreferences cfg = Bridge.prefs(this);
    text(net, "连接审核服务", 20, INK, true);
    text(net, "默认使用 OpenAI。只需粘贴自己的密钥，用它向服务商发送审核请求。", 14, MUTED, false);
    button(net, "获取 OpenAI 密钥 ↗", v -> {
      try {
        startActivity(new Intent(
            Intent.ACTION_VIEW, android.net.Uri.parse("https://platform.openai.com/api-keys")));
      } catch (Exception e) {
        Toast.makeText(this, "请在浏览器打开 platform.openai.com/api-keys", Toast.LENGTH_LONG)
            .show();
      }
    }, false);
    CheckBox custom = new CheckBox(this);
    custom.setText("其他服务（高级设置）");
    custom.setTextColor(INK);
    net.addView(custom);
    EditText endpoint = new EditText(this), model = new EditText(this);
    endpoint.setHint("完整 HTTPS 地址，含 /chat/completions");
    model.setHint("支持图片的模型 ID");
    endpoint.setSingleLine(true);
    model.setSingleLine(true);
    endpoint.setText(cfg.getString("endpoint", ""));
    model.setText(cfg.getString("model", ""));
    net.addView(endpoint);
    net.addView(model);
    CheckBox lock = new CheckBox(this);
    EditText key = new EditText(this);
    key.setHint("此接口专用的 API 密钥");
    key.setSingleLine(true);
    key.setInputType(129);
    key.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
    net.addView(key);
    custom.setOnCheckedChangeListener((v, on) -> {
      key.setText("");
      endpoint.setVisibility(on ? View.VISIBLE : View.GONE);
      model.setVisibility(on ? View.VISIBLE : View.GONE);
    });
    custom.setChecked(!cfg.getString("endpoint", "").isEmpty());
    endpoint.setVisibility(custom.isChecked() ? View.VISIBLE : View.GONE);
    model.setVisibility(endpoint.getVisibility());
    endpoint.addTextChangedListener(new android.text.TextWatcher() {
      public void beforeTextChanged(CharSequence s, int a, int b, int c) {}
      public void onTextChanged(CharSequence s, int a, int b, int c) {
        key.setText("");
      }
      public void afterTextChanged(android.text.Editable e) {}
    });
    text(net,
        "默认 OpenAI Moderation。自定义接口使用图片 Chat "
            + "Completions，仅提醒，可能产生费用。更换前请暂停。",
        13, MUTED, false);
    text(net,
        "使用纯色图片验证。密钥经 Android Keystore "
            + "加密后存放在本机，不经过他人电脑。建议使用单独的受限密钥。",
        13, MUTED, false);
    button(net, "验证并继续", v -> {
      if (checking)
        return;
      if (cfg.getBoolean("allow", false)) {
        health.setText("请先暂停自动审核");
        return;
      }
      String url = custom.isChecked() ? endpoint.getText().toString().trim() : "";
      String id = custom.isChecked() ? model.getText().toString().trim() : "";
      if ((custom.isChecked() && url.isEmpty()) || !Bridge.valid(url, id)) {
        health.setText("请检查 HTTPS 地址和模型 ID");
        return;
      }
      String k = key.getText().toString().trim();
      key.setText("");
      checking = true;
      v.setEnabled(false);
      health.setText("正在验证…");
      io.execute(() -> {
        boolean ok = Bridge.verify(getApplicationContext(), k, url, id);
        h.post(() -> {
          checking = false;
          v.setEnabled(true);
          if (ok) {
            editing = false;
            lock.setChecked(false);
            lock.setEnabled(url.isEmpty());
          }
          health.setText(ok ? "已验证 · " + Bridge.target(this) : "验证失败，未变更原配置");
        });
      });
    }, true);
    actions = box(page, Color.WHITE, 16, false);
    text(actions, "画面与提醒", 17, INK, true);
    lock.setEnabled(cfg.getString("endpoint", "").isEmpty());
    lock.setText("双重命中后锁屏（默认仅提醒）");
    lock.setTextColor(INK);
    lock.setChecked(Bridge.prefs(this).getBoolean("lock", false));
    lock.setOnCheckedChangeListener(
        (v, on) -> Bridge.prefs(this).edit().putBoolean("lock", on).apply());
    actions.addView(lock);
    text(actions, "开始后每 2 分钟向已验证的服务发送全屏截图，包括聊天与通知。建议先使用默认提醒。",
        14, MUTED, false);
    primary = button(page, "开始", v -> {
      SharedPreferences prefs = Bridge.prefs(this);
      if (prefs.getBoolean("allow", false)) {
        prefs.edit().putBoolean("allow", false).apply();
        return;
      }
      if (checking)
        return;
      if (custom.isChecked() != !prefs.getString("endpoint", "").isEmpty()
          || (custom.isChecked()
              && (!endpoint.getText().toString().trim().equals(prefs.getString("endpoint", ""))
                  || !model.getText().toString().trim().equals(prefs.getString("model", ""))))) {
        health.setText("接口更改后请先验证并保存");
        return;
      }
      if (!prefs.contains("blob")) {
        health.setText("请先验证密钥");
        return;
      }
      new AlertDialog.Builder(this)
          .setTitle("开启全屏自动审核？")
          .setMessage("亮屏解锁后每 2 分钟截取整个主屏幕，发送到 " + Bridge.target(this)
              + "，包含聊天和通知。系统无障碍服务只用于截图和可选锁屏。开启后会持续运"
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
    permissions = button(page, "打开系统无障碍设置", v -> settings(), false);
    change = button(page, "更换服务", v -> {
      editing = !editing;
      if (!editing) {
        recreate();
      }
    }, false);
    button(net, "清除已保存的密钥", v -> {
      if (!checking) {
        Bridge.prefs(this).edit().clear().apply();
        lock.setChecked(false);
        editing = false;
        recreate();
      }
    }, false);
  }
  void settings() {
    startActivity(new Intent(android.provider.Settings.ACTION_ACCESSIBILITY_SETTINGS));
  }
  void check() {
    health.setText(Bridge.prefs(this).contains("blob") ? "已保存 · " + Bridge.target(this)
                                                       : "审核 API · 未配置");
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
      lastEvent.setText(!allow ? "未发送屏幕画面"
              : on             ? Watch.status
                               : "请在无障碍设置中选择「亮屏全屏审核 · 专注守护」。");
      boolean setup = !Bridge.prefs(Panel.this).contains("blob") || editing;
      steps.setText(setup ? "第 1 步  ·  连接服务"
              : !allow    ? "第 2 步  ·  确认画面授权"
              : !on       ? "第 3 步  ·  开启系统权限"
                          : "守护概览");
      form.setVisibility(setup ? View.VISIBLE : View.GONE);
      hero.setVisibility(on ? View.VISIBLE : View.GONE);
      facts.setVisibility(on ? View.VISIBLE : View.GONE);
      actions.setVisibility(!setup && !allow ? View.VISIBLE : View.GONE);
      primary.setVisibility(setup ? View.GONE : View.VISIBLE);
      permissions.setVisibility(allow && !on ? View.VISIBLE : View.GONE);
      change.setVisibility(
          !allow && Bridge.prefs(Panel.this).contains("blob") ? View.VISIBLE : View.GONE);
      change.setText(editing ? "取消更换" : "更换服务");
      primary.setText(allow ? "暂停守护" : "开始守护");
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
