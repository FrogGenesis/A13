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
	--enable-nls \
	am_cv_func_iconv=yes \
	am_cv_func_iconv_works=yes \
	am_cv_lib_iconv=no

define JWM_FORCE_ICONV
	sed -i 's|.*HAVE_ICONV.*|#define HAVE_ICONV 1|' $(@D)/config.h
	grep -q "HAVE_ICONV" $(@D)/config.h || echo "#define HAVE_ICONV 1" >> $(@D)/config.h
	grep -q "ENABLE_ICONV" $(@D)/config.h || echo "#define ENABLE_ICONV 1" >> $(@D)/config.h
endef
JWM_POST_CONFIGURE_HOOKS += JWM_FORCE_ICONV

$(eval $(autotools-package))
