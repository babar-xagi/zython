#include <stdint.h>

typedef uint32_t Element;
#define TRACE_CHAR 0x1f40d
#define STEP 35233
#define REAL_COUNT __real_zython_count_u32
#define WRAP_COUNT __wrap_zython_count_u32
#define ZIG_COUNT zython_count_u32
#include "verify_wide.h"
