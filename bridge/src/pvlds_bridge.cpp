// pvlds_bridge.cpp - LaunchPin's VR bridge: holds the headset on one
// still card while the view changes hands (VPX closing, LaunchPin cold-
// booting), then lets go.
//
// Contract with the rest of LaunchPin (all through the contract JSON;
// the bridge only READS it - it never writes the shared file):
//
//   written by the watchdog
//     bridge_hold          bool    true = hold the headset now
//     bridge_hold_seq      int     bumped once per hold request
//     bridge_hold_unix_ms  int64   when the watchdog asked
//     bridge_card_path     string  PNG/JPG to show (optional)
//     bridge_max_hold_ms   int     safety cap (optional, default 45000)
//   written by the launcher (Godot)
//     room_focused_unix_ms int64   stamped when the room's OpenXR
//                                  session reaches FOCUSED
//   read for stand-down
//     armed                bool    false -> the bridge exits for good
//
// Release rule (one hold):  room_focused_unix_ms > bridge_hold_unix_ms
//   - or the watchdog clears bridge_hold
//   - or the safety cap runs out (a card forever is worse than the
//     desktop if the room never comes back)
//
// The bridge writes its own status file (pvlds_bridge_status.json beside
// the contract) so the watchdog can log "holding / released / why"
// without the two ever writing the same file.
//
// Usage: pvlds_bridge.exe <contract.json> [--watchdog-pid N] [--warm]
//   --warm          create the OpenXR instance at start (a hold then only
//                   costs session creation); default creates it at the
//                   first hold and keeps it.
//   --watchdog-pid  exit when that process is gone.
//
// OpenXR: D3D11 graphics binding, one world-locked quad layer, nothing
// else. The loader is loaded at run time (openxr_loader.dll beside the
// exe), so the build needs only the OpenXR headers.

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <shellapi.h>
#include <d3d11.h>
#include <dxgi1_2.h>
#include <wincodec.h>

#define XR_USE_PLATFORM_WIN32
#define XR_USE_GRAPHICS_API_D3D11
#include <openxr/openxr.h>
#include <openxr/openxr_platform.h>

#include <algorithm>
#include <cmath>
#include <cstdarg>
#include <cstdint>
#include <cstring>
#include <cstdio>
#include <string>
#include <vector>

// Build tag: logged at start so a field log names the binary that wrote it.
static const char* kBuildTag = "pvlds_bridge placement-fix 2026-12-04 (built " __DATE__ " " __TIME__ ")";

// ---------------------------------------------------------------- utils --

static std::wstring g_dir;      // contract folder
static std::wstring g_logPath;
static std::wstring g_statusPath;

static int64_t nowMs() {
    FILETIME ft;
    GetSystemTimeAsFileTime(&ft);
    ULARGE_INTEGER u;
    u.LowPart = ft.dwLowDateTime;
    u.HighPart = ft.dwHighDateTime;
    return (int64_t)(u.QuadPart / 10000ULL) - 11644473600000LL;
}

static std::wstring widen(const std::string& s) {
    if (s.empty()) return L"";
    int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), nullptr, 0);
    std::wstring w(n, 0);
    MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), w.data(), n);
    return w;
}

static void logf(const char* fmt, ...) {
    char msg[1024];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(msg, sizeof msg, fmt, ap);
    va_end(ap);
    SYSTEMTIME st;
    GetLocalTime(&st);
    char line[1200];
    int n = snprintf(line, sizeof line, "%04d-%02d-%02d %02d:%02d:%02d.%03d bridge: %s\r\n",
                     st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, st.wSecond,
                     st.wMilliseconds, msg);
    HANDLE h = CreateFileW(g_logPath.c_str(), FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE,
                           nullptr, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h != INVALID_HANDLE_VALUE) {
        DWORD w;
        WriteFile(h, line, (DWORD)n, &w, nullptr);
        CloseHandle(h);
    }
}

