// A virtual camera for P152 and P153 on Windows (CI only): MFCreateVirtualCamera, build 22000 and later.
//
// One file, two programs. As a DLL it is the media source that Windows' camera service (Frame Server) loads;
// with /DHOST it is the program that makes the camera, says "ready", and removes it when its input ends.
// The picture is 1280x720 NV12, as webcams send, so the app's conversion to RGB is tested too:
//   red    | green      with a block in the middle that is white for half a second and black for the next
//   -------+-------
//   blue   | yellow
// HKLM\Software\SCUI-P152, value Pattern: "right" as above, "wrong" the same turned by 180 degrees, which no
// mirroring makes right, or "black". It is read again for every frame.
// The class has to be registered in HKLM, and the DLL be where the Local Service account can read it.
//
// P152 與 P153 在 Windows 上使用的虛擬相機(僅供 CI):MFCreateVirtualCamera,組建 22000 以上。一個檔案、兩個程式：作為 DLL 時是 Windows 相機服務(Frame Server)
// 載入的 media source;加上 /DHOST 則是建立相機、印出「ready」、並在輸入結束時移除它的程式。畫面是 1280x720 的 NV12,與網路攝影機送出的相同，所以也測到
// app 轉成 RGB 的部分：左上紅、右上綠、左下藍、右下黃，中央方塊每半秒在白與黑之間切換。登錄值 Pattern:「right」如上，「wrong」為旋轉 180 度(任何鏡像都無法讓它變對),
// 「black」為全黑；每一幀都重新讀取。類別必須註冊在 HKLM,DLL 必須放在 Local Service 帳號讀得到的位置。

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <objbase.h>
#include <cguid.h> // before ks.h names GUID_NULL again / 在 ks.h 重新命名 GUID_NULL 之前
#include <initguid.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfvirtualcamera.h>
#include <ks.h>
#include <ksmedia.h>
#include <ksproxy.h>
#include <stdio.h>
#include <string.h>
#include <wrl.h>

using namespace Microsoft::WRL;
typedef LONG NTSTATUS; // winternl.h's, which IKsControl returns / winternl.h 的型別,IKsControl 以它回傳

// {5C1B0152-7A0E-4C1B-9B1E-0152C0A3E5A1}
static const CLSID cameraClass = {0x5C1B0152, 0x7A0E, 0x4C1B, {0x9B, 0x1E, 0x01, 0x52, 0xC0, 0xA3, 0xE5, 0xA1}};
#define CAMERA_CLASS L"{5C1B0152-7A0E-4C1B-9B1E-0152C0A3E5A1}"

#ifdef HOST

static int fail(const char *what, HRESULT result) {
    printf("failed: %s 0x%08lX\n", what, (unsigned long)result);
    fflush(stdout);
    return 1;
}

int main() {
    HRESULT result = CoInitializeEx(NULL, COINIT_MULTITHREADED);
    if (SUCCEEDED(result)) result = MFStartup(MF_VERSION, MFSTARTUP_LITE);
    if (FAILED(result)) return fail("MFStartup", result);
    // Looked up: the export is missing before build 22000. / 以查找取得：組建 22000 之前沒有這個匯出。
    typedef HRESULT(WINAPI * Create)(MFVirtualCameraType, MFVirtualCameraLifetime, MFVirtualCameraAccess,
                                     LPCWSTR, LPCWSTR, const GUID *, ULONG, IMFVirtualCamera **);
    HMODULE library = LoadLibraryW(L"mfsensorgroup.dll");
    Create create = library ? (Create)GetProcAddress(library, "MFCreateVirtualCamera") : NULL;
    if (create == NULL) return fail("no MFCreateVirtualCamera", HRESULT_FROM_WIN32(GetLastError()));
    ComPtr<IMFVirtualCamera> camera;
    result = create(MFVirtualCameraType_SoftwareCameraSource, MFVirtualCameraLifetime_Session,
                    MFVirtualCameraAccess_CurrentUser, L"P152 pattern", CAMERA_CLASS, NULL, 0, &camera);
    if (FAILED(result)) return fail("MFCreateVirtualCamera", result);
    result = camera->Start(NULL);
    if (FAILED(result)) return fail("IMFVirtualCamera.Start", result);
    printf("ready\n");
    fflush(stdout);
    while (getchar() != EOF) {
    }
    result = camera->Remove();
    printf("removed 0x%08lX\n", (unsigned long)result);
    return 0;
}

