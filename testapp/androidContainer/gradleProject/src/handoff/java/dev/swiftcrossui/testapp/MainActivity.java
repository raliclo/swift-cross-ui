package dev.swiftcrossui.testapp;

import android.os.Bundle;

import dev.swiftcrossui.androidbackend.ScuiHandoffActivity;

// MainActivity of an app that uses .userActivity (P155): as src/main/java's, but Android can ask this class what the user
// is doing. package_android.zsh takes it instead of that one with -PscuiHandoff=true, which also compiles against API 37.
// 使用 .userActivity 之 app(P155)的 MainActivity:與 src/main/java 的相同，但 Android 可以向這個類別詢問使用者正在做什麼。package_android.zsh 以
// -PscuiHandoff=true 用它取代那一個，並以 API 37 編譯。
public class MainActivity extends ScuiHandoffActivity {
    private native void setup();

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        System.loadLibrary("shim");

        setup();
    }
}