// Status file: write temp + replace, so a reader never sees half a file.
static void writeStatus(const char* state, int64_t seq, const char* why) {
    char buf[512];
    int n = snprintf(buf, sizeof buf,
                     "{\n  \"state\": \"%s\",\n  \"hold_seq\": %lld,\n  \"why\": \"%s\",\n"
                     "  \"pid\": %lu,\n  \"updated_unix_ms\": %lld\n}\n",
                     state, (long long)seq, why, GetCurrentProcessId(), (long long)nowMs());
    std::wstring tmp = g_statusPath + L".tmp";
    HANDLE h = CreateFileW(tmp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS,
                           FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return;
    DWORD w;
    WriteFile(h, buf, (DWORD)n, &w, nullptr);
    CloseHandle(h);
    MoveFileExW(tmp.c_str(), g_statusPath.c_str(), MOVEFILE_REPLACE_EXISTING);
}

// ------------------------------------------------- contract (read only) --

struct ContractView {
    bool ok = false;          // the file read and parsed
    bool armed = true;
    bool hold = false;
    int64_t holdSeq = 0;
    int64_t holdMs = 0;
    int64_t roomFocusedMs = 0;
    int64_t maxHoldMs = 45000;
    std::string cardPath;
};

// Reads with full sharing so the watchdog's / launcher's writes (and
// rename-over saves) are never blocked by us.
static bool readWholeFile(const std::wstring& path, std::string& out) {
    HANDLE h = CreateFileW(path.c_str(), GENERIC_READ,
                           FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
                           OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    LARGE_INTEGER sz;
    if (!GetFileSizeEx(h, &sz) || sz.QuadPart > (1 << 20)) {
        CloseHandle(h);
        return false;
    }
    out.resize((size_t)sz.QuadPart);
    DWORD got = 0;
    BOOL ok = ReadFile(h, out.data(), (DWORD)out.size(), &got, nullptr);
    CloseHandle(h);
    out.resize(got);
    return ok != 0;
}

// Minimal top-level JSON field reader for the flat contract. Finds
// "key" followed by ':' and returns the raw value text start.
static const char* findValue(const std::string& js, const char* key) {
    std::string pat = std::string("\"") + key + "\"";
    size_t at = 0;
    while ((at = js.find(pat, at)) != std::string::npos) {
        size_t p = at + pat.size();
        while (p < js.size() && (js[p] == ' ' || js[p] == '\t' || js[p] == '\r' || js[p] == '\n')) p++;
        if (p < js.size() && js[p] == ':') {
            p++;
            while (p < js.size() && (js[p] == ' ' || js[p] == '\t' || js[p] == '\r' || js[p] == '\n')) p++;
            return js.c_str() + p;
        }
        at = p;
    }
    return nullptr;
}

static bool jsonBool(const std::string& js, const char* key, bool def) {
    const char* v = findValue(js, key);
    if (!v) return def;
    if (strncmp(v, "true", 4) == 0) return true;
    if (strncmp(v, "false", 5) == 0) return false;
    return def;
}

static int64_t jsonInt(const std::string& js, const char* key, int64_t def) {
    const char* v = findValue(js, key);
    if (!v) return def;
    char* end = nullptr;
    long long n = strtoll(v, &end, 10);
    return end == v ? def : (int64_t)n;
}

static std::string jsonString(const std::string& js, const char* key) {
    const char* v = findValue(js, key);
    if (!v || *v != '"') return "";
    std::string out;
    for (const char* p = v + 1; *p && *p != '"'; ++p) {
        if (*p != '\\') {
            out += *p;
            continue;
        }
        ++p;
        switch (*p) {
            case 'n': out += '\n'; break;
            case 't': out += '\t'; break;
            case 'r': out += '\r'; break;
            case 'b': out += '\b'; break;
            case 'f': out += '\f'; break;
            case 'u': {  // \uXXXX (BMP only; enough for paths)
                unsigned cp = 0;
                for (int i = 1; i <= 4 && p[i]; ++i) {
                    char c = p[i];
                    cp = cp * 16 + (unsigned)(c >= 'a' ? c - 'a' + 10 : c >= 'A' ? c - 'A' + 10 : c - '0');
                }
                p += 4;
                if (cp < 0x80) out += (char)cp;
                else if (cp < 0x800) { out += (char)(0xC0 | (cp >> 6)); out += (char)(0x80 | (cp & 0x3F)); }
                else { out += (char)(0xE0 | (cp >> 12)); out += (char)(0x80 | ((cp >> 6) & 0x3F)); out += (char)(0x80 | (cp & 0x3F)); }
                break;
            }
            case '\0': return out;
            default: out += *p; break;  // \" \\ \/
        }
    }
    return out;
}

static ContractView readContract(const std::wstring& path) {
    ContractView c;
    std::string js;
    if (!readWholeFile(path, js) || js.find('{') == std::string::npos ||
        js.find_last_of('}') == std::string::npos) {
        return c;  // ok=false: missing, or caught mid-write - keep the last view
    }
    c.ok = true;
    c.armed = jsonBool(js, "armed", true);
    c.hold = jsonBool(js, "bridge_hold", false);
    c.holdSeq = jsonInt(js, "bridge_hold_seq", 0);
    c.holdMs = jsonInt(js, "bridge_hold_unix_ms", 0);
    c.roomFocusedMs = jsonInt(js, "room_focused_unix_ms", 0);
    c.maxHoldMs = jsonInt(js, "bridge_max_hold_ms", 45000);
    if (c.maxHoldMs <= 0) c.maxHoldMs = 45000;
    c.cardPath = jsonString(js, "bridge_card_path");
    return c;
}

// --------------------------------------------------------- card image --

struct Image {
    UINT w = 0, h = 0;
    std::vector<uint8_t> rgba;  // straight RGBA8, sRGB-encoded
};

static bool loadImageWIC(const std::wstring& path, Image& img) {
    IWICImagingFactory* f = nullptr;
    if (FAILED(CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&f))))
        return false;
    bool ok = false;
    IWICBitmapDecoder* dec = nullptr;
    IWICBitmapFrameDecode* frame = nullptr;
    IWICFormatConverter* conv = nullptr;
    if (SUCCEEDED(f->CreateDecoderFromFilename(path.c_str(), nullptr, GENERIC_READ,
                                               WICDecodeMetadataCacheOnDemand, &dec)) &&
        SUCCEEDED(dec->GetFrame(0, &frame)) && SUCCEEDED(f->CreateFormatConverter(&conv)) &&
        SUCCEEDED(conv->Initialize(frame, GUID_WICPixelFormat32bppRGBA, WICBitmapDitherTypeNone,
                                   nullptr, 0.0, WICBitmapPaletteTypeCustom)) &&
        SUCCEEDED(conv->GetSize(&img.w, &img.h)) && img.w > 0 && img.h > 0 && img.w <= 8192 &&
        img.h <= 8192) {
        img.rgba.resize((size_t)img.w * img.h * 4);
        ok = SUCCEEDED(conv->CopyPixels(nullptr, img.w * 4, (UINT)img.rgba.size(), img.rgba.data()));
    }
    if (conv) conv->Release();
    if (frame) frame->Release();
    if (dec) dec->Release();
    f->Release();
    return ok;
}

