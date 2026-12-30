package dev.swiftcrossui.testapp;

import android.accessibilityservice.AccessibilityService;
import android.util.Log;
import android.view.accessibility.AccessibilityEvent;

/**
 * A screen reader that only says where it is, for P161: Android has an accessibility focus only while a service explores
 * by touch, and the emulator images CI uses come without TalkBack. In P161's manifest alone (package_android.zsh); an
 * action file turns it on with `# accessibility-service: TestScreenReader`.
 *
 * 只說出自己位置的螢幕閱讀器，供 P161 使用：只有在某個服務以觸控探索時,Android 才有無障礙焦點，而 CI 所用的模擬器映像沒有 TalkBack。只存在於 P161 的 manifest(package_android.zsh);
 * 動作檔以 `# accessibility-service: TestScreenReader` 開啟它。
 */
public class TestScreenReader extends AccessibilityService {
    private static final String TAG = "TestScreenReader";

    @Override
    protected void onServiceConnected() {
        Log.i(TAG, "P161 service: connected");
    }

    @Override
    public void onAccessibilityEvent(AccessibilityEvent event) {
        if (event.getEventType() == AccessibilityEvent.TYPE_VIEW_ACCESSIBILITY_FOCUSED) {
            Log.i(TAG, "P161 service: moved to " + event.getContentDescription() + " " + event.getText());
        }
    }

    @Override
    public void onInterrupt() {}
}
