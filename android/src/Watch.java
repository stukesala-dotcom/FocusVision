package app.focusvision.mobile;
import android.accessibilityservice.AccessibilityService;
import android.app.KeyguardManager;
import android.content.*;
import android.graphics.*;
import android.hardware.HardwareBuffer;
import android.os.*;
import android.view.*;
import android.view.accessibility.AccessibilityEvent;
import android.widget.TextView;
import java.io.*;
import java.util.concurrent.*;

public final class Watch extends AccessibilityService {
  static volatile boolean enabled, failed, sending;
  static volatile long due;
  static volatile String status = "";
  private final Handler ui = new Handler(Looper.getMainLooper());
  private final ExecutorService io = Executors.newSingleThreadExecutor();
  private volatile Bridge current;
  private long next;
  private int count;
  private TextView chip;
  private boolean registered;
  private final BroadcastReceiver changes = new BroadcastReceiver() {
    public void onReceive(Context c, Intent i) {
      refresh();
    }
  };
  private boolean ready() {
    return enabled && Bridge.prefs(Watch.this).getBoolean("allow", false)
        && getSystemService(PowerManager.class).isInteractive()
        && !getSystemService(KeyguardManager.class).isDeviceLocked()
        && getSystemService(android.hardware.display.DisplayManager.class).getDisplay(0).getState()
        == Display.STATE_ON;
  }
  @Override
  protected void onServiceConnected() {
    if (registered)
      return;
    chip = new TextView(this);
    chip.setTextColor(Color.WHITE);
    chip.setTextSize(10);
    chip.setPadding(9, 3, 9, 3);
    WindowManager.LayoutParams lp = new WindowManager.LayoutParams(-2, -2,
        WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
            | WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE,
        PixelFormat.TRANSLUCENT);
    lp.gravity = Gravity.TOP | Gravity.END;
    getSystemService(WindowManager.class).addView(chip, lp);
    IntentFilter f = new IntentFilter(Intent.ACTION_SCREEN_OFF);
    f.addAction(Intent.ACTION_SCREEN_ON);
    f.addAction(Intent.ACTION_USER_PRESENT);
    registerReceiver(changes, f, RECEIVER_NOT_EXPORTED);
    registered = true;
    enabled = true;
    refresh();
  }
  private void report(String s, boolean bad) {
    status = s;
    failed = bad;
    sending = current != null;
    if (chip != null) {
      chip.setText(bad ? "审核待重试" : "全屏审核");
      chip.setBackgroundColor(bad ? 0xcc943821 : 0xbb075647);
    }
  }
  private void refresh() {
    ui.removeCallbacks(loop);
    if (!enabled)
      return;
    if (!ready()) {
      chip.setVisibility(View.GONE);
      if (current != null) {
        current.cancel();
        current = null;
        sending = false;
      }
      status = "锁屏或息屏暂停，解锁自动恢复";
    } else {
      chip.setVisibility(View.VISIBLE);
      if (current == null && SystemClock.elapsedRealtime() >= next)
        sample();
      else if (chip.getText().length() == 0 || status.startsWith("锁屏"))
        report("等待下次送审", false);
    }
    if (getSystemService(PowerManager.class).isInteractive())
      ui.postDelayed(loop, 2000);
  }
  private final Runnable loop = this::refresh;
  private void finish(Bridge b, String msg, boolean ok) {
    if (current != b)
      return;
    current = null;
    if (ok) {
      count++;
      long now = System.currentTimeMillis();
      String day = Panel.fmt(now, "yyyyMMdd");
      SharedPreferences m = getSharedPreferences("metrics", 0);
      int n = m.getInt(day, 0);
      m.edit().clear().putInt(day, n + 1).putLong("last", now).apply();
    } else
      next = SystemClock.elapsedRealtime() + 30000;
    due = next;
    report(msg, !ok);
  }
  private void sample() {
    Bridge b = new Bridge();
    current = b;
    next = SystemClock.elapsedRealtime() + 120000;
    due = next;
    report("已启用 · 送审中", false);
    ui.postDelayed(() -> {
      if (current == b) {
        b.cancel();
        finish(b, "超时，自动重试", false);
      }
    }, 85000);
    try {
      takeScreenshot(Display.DEFAULT_DISPLAY, getMainExecutor(), new TakeScreenshotCallback() {
        public void onFailure(int code) {
          finish(b, "无法截图 · " + code, false);
        }
        public void onSuccess(ScreenshotResult result) {
          try (HardwareBuffer buffer = result.getHardwareBuffer()) {
            if (current != b || !ready()) {
              finish(b, "已暂停", false);
              return;
            }
            Bitmap raw = Bitmap.wrapHardwareBuffer(buffer, result.getColorSpace());
            if (raw == null)
              throw new IllegalStateException();
            io.execute(() -> {
              try {
                double k = Math.min(1d, 512d / Math.max(raw.getWidth(), raw.getHeight()));
                Bitmap small =
                    Bitmap.createScaledBitmap(raw, Math.max(1, (int) (raw.getWidth() * k)),
                        Math.max(1, (int) (raw.getHeight() * k)), true);
                Bitmap image = small.copy(Bitmap.Config.ARGB_8888, false);
                if (small != raw)
                  small.recycle();
                Bridge.Preview shot = Bridge.encode(image);
                try {
                  if (current != b || !ready())
                    return;
                  Bridge.Result answer = b.submit(getApplicationContext(), shot);
                  ui.post(() -> {
                    if (current != b || !ready())
                      return;
                    finish(b, answer.text, answer.ok);
                    if (answer.block) {
                      android.widget.Toast
                          .makeText(Watch.this, answer.text, android.widget.Toast.LENGTH_LONG)
                          .show();
                      if (Bridge.prefs(Watch.this).getString("endpoint", "").isEmpty()
                          && Bridge.prefs(Watch.this).getBoolean("lock", false))
                        performGlobalAction(GLOBAL_ACTION_LOCK_SCREEN);
                    }
                  });
                } finally {
                  shot.bitmap.recycle();
                  java.util.Arrays.fill(shot.jpeg, (byte) 0);
                }
              } catch (Exception | OutOfMemoryError e) {
                ui.post(() -> finish(b, "处理失败，自动重试", false));
              } finally {
                raw.recycle();
              }
            });
          } catch (Exception e) {
            finish(b, "读取失败，自动重试", false);
          }
        }
      });
    } catch (Exception e) {
      finish(b, "检查系统截图授权", false);
    }
  }
  @Override
  protected void dump(FileDescriptor fd, PrintWriter out, String[] args) {
    out.println("enabled=" + enabled + " ready=" + ready() + " completed=" + count
        + " next=" + (next - SystemClock.elapsedRealtime()) + " state=" + status);
  }
  @Override
  public void onAccessibilityEvent(AccessibilityEvent e) {}
  @Override
  public void onInterrupt() {}
  @Override
  public void onDestroy() {
    enabled = false;
    ui.removeCallbacksAndMessages(null);
    if (current != null)
      current.cancel();
    current = null;
    sending = false;
    if (registered)
      unregisterReceiver(changes);
    if (chip != null)
      getSystemService(WindowManager.class).removeView(chip);
    io.shutdownNow();
    super.onDestroy();
  }
}
