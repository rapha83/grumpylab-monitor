#include "GLRDP.h"
#include <freerdp/freerdp.h>
#include <freerdp/gdi/gdi.h>
#include <freerdp/input.h>
#include <freerdp/settings.h>
#include <winpr/synch.h>
#include <winpr/wlog.h>
#include <openssl/pem.h>
#include <limits.h>
#include <string.h>

struct GLRDP {
    rdpContext base;
    char expected[65], fingerprint[65];
    BOOL dirty, connected, verified;
};

static int verify(freerdp *instance, const BYTE *data, size_t length,
                  const char *host, UINT16 port, DWORD flags) {
    GLRDP *client = (GLRDP *)instance->context;
    rdpSettings *s = client->base.settings;
    client->verified = FALSE;
    if (!host || strcmp(host, freerdp_settings_get_string(s, FreeRDP_ServerHostname)) ||
        port != freerdp_settings_get_uint32(s, FreeRDP_ServerPort) || !data || length > INT_MAX)
        return -1;

    BIO *buffer = BIO_new_mem_buf(data, (int)length);
    if (!buffer) return -1;
    X509 *cert = PEM_read_bio_X509(buffer, NULL, NULL, NULL);
    BIO_free(buffer);
    if (!cert) return -1;
    unsigned char digest[EVP_MAX_MD_SIZE];
    unsigned int n = 0;
    int ok = X509_cmp_current_time(X509_get0_notBefore(cert)) < 0 &&
             X509_cmp_current_time(X509_get0_notAfter(cert)) > 0 &&
             X509_digest(cert, EVP_sha256(), digest, &n) == 1 && n == 32;
    X509_free(cert);
    if (!ok) return -1;
    const char *hex = "0123456789abcdef";
    for (unsigned i = 0; i < n; i++) {
        client->fingerprint[i*2] = hex[digest[i] >> 4];
        client->fingerprint[i*2+1] = hex[digest[i] & 15];
    }
    client->fingerprint[64] = '\0';
    client->verified = strcmp(client->expected, client->fingerprint) == 0;
    return client->verified ? 1 : -1;
}

static BOOL begin_paint(rdpContext *c) {
    c->gdi->primary->hdc->hwnd->invalid->null = TRUE;
    return TRUE;
}
static BOOL end_paint(rdpContext *c) {
    if (!c->gdi->primary->hdc->hwnd->invalid->null) ((GLRDP *)c)->dirty = TRUE;
    return TRUE;
}
static BOOL dimensions(rdpContext *c, UINT32 *w, UINT32 *h) {
    *w = freerdp_settings_get_uint32(c->settings, FreeRDP_DesktopWidth);
    *h = freerdp_settings_get_uint32(c->settings, FreeRDP_DesktopHeight);
    return *w && *h && *w <= 4096 && *h <= 4096 && *w * *h <= 8388608;
}
static BOOL resize(rdpContext *c) {
    UINT32 w, h;
    ((GLRDP *)c)->dirty = TRUE;
    return dimensions(c, &w, &h) && gdi_resize(c->gdi, w, h);
}
static BOOL start(freerdp *instance) {
    rdpContext *c = instance->context;
    UINT32 w, h;
    if (!((GLRDP *)c)->verified || !dimensions(c, &w, &h) ||
        !gdi_init(instance, PIXEL_FORMAT_BGRX32)) return FALSE;
    c->update->BeginPaint = begin_paint;
    c->update->EndPaint = end_paint;
    c->update->DesktopResize = resize;
    return TRUE;
}
static BOOL no_redirect(freerdp *i) { return FALSE; }
static void finish(freerdp *i) { if (i->context->gdi) gdi_free(i); }

GLRDP *glrdp_new(void) {
    WLog_SetLogLevel(WLog_GetRoot(), WLOG_OFF);
    freerdp *i = freerdp_new();
    if (!i) return NULL;
    i->ContextSize = sizeof(GLRDP);
    i->PostConnect = start;
    i->PostDisconnect = finish;
    i->VerifyX509Certificate = verify;
    i->Redirect = no_redirect;
    if (!freerdp_context_new(i)) { freerdp_free(i); return NULL; }
    return (GLRDP *)i->context;
}

