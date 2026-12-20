MAKEFLAGS += --silent
CC ?= cc
PKG_CONFIG ?= pkg-config
MIX_APP_PATH ?= _build/dev/lib/ex_credentials
PRIV_DIR = $(MIX_APP_PATH)/priv
TARGET = $(PRIV_DIR)/ex_credentials_yaml.so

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
	if [ -f "$(TARGET)" ] && [ "$(TARGET)" -nt c_src/yaml_events.c ] && \
	   [ "$(TARGET)" -nt Makefile ] && [ "$(TARGET)" -nt "$(ERTS_INCLUDE_DIR)/erl_nif.h" ]; then exit 0; fi; \
	$(PKG_CONFIG) --exists yaml-0.1; \
	mkdir -p "$(PRIV_DIR)"; \
	output="$(TARGET).$$$$"; trap 'rm -f "$$output"' EXIT; \
	$(CC) $(CPPFLAGS) $(CFLAGS) -O2 -fPIC -std=c99 -Wall -Wextra \
		-I"$(ERTS_INCLUDE_DIR)" $$($(PKG_CONFIG) --cflags yaml-0.1) \
		$(LDFLAGS) $(NIF_LDFLAGS) -o "$$output" c_src/yaml_events.c $$($(PKG_CONFIG) --libs yaml-0.1); \
	mv -f "$$output" "$(TARGET)"

clean:
	rm -f "$(TARGET)"