// Fallback when no card is given or it will not load: a calm dark card
// with a thin accent rule, so a hold is never a white or garbage square.
static Image fallbackCard() {
    Image img;
    img.w = 512;
    img.h = 320;
    img.rgba.resize((size_t)img.w * img.h * 4);
    for (UINT y = 0; y < img.h; ++y)
        for (UINT x = 0; x < img.w; ++x) {
            uint8_t* p = &img.rgba[((size_t)y * img.w + x) * 4];
            bool rule = (y >= img.h / 2 - 1 && y <= img.h / 2 + 1 && x > img.w / 4 && x < img.w * 3 / 4);
            p[0] = rule ? 230 : 18;
            p[1] = rule ? 160 : 18;
            p[2] = rule ? 40 : 24;
            p[3] = 255;
        }
    return img;
}

// ------------------------------------------------------------- OpenXR --

#define XR_FN(name) static PFN_##name p##name = nullptr;
XR_FN(xrGetInstanceProcAddr)
XR_FN(xrCreateInstance)
XR_FN(xrDestroyInstance)
XR_FN(xrGetSystem)
XR_FN(xrCreateSession)
XR_FN(xrDestroySession)
XR_FN(xrBeginSession)
XR_FN(xrEndSession)
XR_FN(xrRequestExitSession)
XR_FN(xrPollEvent)
XR_FN(xrWaitFrame)
XR_FN(xrBeginFrame)
XR_FN(xrEndFrame)
XR_FN(xrCreateReferenceSpace)
XR_FN(xrEnumerateReferenceSpaces)
XR_FN(xrDestroySpace)
XR_FN(xrLocateSpace)
XR_FN(xrEnumerateSwapchainFormats)
XR_FN(xrCreateSwapchain)
XR_FN(xrDestroySwapchain)
XR_FN(xrEnumerateSwapchainImages)
XR_FN(xrAcquireSwapchainImage)
XR_FN(xrWaitSwapchainImage)
XR_FN(xrReleaseSwapchainImage)
XR_FN(xrGetD3D11GraphicsRequirementsKHR)

static HMODULE g_loader = nullptr;

static bool loadLoader() {
    if (g_loader) return true;
    g_loader = LoadLibraryW(L"openxr_loader.dll");
    if (!g_loader) {
        logf("cannot load openxr_loader.dll (error %lu)", GetLastError());
        return false;
    }
    pxrGetInstanceProcAddr =
        (PFN_xrGetInstanceProcAddr)(void*)GetProcAddress(g_loader, "xrGetInstanceProcAddr");
    if (!pxrGetInstanceProcAddr) return false;
    return XR_SUCCEEDED(pxrGetInstanceProcAddr(XR_NULL_HANDLE, "xrCreateInstance",
                                               (PFN_xrVoidFunction*)&pxrCreateInstance));
}