int glrdp_connect(GLRDP *c, const char *host, uint16_t port, const char *domain,
                  const char *user, const char *password, const char *pin) {
    rdpSettings *s = c->base.settings;
    if (pin && strlen(pin) == 64) memcpy(c->expected, pin, 65);
#define SET(type, key, value) if (!freerdp_settings_set_##type(s, FreeRDP_##key, value)) return 0
    SET(string, ServerHostname, host);
    SET(uint32, ServerPort, port);
    SET(string, ClientHostname, "GrumpyLab");
    SET(string, Domain, domain);
    SET(string, Username, user);
    SET(string, Password, password);
    SET(uint32, TcpConnectTimeout, 9000);
    SET(uint32, DesktopWidth, 1280);
    SET(uint32, DesktopHeight, 800);
    SET(uint32, ColorDepth, 32);
    SET(bool, ExternalCertificateManagement, TRUE);
    SET(bool, IgnoreCertificate, FALSE);
    SET(bool, TlsSecurity, FALSE);
    SET(bool, RdpSecurity, FALSE);
    SET(bool, NlaSecurity, TRUE);
    SET(bool, ExtSecurity, FALSE);
    SET(bool, AadSecurity, FALSE);
    SET(bool, DesktopResize, TRUE);
    SET(bool, SoftwareGdi, TRUE);
    SET(bool, SupportGraphicsPipeline, FALSE);
    SET(bool, RemoteFxCodec, FALSE);
    SET(bool, NSCodec, TRUE);
    SET(bool, SupportMultitransport, FALSE);
    SET(bool, NetworkAutoDetect, FALSE);
    SET(bool, AutoReconnectionEnabled, FALSE);
    SET(bool, DeviceRedirection, FALSE);
    SET(bool, RedirectClipboard, FALSE);
    SET(bool, RedirectDrives, FALSE);
    SET(bool, AudioPlayback, FALSE);
    SET(bool, AudioCapture, FALSE);
#undef SET
    c->connected = freerdp_connect(c->base.instance);
    return c->connected && c->verified;
}
const char *glrdp_fingerprint(GLRDP *c) { return c->fingerprint; }
int glrdp_tick(GLRDP *c) {
    HANDLE events[64];
    DWORD count = freerdp_get_event_handles(&c->base, events, 64);
    if (!count || count > 64 || freerdp_shall_disconnect_context(&c->base)) return 0;
    DWORD result = WaitForMultipleObjects(count, events, FALSE, 14);
    return result == WAIT_TIMEOUT || (result != WAIT_FAILED && freerdp_check_event_handles(&c->base));
}
const uint8_t *glrdp_frame(GLRDP *c, int32_t *width, int32_t *height, int32_t *stride) {
    rdpGdi *g = c->base.gdi;
    if (!c->dirty || !g || !g->primary_buffer || g->width < 1 || g->height < 1 ||
        g->width > 4096 || g->height > 4096 || g->stride < (unsigned)g->width*4 ||
        g->stride > 16384) return NULL;
    *width = g->width; *height = g->height; *stride = (int32_t)g->stride;
    c->dirty = FALSE;
    return g->primary_buffer;
}
void glrdp_pointer(GLRDP *c, uint16_t x, uint16_t y, int action) {
    rdpInput *in = c->base.input;
    if (action == 3 || action == 4) {
        freerdp_input_send_mouse_event(in, PTR_FLAGS_WHEEL | (action == 3 ? 120 : 0x188), x, y);
        return;
    }
    freerdp_input_send_mouse_event(in, PTR_FLAGS_MOVE, x, y);
    if (action == 6 || action == 7) {
        freerdp_input_send_mouse_event(in, PTR_FLAGS_BUTTON1 | (action == 6 ? PTR_FLAGS_DOWN : 0), x, y);
        return;
    }
    if (action == 1 || action == 2) {
        UINT16 f = action == 1 ? PTR_FLAGS_BUTTON1 : PTR_FLAGS_BUTTON2;
        freerdp_input_send_mouse_event(in, f | PTR_FLAGS_DOWN, x, y);
        freerdp_input_send_mouse_event(in, f, x, y);
    }
}
void glrdp_key(GLRDP *c, uint16_t code, int unicode) {
    rdpInput *in = c->base.input;
    if (unicode) {
        freerdp_input_send_unicode_keyboard_event(in, 0, code);
        freerdp_input_send_unicode_keyboard_event(in, KBD_FLAGS_RELEASE, code);
    } else {
        freerdp_input_send_keyboard_event_ex(in, TRUE, FALSE, code);
        freerdp_input_send_keyboard_event_ex(in, FALSE, FALSE, code);
    }
}
void glrdp_abort(GLRDP *c) { freerdp_abort_connect_context(&c->base); }
void glrdp_free(GLRDP *c) {
    freerdp *i = c->base.instance;
    if (c->connected) freerdp_disconnect(i);
    freerdp_context_free(i);
    freerdp_free(i);
}
