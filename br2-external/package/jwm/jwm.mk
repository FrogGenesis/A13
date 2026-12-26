JWM_VERSION = 2.4.6
JWM_SOURCE = jwm-$(JWM_VERSION).tar.xz
JWM_SITE = https://github.com/joewing/jwm/releases/download/v$(JWM_VERSION)
JWM_LICENSE = MIT
JWM_LICENSE_FILES = LICENSE
JWM_DEPENDENCIES = \
	xlib_libX11 \
	xlib_libXext \
	xlib_libXmu \
	xlib_libXpm \
	xlib_libXinerama \
	xlib_libXft \
	libpng \
	jpeg \
	host-pkgconf

JWM_CONF_OPTS = \
	--disable-rsvg \
	--disable-cairo \
	--enable-xft \
	--enable-iconv \
	--enable-nls

define JWM_FORCE_ICONV
	sed -i 's|.*HAVE_ICONV.*|#define HAVE_ICONV 1|' $(@D)/src/config.h
	grep -q "HAVE_ICONV" $(@D)/src/config.h || echo "#define HAVE_ICONV 1" >> $(@D)/src/config.h
endef
JWM_POST_CONFIGURE_HOOKS += JWM_FORCE_ICONV

$(eval $(autotools-package))