#else

static const UINT32 width = 1280, height = 720;

struct Colour {
    BYTE y, u, v; // BT.709, 16-235
};
// RGB (230,20,20) (20,200,20) (20,20,230) (230,220,20), black and white.
static const Colour red = {72, 107, 220}, green = {144, 67, 56}, blue = {46, 220, 120},
                    yellow = {194, 39, 140}, black = {16, 128, 128}, white = {235, 128, 128};

static int pattern() { // 0 right, 1 wrong, 2 black
    wchar_t text[16] = L"";
    DWORD size = sizeof text;
    RegGetValueW(HKEY_LOCAL_MACHINE, L"Software\\SCUI-P152", L"Pattern", RRF_RT_REG_SZ | RRF_SUBKEY_WOW6464KEY,
                 NULL, text, &size);
    return wcscmp(text, L"wrong") == 0 ? 1 : wcscmp(text, L"black") == 0 ? 2 : 0;
}

static Colour colour(int kind, UINT32 x, UINT32 y, bool lit) {
    if (kind == 2) return black;
    if (kind == 1) {
        x = width - 1 - x;
        y = height - 1 - y;
    }
    if (x >= width * 3 / 8 && x < width * 5 / 8 && y >= height * 3 / 8 && y < height * 5 / 8) {
        return lit ? white : black;
    }
    return y < height / 2 ? (x < width / 2 ? red : green) : (x < width / 2 ? blue : yellow);
}

static HRESULT draw(IMFSample *sample) {
    ComPtr<IMFMediaBuffer> buffer;
    ComPtr<IMF2DBuffer2> surface;
    HRESULT result = sample->GetBufferByIndex(0, &buffer);
    if (SUCCEEDED(result)) result = buffer.As(&surface);
    BYTE *top = NULL, *start = NULL;
    LONG pitch = 0;
    DWORD length = 0;
    if (SUCCEEDED(result)) {
        result = surface->Lock2DSize(MF2DBuffer_LockFlags_Write, &top, &pitch, &start, &length);
    }
    if (FAILED(result)) return result;
    int kind = pattern();
    bool lit = (GetTickCount64() / 500) % 2 == 0;
    for (UINT32 y = 0; y < height; y++) {
        for (UINT32 x = 0; x < width; x++) top[y * pitch + x] = colour(kind, x, y, lit).y;
    }
    BYTE *chroma = top + height * pitch;
    for (UINT32 y = 0; y < height / 2; y++) {
        for (UINT32 x = 0; x < width; x += 2) {
            Colour value = colour(kind, x, y * 2, lit);
            chroma[y * pitch + x] = value.u;
            chroma[y * pitch + x + 1] = value.v;
        }
    }
    surface->Unlock2D();
    DWORD whole = 0;
    if (SUCCEEDED(surface->GetContiguousLength(&whole))) buffer->SetCurrentLength(whole);
    return S_OK;
}

