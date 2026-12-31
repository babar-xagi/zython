.PHONY: zython-config
zython-config:
	$(CC) $(PY_CORE_CFLAGS) -DPLATFORM='"$(MACHDEP)"' ../../tools/core_config.c -o zython-config
	./zython-config > config.zig
