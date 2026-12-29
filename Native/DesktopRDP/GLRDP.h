#pragma once
#include <stdint.h>
typedef struct GLRDP GLRDP;
GLRDP *glrdp_new(void);
int glrdp_connect(GLRDP *, const char *host, uint16_t port, const char *domain,
                  const char *user, const char *password, const char *pin);
const char *glrdp_fingerprint(GLRDP *);
int glrdp_tick(GLRDP *);
const uint8_t *glrdp_frame(GLRDP *, int32_t *width, int32_t *height, int32_t *stride);
void glrdp_pointer(GLRDP *, uint16_t x, uint16_t y, int action);
void glrdp_key(GLRDP *, uint16_t code, int unicode);
void glrdp_abort(GLRDP *);
void glrdp_free(GLRDP *);
