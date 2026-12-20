MAKEFLAGS += --silent
CC ?= cc
PKG_CONFIG ?= pkg-config
UNAME_S := $(shell uname -s)
ifeq ($(UNAME_S),Darwin)
NIF_LDFLAGS = -dynamiclib -undefined dynamic_lookup
else
NIF_LDFLAGS = -shared
endif

.PHONY: all clean
# Keep paths supplied by Mix out of Make's target syntax; they may contain spaces.
all:
	@set -eu; \
	target="$${MIX_APP_PATH:-_build/dev/lib/ex_credentials}/priv/ex_credentials_yaml.so"; \
	headers="$${ERTS_INCLUDE_DIR:?Erlang/OTP development headers are required}"; \
	if [ -f "$$target" ] && [ "$$target" -nt c_src/yaml_events.c ] && \
	   [ "$$target" -nt Makefile ] && [ "$$target" -nt "$$headers/erl_nif.h" ]; then exit 0; fi; \
	$(PKG_CONFIG) --exists yaml-0.1; \
	mkdir -p "$${target%/*}"; \
	output="$$target.$$$$"; trap 'rm -f "$$output"' EXIT; \
	$(CC) $(CPPFLAGS) $(CFLAGS) -O2 -fPIC -std=c99 -Wall -Wextra \
		-I"$$headers" $$($(PKG_CONFIG) --cflags yaml-0.1) \
		$(LDFLAGS) $(NIF_LDFLAGS) -o "$$output" c_src/yaml_events.c $$($(PKG_CONFIG) --libs yaml-0.1); \
	mv -f "$$output" "$$target"

clean:
	rm -f "$${MIX_APP_PATH:-_build/dev/lib/ex_credentials}/priv/ex_credentials_yaml.so"
