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

JWM_CONF_ENV = \
	CFLAGS="$(TARGET_CFLAGS) -DHAVE_ICONV=1" \
	am_cv_func_iconv=yes \
	am_cv_func_iconv_works=yes \
	am_cv_lib_iconv=no

JWM_CONF_OPTS = \
	--disable-rsvg \
	--disable-cairo \
	--enable-xft \
	--enable-iconv \
	--enable-nls

$(eval $(autotools-package))
