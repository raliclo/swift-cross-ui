package dev.swiftcrossui.testapp;

import android.content.Context;
import android.content.Intent;
import android.app.assist.AssistContent;
import android.os.Bundle;
import android.service.voice.VoiceInteractionService;
import android.service.voice.VoiceInteractionSession;
import android.service.voice.VoiceInteractionSessionService;
import android.speech.RecognitionService;
import android.util.Log;

// An assistant for P155's test, chosen with `settings put secure voice_interaction_service` by p155_android.zsh: Android asks
// the app in front for its content and hands it to this class, which logs it. Only in P155's APK.
// 供 P155 測試使用的助理，由 p155_android.zsh 以 `settings put secure voice_interaction_service` 選用:Android 向前景的 app 索取內容並交給這個類別，由它記錄下來。只在 P155 的 APK 裡。
public class TestAssistant extends VoiceInteractionService {
    public static class Sessions extends VoiceInteractionSessionService {
        @Override
        public VoiceInteractionSession onNewSession(Bundle args) {
            return new Session(this);
        }
    }

    static class Session extends VoiceInteractionSession {
        Session(Context context) {
            super(context);
        }

        @Override
        public void onHandleAssist(AssistState state) {
            AssistContent content = state.getAssistContent();
            if (content == null) {
                Log.i("P155-assistant", "no content from " + state.getActivityId());
                return;
            }
            Log.i("P155-assistant", "web " + content.getWebUri() + " | link "
                + (content.isAppProvidedIntent() ? content.getIntent().getDataString() : "none")
                + " | data " + content.getStructuredData());
        }
    }

    /** Required of an assistant, never used. / 助理必須有它，但從不使用。 */
    public static class Recognizer extends RecognitionService {
        @Override
        protected void onStartListening(Intent intent, Callback listener) {}

        @Override
        protected void onCancel(Callback listener) {}

        @Override
        protected void onStopListening(Callback listener) {}
    }
}
