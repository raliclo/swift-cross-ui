package dev.swiftcrossui.androidbackend

import android.animation.Animator
import android.animation.ValueAnimator
import android.app.DatePickerDialog
import android.app.TimePickerDialog
import android.content.DialogInterface
import android.graphics.SurfaceTexture
import android.location.Location
import android.location.LocationListener
import android.view.DragEvent
import android.view.KeyEvent
import android.view.MenuItem
import android.view.MotionEvent
import android.view.TextureView
import android.view.View
import android.view.ViewTreeObserver
import android.view.WindowInsets
import android.widget.AdapterView
import android.widget.CompoundButton
import android.widget.DatePicker
import android.widget.PopupWindow
import android.widget.NumberPicker
import android.widget.RadioGroup
import android.widget.SearchView
import android.widget.TextView
import android.widget.TimePicker
import androidx.activity.result.ActivityResultCallback
import androidx.core.util.Consumer
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.LifecycleOwner
import com.google.android.material.slider.Slider

/**
 * One listener class for every Android callback interface; what happens is decided in Swift.
 *
 * Swift cannot implement a Java interface through JNI, which is why this backend had one small
 * Kotlin class per listener. This class implements all of them and turns each call into
 * [invoke]`(event, args)`: [event] is one of the constants below and [args] the callback's own
 * arguments, boxed. Swift's closure (`SwiftCallback.swift`) returns the callback's result, or null
 * for a callback that returns nothing; a Boolean callback treats null as false.
 *
 * Install it only for the interfaces Swift handles: an interface method that fires calls Swift.
 *
 * 一個類別實作 Android 的每一種回呼介面；要做什麼由 Swift 決定。Swift 無法經 JNI 實作 Java 介面，所以本 backend
 * 過去每種 listener 各有一個小 Kotlin 類別。這個類別實作全部介面，把每次呼叫變成 [invoke]`(event, args)`:[event]
 * 是下方的常數之一,[args] 是該回呼自己的參數(已裝箱)。Swift 的 closure(`SwiftCallback.swift`)回傳該回呼的結果，
 * 沒有回傳值的回呼則回傳 null;回傳 Boolean 的回呼把 null 視為 false。只為 Swift 要處理的介面安裝它：介面方法一旦觸發
 * 就會呼叫 Swift。
 */
