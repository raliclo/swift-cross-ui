package dev.swiftcrossui.androidbackend

import android.hardware.biometrics.BiometricPrompt

/**
 * `BiometricPrompt.AuthenticationCallback` is an abstract class, not an interface, so
 * [SwiftCallback] cannot be one; this hands its calls to a [SwiftCallback] and decides nothing.
 * The Swift side is AndroidBackend+Authentication.swift.
 *
 * `BiometricPrompt.AuthenticationCallback` 是抽象類別而不是介面，所以 [SwiftCallback] 無法兼任；這裡把它的呼叫交給
 * [SwiftCallback],自己不做任何決定。Swift 側在 AndroidBackend+Authentication.swift。
 */
class SwiftBiometricCallback(private val callback: SwiftCallback) :
    BiometricPrompt.AuthenticationCallback() {
    override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
        callback.invoke(
            SwiftCallback.AUTHENTICATION_SUCCEEDED, arrayOf<Any?>(result.authenticationType)
        )
    }

    override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
        callback.invoke(
            SwiftCallback.AUTHENTICATION_ERROR, arrayOf<Any?>(errorCode, errString?.toString() ?: "")
        )
    }

    override fun onAuthenticationFailed() {
        callback.invoke(SwiftCallback.AUTHENTICATION_FAILED, arrayOf<Any?>())
    }
}