class Stream : public RuntimeClass<RuntimeClassFlags<ClassicCom>,
                                   ChainInterfaces<IMFMediaStream2, IMFMediaStream, IMFMediaEventGenerator>,
                                   IKsControl> {
  public:
    ComPtr<IMFAttributes> attributes;
    ComPtr<IMFStreamDescriptor> descriptor;
    ComPtr<IMFVideoSampleAllocator> allocator;
    MF_STREAM_STATE state = MF_STREAM_STATE_STOPPED;

    HRESULT initialize(IMFMediaSource *owner) {
        source = owner; // not retained: the source has the stream / 不保留:source 持有 stream
        HRESULT result = MFCreateEventQueue(&queue);
        if (SUCCEEDED(result)) result = MFCreateAttributes(&attributes, 4);
        if (FAILED(result)) return result;
        attributes->SetGUID(MF_DEVICESTREAM_STREAM_CATEGORY, PINNAME_VIDEO_CAPTURE);
        attributes->SetUINT32(MF_DEVICESTREAM_STREAM_ID, 0);
        attributes->SetUINT32(MF_DEVICESTREAM_FRAMESERVER_SHARED, 1);
        attributes->SetUINT32(MF_DEVICESTREAM_ATTRIBUTE_FRAMESOURCE_TYPES, MFFrameSourceTypes_Color);
        ComPtr<IMFMediaType> type;
        result = MFCreateMediaType(&type);
        if (FAILED(result)) return result;
        type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
        type->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_NV12);
        type->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
        type->SetUINT32(MF_MT_ALL_SAMPLES_INDEPENDENT, TRUE);
        type->SetUINT32(MF_MT_DEFAULT_STRIDE, width);
        type->SetUINT32(MF_MT_AVG_BITRATE, width * height * 12 * 30);
        type->SetUINT32(MF_MT_YUV_MATRIX, MFVideoTransferMatrix_BT709);
        type->SetUINT32(MF_MT_VIDEO_NOMINAL_RANGE, MFNominalRange_16_235);
        MFSetAttributeSize(type.Get(), MF_MT_FRAME_SIZE, width, height);
        MFSetAttributeRatio(type.Get(), MF_MT_FRAME_RATE, 30, 1);
        MFSetAttributeRatio(type.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
        result = MFCreateStreamDescriptor(0, 1, type.GetAddressOf(), &descriptor);
        ComPtr<IMFMediaTypeHandler> handler;
        if (SUCCEEDED(result)) result = descriptor->GetMediaTypeHandler(&handler);
        if (SUCCEEDED(result)) result = handler->SetCurrentMediaType(type.Get());
        return result;
    }

    HRESULT start(IMFMediaType *type) {
        if (!queue || !allocator) return MF_E_SHUTDOWN;
        ComPtr<IMFMediaTypeHandler> handler;
        ComPtr<IMFMediaType> current = type;
        if (!current) {
            descriptor->GetMediaTypeHandler(&handler);
            handler->GetCurrentMediaType(&current);
        }
        HRESULT result = allocator->InitializeSampleAllocator(10, current.Get());
        if (SUCCEEDED(result)) result = queue->QueueEventParamVar(MEStreamStarted, GUID_NULL, S_OK, NULL);
        if (SUCCEEDED(result)) state = MF_STREAM_STATE_RUNNING;
        return result;
    }

    HRESULT stop() {
        if (!queue) return MF_E_SHUTDOWN;
        if (allocator) allocator->UninitializeSampleAllocator();
        state = MF_STREAM_STATE_STOPPED;
        return queue->QueueEventParamVar(MEStreamStopped, GUID_NULL, S_OK, NULL);
    }

    void shutdown() {
        if (queue) queue->Shutdown();
        queue.Reset();
        source = NULL;
    }

    // IMFMediaEventGenerator
    STDMETHODIMP BeginGetEvent(IMFAsyncCallback *callback, IUnknown *context) override {
        ComPtr<IMFMediaEventQueue> events = queue;
        return events ? events->BeginGetEvent(callback, context) : MF_E_SHUTDOWN;
    }
    STDMETHODIMP EndGetEvent(IMFAsyncResult *asyncResult, IMFMediaEvent **event) override {
        ComPtr<IMFMediaEventQueue> events = queue;
        return events ? events->EndGetEvent(asyncResult, event) : MF_E_SHUTDOWN;
    }
    STDMETHODIMP GetEvent(DWORD flags, IMFMediaEvent **event) override {
        ComPtr<IMFMediaEventQueue> events = queue;
        return events ? events->GetEvent(flags, event) : MF_E_SHUTDOWN;
    }
    STDMETHODIMP QueueEvent(MediaEventType type, REFGUID extended, HRESULT status, const PROPVARIANT *value) override {
        ComPtr<IMFMediaEventQueue> events = queue;
        return events ? events->QueueEventParamVar(type, extended, status, value) : MF_E_SHUTDOWN;
    }

    // IMFMediaStream
    STDMETHODIMP GetMediaSource(IMFMediaSource **out) override {
        if (source == NULL) return MF_E_SHUTDOWN;
        source->AddRef();
        *out = source;
        return S_OK;
    }
    STDMETHODIMP GetStreamDescriptor(IMFStreamDescriptor **out) override { return descriptor.CopyTo(out); }
    STDMETHODIMP RequestSample(IUnknown *token) override {
        ComPtr<IMFMediaEventQueue> events = queue;
        if (!events || !allocator) return MF_E_SHUTDOWN;
        ComPtr<IMFSample> sample;
        HRESULT result = allocator->AllocateSample(&sample);
        if (SUCCEEDED(result)) result = draw(sample.Get());
        if (FAILED(result)) return result;
        sample->SetSampleTime(MFGetSystemTime());
        sample->SetSampleDuration(333333);
        if (token != NULL) sample->SetUnknown(MFSampleExtension_Token, token);
        return events->QueueEventParamUnk(MEMediaSample, GUID_NULL, S_OK, sample.Get());
    }

    // IMFMediaStream2
    STDMETHODIMP SetStreamState(MF_STREAM_STATE value) override {
        if (value == state) return S_OK;
        switch (value) {
        case MF_STREAM_STATE_RUNNING: return start(NULL);
        case MF_STREAM_STATE_STOPPED: return stop();
        default: state = value; return S_OK;
        }
    }
    STDMETHODIMP GetStreamState(MF_STREAM_STATE *value) override {
        *value = state;
        return S_OK;
    }

    // IKsControl: no camera controls. / 沒有相機控制項。
    STDMETHODIMP_(NTSTATUS) KsProperty(PKSPROPERTY, ULONG, LPVOID, ULONG, ULONG *) override { return HRESULT_FROM_WIN32(ERROR_SET_NOT_FOUND); }
    STDMETHODIMP_(NTSTATUS) KsMethod(PKSMETHOD, ULONG, LPVOID, ULONG, ULONG *) override { return HRESULT_FROM_WIN32(ERROR_SET_NOT_FOUND); }
    STDMETHODIMP_(NTSTATUS) KsEvent(PKSEVENT, ULONG, LPVOID, ULONG, ULONG *) override { return HRESULT_FROM_WIN32(ERROR_SET_NOT_FOUND); }

  private:
    ComPtr<IMFMediaEventQueue> queue;
    IMFMediaSource *source = NULL;
};