class SwiftCallback(private val handle: SwiftObject) :
    View.OnClickListener,
    View.OnLongClickListener,
    View.OnContextClickListener,
    View.OnTouchListener,
    View.OnFocusChangeListener,
    View.OnKeyListener,
    View.OnUnhandledKeyEventListener,
    View.OnDragListener,
    View.OnScrollChangeListener,
    View.OnApplyWindowInsetsListener,
    CompoundButton.OnCheckedChangeListener,
    MenuItem.OnMenuItemClickListener,
    PopupWindow.OnDismissListener,
    AdapterView.OnItemSelectedListener,
    AdapterView.OnItemClickListener,
    DialogInterface.OnClickListener,
    DialogInterface.OnDismissListener,
    DialogInterface.OnCancelListener,
    TextView.OnEditorActionListener,
    RadioGroup.OnCheckedChangeListener,
    NumberPicker.OnValueChangeListener,
    DialogInterface.OnShowListener,
    Slider.OnChangeListener,
    Slider.OnSliderTouchListener,
    ActivityResultCallback<Any?>,
    LifecycleEventObserver,
    View.OnAttachStateChangeListener,
    ViewTreeObserver.OnGlobalFocusChangeListener,
    ViewTreeObserver.OnPreDrawListener,
    DefaultLifecycleObserver,
    Consumer<Any?>,
    Runnable,
    ValueAnimator.AnimatorUpdateListener,
    Animator.AnimatorListener,
    DatePickerDialog.OnDateSetListener,
    TimePickerDialog.OnTimeSetListener,
    SearchView.OnQueryTextListener,
    LocationListener,
    TextureView.SurfaceTextureListener {
    private val handlePointer: Long = handle.pointerValue

    fun invoke(event: Int, args: Array<Any?>): Any? = swiftInvoke(handlePointer, event, args)

    private fun invokeBoolean(event: Int, args: Array<Any?>) = invoke(event, args) as? Boolean ?: false

    override fun onClick(view: View) {
        invoke(CLICK, arrayOf<Any?>(view))
    }

    override fun onLongClick(view: View) = invokeBoolean(LONG_CLICK, arrayOf<Any?>(view))

    override fun onContextClick(view: View) = invokeBoolean(CONTEXT_CLICK, arrayOf<Any?>(view))

    override fun onTouch(view: View, event: MotionEvent) = invokeBoolean(TOUCH, arrayOf<Any?>(view, event))

    override fun onFocusChange(view: View, hasFocus: Boolean) {
        invoke(FOCUS_CHANGE, arrayOf<Any?>(view, hasFocus))
    }

    override fun onKey(view: View, keyCode: Int, event: KeyEvent) =
        invokeBoolean(KEY, arrayOf<Any?>(view, keyCode, event))

    override fun onUnhandledKeyEvent(view: View, event: KeyEvent) =
        invokeBoolean(UNHANDLED_KEY, arrayOf<Any?>(view, event))

    override fun onDrag(view: View, event: DragEvent) = invokeBoolean(DRAG, arrayOf<Any?>(view, event))

    override fun onCheckedChanged(buttonView: CompoundButton, isChecked: Boolean) {
        invoke(CHECKED_CHANGE, arrayOf<Any?>(buttonView, isChecked))
    }

    override fun onMenuItemClick(item: MenuItem) = invokeBoolean(MENU_ITEM_CLICK, arrayOf<Any?>(item))

    override fun onDismiss() {
        invoke(POPUP_DISMISS, arrayOf<Any?>())
    }

    override fun onItemSelected(parent: AdapterView<*>?, view: View?, position: Int, id: Long) {
        invoke(ITEM_SELECTED, arrayOf<Any?>(parent, view, position, id))
    }

    override fun onNothingSelected(parent: AdapterView<*>?) {
        invoke(NOTHING_SELECTED, arrayOf<Any?>(parent))
    }

    override fun onItemClick(parent: AdapterView<*>?, view: View?, position: Int, id: Long) {
        invoke(ITEM_CLICK, arrayOf<Any?>(parent, view, position, id))
    }

    override fun onClick(dialog: DialogInterface?, which: Int) {
        invoke(DIALOG_CLICK, arrayOf<Any?>(dialog, which))
    }

    override fun onDismiss(dialog: DialogInterface?) {
        invoke(DIALOG_DISMISS, arrayOf<Any?>(dialog))
    }

    override fun onCancel(dialog: DialogInterface?) {
        invoke(DIALOG_CANCEL, arrayOf<Any?>(dialog))
    }

    override fun onActivityResult(result: Any?) {
        invoke(ACTIVITY_RESULT, arrayOf<Any?>(result))
    }

    override fun onScrollChange(view: View, scrollX: Int, scrollY: Int, oldScrollX: Int, oldScrollY: Int) {
        invoke(SCROLL_CHANGE, arrayOf<Any?>(view, scrollX, scrollY, oldScrollX, oldScrollY))
    }

    override fun onStateChanged(source: LifecycleOwner, event: Lifecycle.Event) {
        invoke(LIFECYCLE_EVENT, arrayOf<Any?>(source, event))
    }

    override fun run() {
        invoke(RUN, arrayOf<Any?>())
    }

    override fun onEditorAction(view: TextView?, actionId: Int, event: KeyEvent?) =
        invokeBoolean(EDITOR_ACTION, arrayOf<Any?>(view, actionId, event))

    override fun onCheckedChanged(group: RadioGroup, checkedId: Int) {
        invoke(RADIO_CHECKED_CHANGE, arrayOf<Any?>(group, checkedId))
    }

    override fun onValueChange(picker: NumberPicker, oldVal: Int, newVal: Int) {
        invoke(NUMBER_VALUE_CHANGE, arrayOf<Any?>(picker, oldVal, newVal))
    }

    override fun onShow(dialog: DialogInterface?) {
        invoke(DIALOG_SHOW, arrayOf<Any?>(dialog))
    }

    override fun onValueChange(slider: Slider, value: Float, fromUser: Boolean) {
        invoke(SLIDER_VALUE_CHANGE, arrayOf<Any?>(slider, value, fromUser))
    }

    override fun onStartTrackingTouch(slider: Slider) {
        invoke(SLIDER_START_TOUCH, arrayOf<Any?>(slider))
    }

    override fun onStopTrackingTouch(slider: Slider) {
        invoke(SLIDER_STOP_TOUCH, arrayOf<Any?>(slider))
    }

    override fun onAnimationUpdate(animation: ValueAnimator) {
        invoke(ANIMATION_UPDATE, arrayOf<Any?>(animation))
    }

    override fun onAnimationStart(animation: Animator) {
        invoke(ANIMATION_START, arrayOf<Any?>(animation))
    }

    override fun onAnimationEnd(animation: Animator) {
        invoke(ANIMATION_END, arrayOf<Any?>(animation))
    }

    override fun onAnimationCancel(animation: Animator) {
        invoke(ANIMATION_CANCEL, arrayOf<Any?>(animation))
    }

    override fun onAnimationRepeat(animation: Animator) {
        invoke(ANIMATION_REPEAT, arrayOf<Any?>(animation))
    }

    override fun onDateSet(view: DatePicker?, year: Int, month: Int, dayOfMonth: Int) {
        invoke(DATE_SET, arrayOf<Any?>(view, year, month, dayOfMonth))
    }

    override fun onTimeSet(view: TimePicker?, hourOfDay: Int, minute: Int) {
        invoke(TIME_SET, arrayOf<Any?>(view, hourOfDay, minute))
    }

    override fun onViewAttachedToWindow(view: View) {
        invoke(VIEW_ATTACHED, arrayOf<Any?>(view))
    }

    override fun onViewDetachedFromWindow(view: View) {
        invoke(VIEW_DETACHED, arrayOf<Any?>(view))
    }

    override fun onGlobalFocusChanged(oldFocus: View?, newFocus: View?) {
        invoke(GLOBAL_FOCUS_CHANGE, arrayOf<Any?>(oldFocus, newFocus))
    }

    // DefaultLifecycleObserver: onCreate keeps its empty default, so adding the observer to a
    // started activity does not cross JNI for an event nothing asks for. With LifecycleEventObserver
    // also implemented, androidx calls both: these and onStateChanged (LIFECYCLE_EVENT).
    // DefaultLifecycleObserver:onCreate 保留空的預設實作，把 observer 加到已啟動的 activity 上時，不會為沒人要的事件跨 JNI。
    // 同時實作 LifecycleEventObserver 時,androidx 兩者都呼叫：這些與 onStateChanged(LIFECYCLE_EVENT)。
    override fun onStart(owner: LifecycleOwner) {
        invoke(LIFECYCLE_START, arrayOf<Any?>(owner))
    }

    override fun onResume(owner: LifecycleOwner) {
        invoke(LIFECYCLE_RESUME, arrayOf<Any?>(owner))
    }

    override fun onPause(owner: LifecycleOwner) {
        invoke(LIFECYCLE_PAUSE, arrayOf<Any?>(owner))
    }

    override fun onStop(owner: LifecycleOwner) {
        invoke(LIFECYCLE_STOP, arrayOf<Any?>(owner))
    }

    override fun onDestroy(owner: LifecycleOwner) {
        invoke(LIFECYCLE_DESTROY, arrayOf<Any?>(owner))
    }

    // androidx.core.util.Consumer: ComponentActivity.addOnNewIntentListener and
    // addOnConfigurationChangedListener. 用於 addOnNewIntentListener 與 addOnConfigurationChangedListener。
    override fun accept(value: Any?) {
        invoke(ACCEPT, arrayOf<Any?>(value))
    }

    override fun onQueryTextSubmit(query: String?) =
        invokeBoolean(QUERY_TEXT_SUBMIT, arrayOf<Any?>(query))

    override fun onQueryTextChange(newText: String?) =
        invokeBoolean(QUERY_TEXT_CHANGE, arrayOf<Any?>(newText))

    override fun onLocationChanged(location: Location) {
        invoke(LOCATION_CHANGED, arrayOf<Any?>(location))
    }

    override fun onProviderEnabled(provider: String) {
        invoke(LOCATION_PROVIDER_ENABLED, arrayOf<Any?>(provider))
    }

    override fun onProviderDisabled(provider: String) {
        invoke(LOCATION_PROVIDER_DISABLED, arrayOf<Any?>(provider))
    }

    // Swift returns null to have the view apply the insets as it would without a listener.
    // Swift 回傳 null 時,view 以沒有 listener 時的方式套用 insets。
    override fun onApplyWindowInsets(view: View, insets: WindowInsets): WindowInsets =
        invoke(APPLY_WINDOW_INSETS, arrayOf<Any?>(view, insets)) as? WindowInsets
            ?: view.onApplyWindowInsets(insets)

    // A camera preview's TextureView (AndroidBackend+Camera.swift). True: the view releases the texture.
    // 相機預覽的 TextureView(AndroidBackend+Camera.swift)。回傳 true 表示由 view 釋放 texture。
    override fun onSurfaceTextureAvailable(surface: SurfaceTexture, width: Int, height: Int) {
        invoke(SURFACE_TEXTURE_AVAILABLE, arrayOf<Any?>(surface, width, height))
    }

    override fun onSurfaceTextureSizeChanged(surface: SurfaceTexture, width: Int, height: Int) {
        invoke(SURFACE_TEXTURE_SIZE_CHANGED, arrayOf<Any?>(surface, width, height))
    }

    override fun onSurfaceTextureDestroyed(surface: SurfaceTexture): Boolean {
        invoke(SURFACE_TEXTURE_DESTROYED, arrayOf<Any?>(surface))
        return true
    }

    override fun onSurfaceTextureUpdated(surface: SurfaceTexture) {
        invoke(SURFACE_TEXTURE_UPDATED, arrayOf<Any?>())
    }

    // Without an answer the frame is drawn: false would cancel it.
    // 沒有答案時照常繪製這一幀：false 會取消它。
    override fun onPreDraw(): Boolean = invoke(PRE_DRAW, arrayOf<Any?>()) as? Boolean ?: true

    // Implemented in SwiftCallback.swift. 實作於 SwiftCallback.swift。
    private external fun swiftInvoke(handle: Long, event: Int, args: Array<Any?>): Any?

    /** Event ids; `SwiftCallback.Event` in SwiftCallback.swift mirrors them. 事件編號;SwiftCallback.swift 的 `SwiftCallback.Event` 與之對應。 */
    companion object {
        const val CLICK = 1
        const val LONG_CLICK = 2
        const val CONTEXT_CLICK = 3
        const val TOUCH = 4
        const val FOCUS_CHANGE = 5
        const val KEY = 6
        const val UNHANDLED_KEY = 7
        const val DRAG = 8
        const val CHECKED_CHANGE = 9
        const val MENU_ITEM_CLICK = 10
        const val POPUP_DISMISS = 11
        const val ITEM_SELECTED = 12
        const val NOTHING_SELECTED = 13
        const val ITEM_CLICK = 14
        const val DIALOG_CLICK = 15
        const val DIALOG_DISMISS = 16
        const val DIALOG_CANCEL = 17
        const val ACTIVITY_RESULT = 18
        const val RUN = 19
        const val EDITOR_ACTION = 20
        const val RADIO_CHECKED_CHANGE = 21
        const val NUMBER_VALUE_CHANGE = 22
        const val DIALOG_SHOW = 23
        const val SLIDER_VALUE_CHANGE = 24
        const val SLIDER_START_TOUCH = 25
        const val SLIDER_STOP_TOUCH = 26
        const val SCROLL_CHANGE = 27
        const val LIFECYCLE_EVENT = 28
        const val ANIMATION_UPDATE = 29
        const val ANIMATION_START = 30
        const val ANIMATION_END = 31
        const val ANIMATION_CANCEL = 32
        const val ANIMATION_REPEAT = 33
        const val DATE_SET = 34
        const val TIME_SET = 35
        const val VIEW_ATTACHED = 36
        const val VIEW_DETACHED = 37
        const val GLOBAL_FOCUS_CHANGE = 38
        const val LIFECYCLE_START = 39
        const val LIFECYCLE_RESUME = 40
        const val LIFECYCLE_PAUSE = 41
        const val LIFECYCLE_STOP = 42
        const val LIFECYCLE_DESTROY = 43
        const val ACCEPT = 44
        const val QUERY_TEXT_SUBMIT = 45
        const val QUERY_TEXT_CHANGE = 46
        const val LOCATION_CHANGED = 47
        const val LOCATION_PROVIDER_ENABLED = 48
        const val LOCATION_PROVIDER_DISABLED = 49
        // Sent by SwiftBiometricCallback. 由 SwiftBiometricCallback 送出。
        const val AUTHENTICATION_SUCCEEDED = 50
        const val AUTHENTICATION_ERROR = 51
        const val AUTHENTICATION_FAILED = 52
        const val APPLY_WINDOW_INSETS = 53
        const val SURFACE_TEXTURE_AVAILABLE = 54
        const val SURFACE_TEXTURE_SIZE_CHANGED = 55
        const val SURFACE_TEXTURE_DESTROYED = 56
        const val SURFACE_TEXTURE_UPDATED = 57
        const val PRE_DRAW = 58
        const val ACCESSIBILITY_ACTION = 59
        // Sent by CustomWebView for a WebPage. 由 CustomWebView 為 WebPage 送出。
        const val WEB_PAGE = 60
    }
}