#define XR_LOAD(inst, name)                                                                   \
    if (XR_FAILED(pxrGetInstanceProcAddr(inst, #name, (PFN_xrVoidFunction*)&p##name))) {     \
        logf("missing OpenXR function %s", #name);                                            \
        return false;                                                                         \
    }

static bool loadInstanceFns(XrInstance inst) {
    XR_LOAD(inst, xrDestroyInstance)
    XR_LOAD(inst, xrGetSystem)
    XR_LOAD(inst, xrCreateSession)
    XR_LOAD(inst, xrDestroySession)
    XR_LOAD(inst, xrBeginSession)
    XR_LOAD(inst, xrEndSession)
    XR_LOAD(inst, xrRequestExitSession)
    XR_LOAD(inst, xrPollEvent)
    XR_LOAD(inst, xrWaitFrame)
    XR_LOAD(inst, xrBeginFrame)
    XR_LOAD(inst, xrEndFrame)
    XR_LOAD(inst, xrCreateReferenceSpace)
    XR_LOAD(inst, xrEnumerateReferenceSpaces)
    XR_LOAD(inst, xrDestroySpace)
    XR_LOAD(inst, xrLocateSpace)
    XR_LOAD(inst, xrEnumerateSwapchainFormats)
    XR_LOAD(inst, xrCreateSwapchain)
    XR_LOAD(inst, xrDestroySwapchain)
    XR_LOAD(inst, xrEnumerateSwapchainImages)
    XR_LOAD(inst, xrAcquireSwapchainImage)
    XR_LOAD(inst, xrWaitSwapchainImage)
    XR_LOAD(inst, xrReleaseSwapchainImage)
    XR_LOAD(inst, xrGetD3D11GraphicsRequirementsKHR)
    return true;
}

struct Xr {
    XrInstance instance = XR_NULL_HANDLE;
    XrSystemId system = XR_NULL_SYSTEM_ID;
    ID3D11Device* device = nullptr;
    ID3D11DeviceContext* context = nullptr;
};

static void destroyInstance(Xr& xr) {
    if (xr.context) { xr.context->Release(); xr.context = nullptr; }
    if (xr.device) { xr.device->Release(); xr.device = nullptr; }
    if (xr.instance != XR_NULL_HANDLE) { pxrDestroyInstance(xr.instance); xr.instance = XR_NULL_HANDLE; }
    xr.system = XR_NULL_SYSTEM_ID;
}

static bool createInstance(Xr& xr) {
    if (!loadLoader()) return false;
    const char* exts[] = {XR_KHR_D3D11_ENABLE_EXTENSION_NAME};
    XrInstanceCreateInfo ci{XR_TYPE_INSTANCE_CREATE_INFO};
    strncpy(ci.applicationInfo.applicationName, "LaunchPin Bridge", XR_MAX_APPLICATION_NAME_SIZE - 1);
    ci.applicationInfo.applicationVersion = 1;
    strncpy(ci.applicationInfo.engineName, "pvlds_bridge", XR_MAX_ENGINE_NAME_SIZE - 1);
    ci.applicationInfo.apiVersion = XR_MAKE_VERSION(1, 0, 0);  // widest runtime acceptance
    ci.enabledExtensionCount = 1;
    ci.enabledExtensionNames = exts;
    XrResult r = pxrCreateInstance(&ci, &xr.instance);
    if (XR_FAILED(r)) {
        logf("xrCreateInstance failed (%d)", (int)r);
        return false;
    }
    if (!loadInstanceFns(xr.instance)) { destroyInstance(xr); return false; }
    XrSystemGetInfo sg{XR_TYPE_SYSTEM_GET_INFO};
    sg.formFactor = XR_FORM_FACTOR_HEAD_MOUNTED_DISPLAY;
    r = pxrGetSystem(xr.instance, &sg, &xr.system);
    if (XR_FAILED(r)) {
        logf("xrGetSystem failed (%d) - headset not ready", (int)r);
        destroyInstance(xr);
        return false;
    }
    // D3D11 device on the adapter the runtime asks for.
    XrGraphicsRequirementsD3D11KHR req{XR_TYPE_GRAPHICS_REQUIREMENTS_D3D11_KHR};
    pxrGetD3D11GraphicsRequirementsKHR(xr.instance, xr.system, &req);
    IDXGIFactory1* fac = nullptr;
    IDXGIAdapter1* chosen = nullptr;
    if (SUCCEEDED(CreateDXGIFactory1(IID_PPV_ARGS(&fac)))) {
        IDXGIAdapter1* a = nullptr;
        for (UINT i = 0; fac->EnumAdapters1(i, &a) != DXGI_ERROR_NOT_FOUND; ++i) {
            DXGI_ADAPTER_DESC1 d;
            a->GetDesc1(&d);
            if (memcmp(&d.AdapterLuid, &req.adapterLuid, sizeof(LUID)) == 0) { chosen = a; break; }
            a->Release();
        }
        fac->Release();
    }
    D3D_FEATURE_LEVEL fl[] = {D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_11_0};
    HRESULT hr = D3D11CreateDevice(chosen, chosen ? D3D_DRIVER_TYPE_UNKNOWN : D3D_DRIVER_TYPE_HARDWARE,
                                   nullptr, 0, fl, 2, D3D11_SDK_VERSION, &xr.device, nullptr,
                                   &xr.context);
    if (chosen) chosen->Release();
    if (FAILED(hr)) {
        logf("D3D11CreateDevice failed (0x%08lx)", (unsigned long)hr);
        destroyInstance(xr);
        return false;
    }
    logf("OpenXR instance ready");
    return true;
}

// ------------------------------------------------------------ one hold --

enum class HoldEnd { Released, Cancelled, Capped, StandDown, RuntimeLost, Failed };

static const char* holdEndWord(HoldEnd e) {
    switch (e) {
        case HoldEnd::Released: return "released: room focused";
        case HoldEnd::Cancelled: return "released: watchdog cleared the hold";
        case HoldEnd::Capped: return "released: safety cap";
        case HoldEnd::StandDown: return "released: contract disarmed";
        case HoldEnd::RuntimeLost: return "released: runtime ended the session";
        default: return "failed";
    }
}

static HoldEnd runHold(Xr& xr, const std::wstring& contractPath, const ContractView& start,
                       bool& instanceLost) {
    instanceLost = false;
    const int64_t holdSeq = start.holdSeq;
    const int64_t holdMs = start.holdMs ? start.holdMs : nowMs();
    const int64_t capAt = nowMs() + start.maxHoldMs;

    Image card;
    if (start.cardPath.empty() || !loadImageWIC(widen(start.cardPath), card)) {
        if (!start.cardPath.empty()) logf("card did not load (%s) - fallback card", start.cardPath.c_str());
        card = fallbackCard();
    }

    // Session.
    XrGraphicsBindingD3D11KHR gb{XR_TYPE_GRAPHICS_BINDING_D3D11_KHR};
    gb.device = xr.device;
    XrSessionCreateInfo sci{XR_TYPE_SESSION_CREATE_INFO};
    sci.next = &gb;
    sci.systemId = xr.system;
    XrSession session = XR_NULL_HANDLE;
    XrResult r = pxrCreateSession(xr.instance, &sci, &session);
    if (XR_FAILED(r)) {
        logf("xrCreateSession failed (%d)", (int)r);
        return HoldEnd::Failed;
    }
    XrReferenceSpaceCreateInfo rs{XR_TYPE_REFERENCE_SPACE_CREATE_INFO};
    rs.poseInReferenceSpace.orientation.w = 1.0f;
    rs.referenceSpaceType = XR_REFERENCE_SPACE_TYPE_LOCAL;
    XrSpace local = XR_NULL_HANDLE, view = XR_NULL_HANDLE;
    pxrCreateReferenceSpace(session, &rs, &local);
    rs.referenceSpaceType = XR_REFERENCE_SPACE_TYPE_VIEW;
    pxrCreateReferenceSpace(session, &rs, &view);
    // STAGE is floor-level by definition, so head height is measured
    // there when the runtime offers it. LOCAL's origin height is the
    // runtime's choice (head at startup, or a calibrated zero), so a
    // 0.5-2.2 m check against LOCAL is only a fallback.
    XrSpace stage = XR_NULL_HANDLE;
    {
        uint32_t ns = 0;
        pxrEnumerateReferenceSpaces(session, 0, &ns, nullptr);
        std::vector<XrReferenceSpaceType> spaces(ns);
        pxrEnumerateReferenceSpaces(session, ns, &ns, spaces.data());
        if (std::find(spaces.begin(), spaces.end(), XR_REFERENCE_SPACE_TYPE_STAGE) != spaces.end()) {
            rs.referenceSpaceType = XR_REFERENCE_SPACE_TYPE_STAGE;
            if (XR_FAILED(pxrCreateReferenceSpace(session, &rs, &stage))) stage = XR_NULL_HANDLE;
        }
    }

    // Swapchain sized to the card; sRGB if the runtime offers it.
    uint32_t nf = 0;
    pxrEnumerateSwapchainFormats(session, 0, &nf, nullptr);
    std::vector<int64_t> formats(nf);
    pxrEnumerateSwapchainFormats(session, nf, &nf, formats.data());
    int64_t fmt = DXGI_FORMAT_R8G8B8A8_UNORM_SRGB;
    if (std::find(formats.begin(), formats.end(), fmt) == formats.end()) {
        fmt = DXGI_FORMAT_R8G8B8A8_UNORM;
        if (std::find(formats.begin(), formats.end(), fmt) == formats.end() && !formats.empty())
            fmt = formats[0];
    }
    XrSwapchainCreateInfo sc{XR_TYPE_SWAPCHAIN_CREATE_INFO};
    sc.usageFlags = XR_SWAPCHAIN_USAGE_TRANSFER_DST_BIT | XR_SWAPCHAIN_USAGE_SAMPLED_BIT;
    sc.format = fmt;
    sc.sampleCount = 1;
    sc.width = card.w;
    sc.height = card.h;
    sc.faceCount = 1;
    sc.arraySize = 1;
    sc.mipCount = 1;
    XrSwapchain swapchain = XR_NULL_HANDLE;
    r = pxrCreateSwapchain(session, &sc, &swapchain);
    if (XR_FAILED(r)) logf("xrCreateSwapchain failed (%d)", (int)r);
    uint32_t ni = 0;
    std::vector<XrSwapchainImageD3D11KHR> images;
    if (swapchain != XR_NULL_HANDLE) {
        pxrEnumerateSwapchainImages(swapchain, 0, &ni, nullptr);
        images.resize(ni, {XR_TYPE_SWAPCHAIN_IMAGE_D3D11_KHR});
        pxrEnumerateSwapchainImages(swapchain, ni, &ni, (XrSwapchainImageBaseHeader*)images.data());
    }

    // The card texture (copied into each acquired swapchain image).
    ID3D11Texture2D* cardTex = nullptr;
    {
        D3D11_TEXTURE2D_DESC td{};
        td.Width = card.w;
        td.Height = card.h;
        td.MipLevels = 1;
        td.ArraySize = 1;
        td.Format = (DXGI_FORMAT)fmt;
        td.SampleDesc.Count = 1;
        td.Usage = D3D11_USAGE_IMMUTABLE;
        td.BindFlags = D3D11_BIND_SHADER_RESOURCE;
        D3D11_SUBRESOURCE_DATA sd{card.rgba.data(), card.w * 4, 0};
        if (FAILED(xr.device->CreateTexture2D(&td, &sd, &cardTex))) logf("card texture creation failed");
    }

    // Card size: 1.2 m wide at 1.8 m, aspect from the image.
    const float cardW = 1.2f;
    const float cardH = cardW * (float)card.h / (float)card.w;
    // Placement: no card is submitted until it is placed (black frames
    // until then). Placed from a settled head pose: PLACE_STABLE_FRAMES
    // consecutive valid locates, each within PLACE_STILL_M of the last,
    // at a plausible head height. After PLACE_DEADLINE_MS the most recent
    // valid pose is used as-is.
    const int PLACE_STABLE_FRAMES = 5;
    const float PLACE_STILL_M = 0.02f;
    const float PLACE_MIN_H = 0.5f, PLACE_MAX_H = 2.2f;
    const int64_t PLACE_DEADLINE_MS = 1000;
    XrPosef cardPose{{0, 0, 0, 1}, {0, 0, -1.8f}};
    bool placed = false;
    int stableFrames = 0;
    bool haveLast = false;
    XrVector3f lastPos{0, 0, 0};
    bool haveValid = false;
    XrPosef latestValid{{0, 0, 0, 1}, {0, 0, 0}};
    XrSpaceLocationFlags latestFlags = 0;
    float latestHeight = 0.0f;
    int64_t runStartMs = 0;
    bool deadlineLogged = false;
    int framesWaited = 0, validFrames = 0;
    const char* heightRef = stage != XR_NULL_HANDLE ? "STAGE" : "LOCAL (no STAGE space offered)";

    writeStatus("starting", holdSeq, "session created");
    logf("hold %lld: session created; placement height measured in %s", (long long)holdSeq, heightRef);

    bool running = false, requestedExit = false, firstFrame = true;
    HoldEnd end = HoldEnd::Failed;
    int64_t lastPoll = 0;
    ContractView cv = start;

    for (;;) {
        // Events.
        XrEventDataBuffer ev{XR_TYPE_EVENT_DATA_BUFFER};
        while (pxrPollEvent(xr.instance, &ev) == XR_SUCCESS) {
            if (ev.type == XR_TYPE_EVENT_DATA_SESSION_STATE_CHANGED) {
                auto* s = (XrEventDataSessionStateChanged*)&ev;
                logf("hold %lld: session state %d", (long long)holdSeq, (int)s->state);
                switch (s->state) {
                    case XR_SESSION_STATE_READY: {
                        XrSessionBeginInfo bi{XR_TYPE_SESSION_BEGIN_INFO};
                        bi.primaryViewConfigurationType = XR_VIEW_CONFIGURATION_TYPE_PRIMARY_STEREO;
                        running = XR_SUCCEEDED(pxrBeginSession(session, &bi));
                        if (running && runStartMs == 0) runStartMs = nowMs();
                        break;
                    }
                    case XR_SESSION_STATE_STOPPING:
                        pxrEndSession(session);
                        running = false;
                        break;
                    case XR_SESSION_STATE_EXITING:
                        goto done;
                    case XR_SESSION_STATE_LOSS_PENDING:
                        instanceLost = true;
                        if (!requestedExit) end = HoldEnd::RuntimeLost;
                        goto done;
                    default:
                        break;
                }
            } else if (ev.type == XR_TYPE_EVENT_DATA_INSTANCE_LOSS_PENDING) {
                instanceLost = true;
                if (!requestedExit) end = HoldEnd::RuntimeLost;
                goto done;
            }
            ev = {XR_TYPE_EVENT_DATA_BUFFER};
        }

        // Release judgement (~10 times a second).
        int64_t t = nowMs();
        if (!requestedExit && t - lastPoll >= 100) {
            lastPoll = t;
            ContractView now = readContract(contractPath);
            if (now.ok) cv = now;
            HoldEnd why = HoldEnd::Failed;
            bool release = false;
            if (!cv.armed) { why = HoldEnd::StandDown; release = true; }
            else if (cv.roomFocusedMs > holdMs) { why = HoldEnd::Released; release = true; }
            else if (!cv.hold || cv.holdSeq != holdSeq) { why = HoldEnd::Cancelled; release = true; }
            else if (t >= capAt) { why = HoldEnd::Capped; release = true; }
            if (release) {
                end = why;
                requestedExit = true;
                logf("hold %lld: %s", (long long)holdSeq, holdEndWord(why));
                if (running) pxrRequestExitSession(session);
                else goto done;
            }
        }

        if (!running) {
            Sleep(10);
            continue;
        }

        // One frame: a single world-locked quad.
        XrFrameState fs{XR_TYPE_FRAME_STATE};
        if (XR_FAILED(pxrWaitFrame(session, nullptr, &fs))) { Sleep(5); continue; }
        pxrBeginFrame(session, nullptr);

        if (!placed) {
            // Place the card once, 1.8 m ahead along the head's yaw at
            // eye height - world-locked after that.
            auto placeFrom = [&](const XrPosef& head, const char* road) {
                const XrQuaternionf q = head.orientation;
                // forward = rotate(0,0,-1); flatten to yaw
                float fx = -2.0f * (q.x * q.z + q.w * q.y);
                float fz = -(1.0f - 2.0f * (q.x * q.x + q.y * q.y));
                float len = std::sqrt(fx * fx + fz * fz);
                if (len > 1e-4f) { fx /= len; fz /= len; } else { fx = 0; fz = -1; }
                float yaw = std::atan2(-fx, -fz);
                cardPose.orientation = {0.0f, std::sin(yaw * 0.5f), 0.0f, std::cos(yaw * 0.5f)};
                cardPose.position = {head.position.x + fx * 1.8f, head.position.y,
                                     head.position.z + fz * 1.8f};
                placed = true;
                logf("hold %lld: card placed by %s after %d frames (%d valid), %lld ms after begin; "
                     "head LOCAL (%.3f, %.3f, %.3f) yaw %.1f deg, flags 0x%llx, head height %.3f m in %s; "
                     "card LOCAL (%.3f, %.3f, %.3f)",
                     (long long)holdSeq, road, framesWaited, validFrames,
                     (long long)(runStartMs ? nowMs() - runStartMs : 0),
                     head.position.x, head.position.y, head.position.z, yaw * 57.29578f,
                     (unsigned long long)latestFlags, latestHeight, heightRef,
                     cardPose.position.x, cardPose.position.y, cardPose.position.z);
            };

            framesWaited++;
            XrSpaceLocation loc{XR_TYPE_SPACE_LOCATION};
            bool valid = XR_SUCCEEDED(pxrLocateSpace(view, local, fs.predictedDisplayTime, &loc)) &&
                         (loc.locationFlags & XR_SPACE_LOCATION_POSITION_VALID_BIT) &&
                         (loc.locationFlags & XR_SPACE_LOCATION_ORIENTATION_VALID_BIT);
            if (valid) {
                validFrames++;
                haveValid = true;
                latestValid = loc.pose;
                latestFlags = loc.locationFlags;
                // Head height above the floor (STAGE) or above LOCAL's origin.
                float h = loc.pose.position.y;
                if (stage != XR_NULL_HANDLE) {
                    XrSpaceLocation sl{XR_TYPE_SPACE_LOCATION};
                    if (XR_SUCCEEDED(pxrLocateSpace(view, stage, fs.predictedDisplayTime, &sl)) &&
                        (sl.locationFlags & XR_SPACE_LOCATION_POSITION_VALID_BIT))
                        h = sl.pose.position.y;
                }
                latestHeight = h;
                bool plausible = h >= PLACE_MIN_H && h <= PLACE_MAX_H;
                const XrVector3f p = loc.pose.position;
                float dx = p.x - lastPos.x, dy = p.y - lastPos.y, dz = p.z - lastPos.z;
                bool still = haveLast && std::sqrt(dx * dx + dy * dy + dz * dz) < PLACE_STILL_M;
                stableFrames = plausible ? (still ? stableFrames + 1 : 1) : 0;
                lastPos = p;
                haveLast = true;
                if (stableFrames >= PLACE_STABLE_FRAMES) placeFrom(loc.pose, "settled pose");
            } else {
                stableFrames = 0;
                haveLast = false;
            }
            if (!placed && runStartMs && nowMs() - runStartMs >= PLACE_DEADLINE_MS) {
                if (haveValid) {
                    placeFrom(latestValid, deadlineLogged ? "first valid pose after the deadline"
                                                          : "deadline (latest valid pose, unsettled)");
                } else if (!deadlineLogged) {
                    logf("hold %lld: no valid head pose %lld ms after begin (%d frames) - "
                         "black frames until one arrives",
                         (long long)holdSeq, (long long)(nowMs() - runStartMs), framesWaited);
                }
                deadlineLogged = true;
            }
        }

        XrCompositionLayerQuad quad{XR_TYPE_COMPOSITION_LAYER_QUAD};
        const XrCompositionLayerBaseHeader* layers[1];
        uint32_t layerCount = 0;
        if (placed && fs.shouldRender && swapchain != XR_NULL_HANDLE && cardTex) {
            uint32_t idx = 0;
            XrSwapchainImageAcquireInfo ai{XR_TYPE_SWAPCHAIN_IMAGE_ACQUIRE_INFO};
            XrSwapchainImageWaitInfo wi{XR_TYPE_SWAPCHAIN_IMAGE_WAIT_INFO};
            wi.timeout = XR_INFINITE_DURATION;
            XrSwapchainImageReleaseInfo ri{XR_TYPE_SWAPCHAIN_IMAGE_RELEASE_INFO};
            if (XR_SUCCEEDED(pxrAcquireSwapchainImage(swapchain, &ai, &idx)) &&
                XR_SUCCEEDED(pxrWaitSwapchainImage(swapchain, &wi))) {
                xr.context->CopyResource(images[idx].texture, cardTex);
                pxrReleaseSwapchainImage(swapchain, &ri);
                quad.layerFlags = XR_COMPOSITION_LAYER_BLEND_TEXTURE_SOURCE_ALPHA_BIT;
                quad.space = local;
                quad.eyeVisibility = XR_EYE_VISIBILITY_BOTH;
                quad.subImage.swapchain = swapchain;
                quad.subImage.imageRect = {{0, 0}, {(int32_t)card.w, (int32_t)card.h}};
                quad.pose = cardPose;
                quad.size = {cardW, cardH};
                layers[0] = (const XrCompositionLayerBaseHeader*)&quad;
                layerCount = 1;
            }
        }
        XrFrameEndInfo fe{XR_TYPE_FRAME_END_INFO};
        fe.displayTime = fs.predictedDisplayTime;
        fe.environmentBlendMode = XR_ENVIRONMENT_BLEND_MODE_OPAQUE;
        fe.layerCount = layerCount;
        fe.layers = layers;
        pxrEndFrame(session, &fe);

        if (firstFrame) {
            // "holding" keeps its old timing: the headset is covered from
            // the first submitted frame, black until the card is placed.
            firstFrame = false;
            writeStatus("holding", holdSeq, "first frame submitted");
            logf("hold %lld: first frame submitted (%lld ms after the request, %s)", (long long)holdSeq,
                 (long long)(nowMs() - holdMs), layerCount ? "card" : "black, card not yet placed");
        }
    }

done:
    if (!placed)
        logf("hold %lld: ended with the card never placed - %d frames, %d with a valid head pose%s",
             (long long)holdSeq, framesWaited, validFrames,
             validFrames ? "" : " (the runtime never returned a valid pose)");
    if (cardTex) cardTex->Release();
    if (swapchain != XR_NULL_HANDLE) pxrDestroySwapchain(swapchain);
    if (stage != XR_NULL_HANDLE) pxrDestroySpace(stage);
    if (view != XR_NULL_HANDLE) pxrDestroySpace(view);
    if (local != XR_NULL_HANDLE) pxrDestroySpace(local);
    pxrDestroySession(session);
    writeStatus("idle", holdSeq, holdEndWord(end));
    return end;
}

// ---------------------------------------------------------------- main --

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int) {
    int argc = 0;
    LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    if (!argv || argc < 2) return 2;
    std::wstring contractPath = argv[1];
    DWORD watchdogPid = 0;
    bool warm = false;
    for (int i = 2; i < argc; ++i) {
        if (wcscmp(argv[i], L"--warm") == 0) warm = true;
        else if (wcscmp(argv[i], L"--watchdog-pid") == 0 && i + 1 < argc) watchdogPid = (DWORD)_wtoi(argv[++i]);
    }
    LocalFree(argv);

    size_t slash = contractPath.find_last_of(L"\\/");
    g_dir = slash == std::wstring::npos ? L"." : contractPath.substr(0, slash);
    g_logPath = g_dir + L"\\pvlds_bridge.log";
    g_statusPath = g_dir + L"\\pvlds_bridge_status.json";

    // One bridge per contract folder.
    std::wstring mutexName = L"Local\\pvlds_bridge_";
    for (wchar_t ch : g_dir) mutexName += (ch == L'\\' || ch == L'/' || ch == L':') ? L'_' : ch;
    HANDLE single = CreateMutexW(nullptr, TRUE, mutexName.c_str());
    if (GetLastError() == ERROR_ALREADY_EXISTS) return 0;

    CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    HANDLE watchdog = watchdogPid ? OpenProcess(SYNCHRONIZE, FALSE, watchdogPid) : nullptr;

    logf("start (pid %lu, %s) - %s", GetCurrentProcessId(), warm ? "warm" : "lazy", kBuildTag);
    writeStatus("idle", 0, "started");

    Xr xr;
    if (warm) createInstance(xr);

    // A hold that was already in force before we started is honoured;
    // only a seq we have finished is ignored.
    int64_t doneSeq = 0;
    int missing = 0;
    for (;;) {
        if (watchdog && WaitForSingleObject(watchdog, 0) == WAIT_OBJECT_0) {
            logf("watchdog gone - exiting");
            break;
        }
        ContractView cv = readContract(contractPath);
        if (!cv.ok) {
            if (GetFileAttributesW(contractPath.c_str()) == INVALID_FILE_ATTRIBUTES && ++missing >= 30) {
                logf("contract gone - exiting");
                break;
            }
            Sleep(100);
            continue;
        }
        missing = 0;
        if (!cv.armed) {
            logf("contract disarmed - exiting");
            break;
        }
        bool wanted = cv.hold && cv.holdSeq != doneSeq && !(cv.roomFocusedMs > cv.holdMs && cv.holdMs > 0);
        if (wanted) {
            if (xr.instance == XR_NULL_HANDLE && !createInstance(xr)) {
                writeStatus("failed", cv.holdSeq, "no OpenXR instance");
                doneSeq = cv.holdSeq;  // do not spin on a dead runtime
                Sleep(500);
                continue;
            }
            logf("hold %lld requested (%lld ms ago)", (long long)cv.holdSeq,
                 (long long)(cv.holdMs ? nowMs() - cv.holdMs : 0));
            bool lost = false;
            HoldEnd e = runHold(xr, contractPath, cv, lost);
            doneSeq = cv.holdSeq;
            if (lost || e == HoldEnd::Failed) destroyInstance(xr);  // rebuilt at the next hold
            if (e == HoldEnd::StandDown) break;
            continue;
        }
        Sleep(100);
    }

    destroyInstance(xr);
    writeStatus("exited", doneSeq, "bridge exit");
    if (watchdog) CloseHandle(watchdog);
    if (single) CloseHandle(single);
    CoUninitialize();
    return 0;
}