class Source : public RuntimeClass<RuntimeClassFlags<ClassicCom>,
                                   ChainInterfaces<IMFMediaSource2, IMFMediaSourceEx, IMFMediaSource, IMFMediaEventGenerator>,
                                   IMFGetService, IKsControl, IMFSampleAllocatorControl> {
  public:
    HRESULT initialize(IMFAttributes *given) {
        HRESULT result = MFCreateEventQueue(&queue);
        if (SUCCEEDED(result)) result = MFCreateAttributes(&attributes, 8);
        if (SUCCEEDED(result) && given != NULL) result = given->CopyAllItems(attributes.Get());
        ComPtr<IMFSensorProfileCollection> profiles;
        ComPtr<IMFSensorProfile> profile;
        if (SUCCEEDED(result)) result = MFCreateSensorProfileCollection(&profiles);
        if (SUCCEEDED(result)) result = MFCreateSensorProfile(KSCAMERAPROFILE_Legacy, 0, NULL, &profile);
        if (SUCCEEDED(result)) result = profile->AddProfileFilter(0, L"((RES==;FRT<=30,1;SUT==))");
        if (SUCCEEDED(result)) result = profiles->AddProfile(profile.Get());
        if (SUCCEEDED(result)) result = attributes->SetUnknown(MF_DEVICEMFT_SENSORPROFILE_COLLECTION, profiles.Get());
        stream = Make<Stream>();
        if (SUCCEEDED(result)) result = stream->initialize(this);
        if (SUCCEEDED(result)) result = MFCreatePresentationDescriptor(1, stream->descriptor.GetAddressOf(), &descriptor);
        return result;
    }

    // IMFMediaEventGenerator
    STDMETHODIMP BeginGetEvent(IMFAsyncCallback *callback, IUnknown *context) override {
        ComPtr<IMFMediaEventQueue> events = queue;
        return events ? events->BeginGetEvent(callback, context) : MF_E_SHUTDOWN;
    }
    STDMETHODIMP EndGetEvent(IMFAsyncResult *asyncResult, IMFMediaEvent **event) override {
        ComPtr<IMFMediaEventQueue> events = queue;
        return events ? events->EndGetEvent(asyncResult, event) : MF_E_SHUTDOWN;
    }
    STDMETHODIMP GetEvent(DWORD flags, IMFMediaEvent **event) override {
        ComPtr<IMFMediaEventQueue> events = queue;
        return events ? events->GetEvent(flags, event) : MF_E_SHUTDOWN;
    }
    STDMETHODIMP QueueEvent(MediaEventType type, REFGUID extended, HRESULT status, const PROPVARIANT *value) override {
        ComPtr<IMFMediaEventQueue> events = queue;
        return events ? events->QueueEventParamVar(type, extended, status, value) : MF_E_SHUTDOWN;
    }

    // IMFMediaSource
    STDMETHODIMP GetCharacteristics(DWORD *characteristics) override {
        *characteristics = MFMEDIASOURCE_IS_LIVE;
        return S_OK;
    }
    STDMETHODIMP CreatePresentationDescriptor(IMFPresentationDescriptor **out) override {
        return descriptor ? descriptor->Clone(out) : MF_E_SHUTDOWN;
    }
    STDMETHODIMP Start(IMFPresentationDescriptor *wanted, const GUID *format, const PROPVARIANT *) override {
        if (!queue) return MF_E_SHUTDOWN;
        if (format != NULL && *format != GUID_NULL) return MF_E_UNSUPPORTED_TIME_FORMAT;
        BOOL selected = FALSE;
        ComPtr<IMFStreamDescriptor> stream0;
        HRESULT result = wanted->GetStreamDescriptorByIndex(0, &selected, &stream0);
        if (SUCCEEDED(result) && selected) {
            descriptor->SelectStream(0);
            result = queue->QueueEventParamUnk(MENewStream, GUID_NULL, S_OK, static_cast<IMFMediaStream2 *>(stream.Get()));
            ComPtr<IMFMediaTypeHandler> handler;
            ComPtr<IMFMediaType> type;
            if (SUCCEEDED(result)) result = stream0->GetMediaTypeHandler(&handler);
            if (SUCCEEDED(result)) result = handler->GetCurrentMediaType(&type);
            if (SUCCEEDED(result)) result = stream->start(type.Get());
        } else if (SUCCEEDED(result)) {
            descriptor->DeselectStream(0);
            stream->stop();
        }
        PROPVARIANT time = {};
        time.vt = VT_I8;
        time.hVal.QuadPart = MFGetSystemTime();
        return SUCCEEDED(result) ? queue->QueueEventParamVar(MESourceStarted, GUID_NULL, S_OK, &time) : result;
    }
    STDMETHODIMP Stop() override {
        if (!queue) return MF_E_SHUTDOWN;
        stream->stop();
        descriptor->DeselectStream(0);
        PROPVARIANT time = {};
        time.vt = VT_I8;
        time.hVal.QuadPart = MFGetSystemTime();
        return queue->QueueEventParamVar(MESourceStopped, GUID_NULL, S_OK, &time);
    }
    STDMETHODIMP Pause() override { return MF_E_INVALID_STATE_TRANSITION; }
    STDMETHODIMP Shutdown() override {
        if (!queue) return MF_E_SHUTDOWN;
        queue->Shutdown();
        queue.Reset();
        stream->shutdown();
        descriptor.Reset();
        return S_OK;
    }

    // IMFMediaSourceEx, IMFMediaSource2
    STDMETHODIMP GetSourceAttributes(IMFAttributes **out) override { return attributes.CopyTo(out); }
    STDMETHODIMP GetStreamAttributes(DWORD, IMFAttributes **out) override { return stream->attributes.CopyTo(out); }
    STDMETHODIMP SetD3DManager(IUnknown *manager) override {
        return stream->allocator ? stream->allocator->SetDirectXManager(manager) : S_OK;
    }
    STDMETHODIMP SetMediaType(DWORD, IMFMediaType *) override { return S_OK; }

    // IMFGetService
    STDMETHODIMP GetService(REFGUID, REFIID, LPVOID *out) override {
        *out = NULL;
        return MF_E_UNSUPPORTED_SERVICE;
    }

    // IMFSampleAllocatorControl
    STDMETHODIMP SetDefaultAllocator(DWORD, IUnknown *allocator) override {
        stream->allocator.Reset();
        return allocator->QueryInterface(IID_PPV_ARGS(&stream->allocator));
    }
    STDMETHODIMP GetAllocatorUsage(DWORD output, DWORD *input, MFSampleAllocatorUsage *usage) override {
        *input = output;
        *usage = MFSampleAllocatorUsage_UsesProvidedAllocator;
        return S_OK;
    }

    STDMETHODIMP_(NTSTATUS) KsProperty(PKSPROPERTY, ULONG, LPVOID, ULONG, ULONG *) override { return HRESULT_FROM_WIN32(ERROR_SET_NOT_FOUND); }
    STDMETHODIMP_(NTSTATUS) KsMethod(PKSMETHOD, ULONG, LPVOID, ULONG, ULONG *) override { return HRESULT_FROM_WIN32(ERROR_SET_NOT_FOUND); }
    STDMETHODIMP_(NTSTATUS) KsEvent(PKSEVENT, ULONG, LPVOID, ULONG, ULONG *) override { return HRESULT_FROM_WIN32(ERROR_SET_NOT_FOUND); }

  private:
    ComPtr<IMFMediaEventQueue> queue;
    ComPtr<IMFAttributes> attributes;
    ComPtr<IMFPresentationDescriptor> descriptor;
    ComPtr<Stream> stream;
};

