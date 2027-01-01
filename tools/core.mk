.PHONY: zython-config
zython-config:
	$(CC) $(PY_CORE_CFLAGS) -DPLATFORM='"$(MACHDEP)"' ../../tools/core_config.c -o zython-config
	./zython-config > config.zig

zython_bridge.o: ../../src/text/bridge.c pyconfig.h
	$(CC) $(PY_CORE_CFLAGS) -fvisibility=hidden -c $< -o $@

zython_input_bridge.o: ../../src/frontend/input_bridge.c pyconfig.h
	$(CC) $(PY_CORE_CFLAGS) -I$(srcdir)/Parser -fvisibility=hidden -c $< -o $@
