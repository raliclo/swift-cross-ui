import AndroidKit
import SwiftJava

@JavaClass("androidx.fragment.app.FragmentManager")
class AndroidxFragmentManager: JavaObject {}

@JavaClass(
    "androidx.fragment.app.FragmentActivity",
    extends: AndroidKit.Activity.self
)
open class FragmentActivity: AndroidKit.Activity {
    @JavaMethod
    func getSupportFragmentManager() -> AndroidxFragmentManager?
}

@JavaClass(
    "androidx.fragment.app.Fragment",
    implements: AndroidKit.ComponentCallbacks.self,
    AndroidKit.View.OnCreateContextMenuListener.self
)
open class AndroidxFragment: JavaObject {
    /// `Fragment(int contentLayoutId)`: a fragment whose `onCreateView` inflates that layout. P134 makes
    /// one from `android.R.layout.simple_list_item_1` to put a real fragment view on screen from Swift.
    /// `Fragment(int contentLayoutId)`:`onCreateView` 會 inflate 該 layout 的 fragment。P134 以
    /// `android.R.layout.simple_list_item_1` 建立一個，從 Swift 把真正的 fragment view 放上畫面。
    @JavaMethod
    @_nonoverride public convenience init(_ contentLayoutId: Int32, environment: JNIEnvironment? = nil)

    @JavaMethod
    open func getView() -> AndroidKit.View?
}