// IMFActivate is an IMFAttributes of thirty methods, all of which go to a store. / IMFActivate 是有三十個方法的 IMFAttributes,全部轉給一個 store。
class Activate : public RuntimeClass<RuntimeClassFlags<ClassicCom>, ChainInterfaces<IMFActivate, IMFAttributes>> {
  public:
    HRESULT initialize() {
        HRESULT result = MFCreateAttributes(&store, 4);
        if (SUCCEEDED(result)) result = store->SetUINT32(MF_VIRTUALCAMERA_PROVIDE_ASSOCIATED_CAMERA_SOURCES, 1);
        if (SUCCEEDED(result)) result = store->SetGUID(MFT_TRANSFORM_CLSID_Attribute, cameraClass);
        return result;
    }
    STDMETHODIMP ActivateObject(REFIID iid, void **out) override {
        *out = NULL;
        if (!source) {
            ComPtr<Source> made = Make<Source>();
            HRESULT result = made->initialize(store.Get());
            if (FAILED(result)) return result;
            source = made;
        }
        return source.CopyTo(iid, out);
    }
    STDMETHODIMP ShutdownObject() override { return S_OK; }
    STDMETHODIMP DetachObject() override {
        source.Reset();
        return S_OK;
    }
    STDMETHODIMP GetItem(REFGUID a, PROPVARIANT *b) override { return store->GetItem(a, b); }
    STDMETHODIMP GetItemType(REFGUID a, MF_ATTRIBUTE_TYPE *b) override { return store->GetItemType(a, b); }
    STDMETHODIMP CompareItem(REFGUID a, REFPROPVARIANT b, BOOL *c) override { return store->CompareItem(a, b, c); }
    STDMETHODIMP Compare(IMFAttributes *a, MF_ATTRIBUTES_MATCH_TYPE b, BOOL *c) override { return store->Compare(a, b, c); }
    STDMETHODIMP GetUINT32(REFGUID a, UINT32 *b) override { return store->GetUINT32(a, b); }
    STDMETHODIMP GetUINT64(REFGUID a, UINT64 *b) override { return store->GetUINT64(a, b); }
    STDMETHODIMP GetDouble(REFGUID a, double *b) override { return store->GetDouble(a, b); }
    STDMETHODIMP GetGUID(REFGUID a, GUID *b) override { return store->GetGUID(a, b); }
    STDMETHODIMP GetStringLength(REFGUID a, UINT32 *b) override { return store->GetStringLength(a, b); }
    STDMETHODIMP GetString(REFGUID a, LPWSTR b, UINT32 c, UINT32 *d) override { return store->GetString(a, b, c, d); }
    STDMETHODIMP GetAllocatedString(REFGUID a, LPWSTR *b, UINT32 *c) override { return store->GetAllocatedString(a, b, c); }
    STDMETHODIMP GetBlobSize(REFGUID a, UINT32 *b) override { return store->GetBlobSize(a, b); }
    STDMETHODIMP GetBlob(REFGUID a, UINT8 *b, UINT32 c, UINT32 *d) override { return store->GetBlob(a, b, c, d); }
    STDMETHODIMP GetAllocatedBlob(REFGUID a, UINT8 **b, UINT32 *c) override { return store->GetAllocatedBlob(a, b, c); }
    STDMETHODIMP GetUnknown(REFGUID a, REFIID b, LPVOID *c) override { return store->GetUnknown(a, b, c); }
    STDMETHODIMP SetItem(REFGUID a, REFPROPVARIANT b) override { return store->SetItem(a, b); }
    STDMETHODIMP DeleteItem(REFGUID a) override { return store->DeleteItem(a); }
    STDMETHODIMP DeleteAllItems() override { return store->DeleteAllItems(); }
    STDMETHODIMP SetUINT32(REFGUID a, UINT32 b) override { return store->SetUINT32(a, b); }
    STDMETHODIMP SetUINT64(REFGUID a, UINT64 b) override { return store->SetUINT64(a, b); }
    STDMETHODIMP SetDouble(REFGUID a, double b) override { return store->SetDouble(a, b); }
    STDMETHODIMP SetGUID(REFGUID a, REFGUID b) override { return store->SetGUID(a, b); }
    STDMETHODIMP SetString(REFGUID a, LPCWSTR b) override { return store->SetString(a, b); }
    STDMETHODIMP SetBlob(REFGUID a, const UINT8 *b, UINT32 c) override { return store->SetBlob(a, b, c); }
    STDMETHODIMP SetUnknown(REFGUID a, IUnknown *b) override { return store->SetUnknown(a, b); }
    STDMETHODIMP LockStore() override { return store->LockStore(); }
    STDMETHODIMP UnlockStore() override { return store->UnlockStore(); }
    STDMETHODIMP GetCount(UINT32 *a) override { return store->GetCount(a); }
    STDMETHODIMP GetItemByIndex(UINT32 a, GUID *b, PROPVARIANT *c) override { return store->GetItemByIndex(a, b, c); }
    STDMETHODIMP CopyAllItems(IMFAttributes *a) override { return store->CopyAllItems(a); }

  private:
    ComPtr<IMFAttributes> store;
    ComPtr<Source> source;
};

class Factory : public RuntimeClass<RuntimeClassFlags<ClassicCom>, IClassFactory> {
  public:
    STDMETHODIMP CreateInstance(IUnknown *outer, REFIID iid, void **out) override {
        *out = NULL;
        if (outer != NULL) return CLASS_E_NOAGGREGATION;
        ComPtr<Activate> activate = Make<Activate>();
        HRESULT result = activate->initialize();
        return SUCCEEDED(result) ? activate.CopyTo(iid, out) : result;
    }
    STDMETHODIMP LockServer(BOOL) override { return S_OK; }
};

STDAPI DllGetClassObject(REFCLSID wanted, REFIID iid, LPVOID *out) {
    *out = NULL;
    return IsEqualCLSID(wanted, cameraClass) ? Make<Factory>().CopyTo(iid, out) : CLASS_E_CLASSNOTAVAILABLE;
}

STDAPI DllCanUnloadNow() { return S_FALSE; }

#endif
