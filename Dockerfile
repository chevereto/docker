ARG VERSION=5.0
ARG PHP=8.3
ARG IMAGEMAGICK=7.1.2-37
ARG LIBVIPS=8.19.0

FROM composer:2 AS composer

FROM php:${PHP}-apache-trixie AS builder

ARG IMAGEMAGICK
ARG LIBVIPS

RUN apt-get update && apt-get install -y --no-install-recommends \
        pkg-config \
        curl \
        xz-utils \
        meson \
        ninja-build \
        libglib2.0-dev \
        libexpat1-dev \
        libexif-dev \
        libspng-dev \
        libcgif-dev \
        libimagequant-dev \
        libhwy-dev \
        libffi-dev \
        libssl-dev \
        libfreetype6-dev \
        libfontconfig-dev \
        libjpeg62-turbo-dev \
        libpng-dev \
        libwebp-dev \
        libavif-dev \
        libheif-dev \
        libjxl-dev \
        liblcms2-dev \
        libxml2-dev \
        libzstd-dev \
        liblzma-dev \
        libbz2-dev \
        libzip-dev \
        libicu-dev \
        zip \
        unzip \
    && curl -fsSL https://github.com/ImageMagick/ImageMagick/archive/refs/tags/${IMAGEMAGICK}.tar.gz | tar -xz -C /tmp \
    && cd /tmp/ImageMagick-${IMAGEMAGICK} \
    && ./configure \
        --prefix=/usr/local \
        --disable-static \
        --disable-docs \
        --without-x \
        --without-perl \
        --without-magick-plus-plus \
        --with-jxl=yes \
        --with-heic=yes \
        --with-webp=yes \
        --without-tiff \
        --without-openjp2 \
    && make -j$(nproc) \
    && make install \
    && ldconfig \
    && cd / \
    && rm -rf /tmp/ImageMagick-* \
    && curl -fsSL https://github.com/libvips/libvips/releases/download/v${LIBVIPS}/vips-${LIBVIPS}.tar.xz | tar -xJ -C /tmp \
    && cd /tmp/vips-${LIBVIPS} \
    && meson setup build \
        --prefix=/usr/local \
        --libdir=lib \
        --buildtype=release \
        -Dmodules=disabled \
        -Dintrospection=disabled \
        -Dcplusplus=false \
        -Dexamples=false \
        -Ddeprecated=false \
        -Djpeg=enabled \
        -Dspng=enabled \
        -Dwebp=enabled \
        -Dtiff=disabled \
        -Dopenjpeg=disabled \
        -Dheif=enabled \
        -Djpeg-xl=enabled \
        -Dlcms=enabled \
        -Dexif=enabled \
        -Dcgif=enabled \
        -Dimagequant=enabled \
        -Dhighway=enabled \
        -Dmagick=enabled \
        -Dmagick-package=MagickCore \
    && meson compile -C build \
    && meson install -C build \
    && ldconfig \
    && cd / \
    && rm -rf /tmp/vips-* \
    && docker-php-ext-configure gd \
        --with-freetype \
        --with-jpeg \
        --with-webp \
        --with-avif \
    && if php -r 'exit(PHP_VERSION_ID >= 80400 ? 0 : 1);'; then \
        docker-php-ext-configure ftp --with-ftp-ssl; \
    else \
        docker-php-ext-configure ftp --with-openssl-dir=/usr; \
    fi \
    && docker-php-ext-install -j$(nproc) \
        bcmath \
        exif \
        ffi \
        ftp \
        gd \
        intl \
        opcache \
        pdo_mysql \
        zip \
    && pecl install imagick redis \
    && docker-php-ext-enable imagick redis \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

FROM php:${PHP}-apache-trixie AS runtime

COPY --from=composer /usr/bin/composer /usr/local/bin/composer
COPY --from=builder /usr/local/lib/php/extensions/ /usr/local/lib/php/extensions/
COPY --from=builder /usr/local/etc/php/conf.d/ /usr/local/etc/php/conf.d/
COPY --from=builder /usr/local/lib/libMagick* /usr/local/lib/
COPY --from=builder /usr/local/etc/ImageMagick-7/ /usr/local/etc/ImageMagick-7/
COPY imagemagick/policy.xml /usr/local/etc/ImageMagick-7/policy.xml
COPY --from=builder /usr/local/bin/magick /usr/local/bin/magick
COPY --from=builder /usr/local/lib/libvips* /usr/local/lib/
COPY --from=builder /usr/local/bin/vips /usr/local/bin/vipsheader /usr/local/bin/vipsthumbnail /usr/local/bin/

RUN apt-get update && apt-get install -y \
    libfreetype6 \
    libfontconfig1 \
    libjpeg62-turbo \
    libpng16-16 \
    libwebp7 \
    libwebpmux3 \
    libwebpdemux2 \
    libavif16 \
    libheif1 \
    libheif-plugin-aomenc \
    libjxl0.11 \
    liblcms2-2 \
    libxml2 \
    libzstd1 \
    liblzma5 \
    libbz2-1.0 \
    libgomp1 \
    libltdl7 \
    libglib2.0-0t64 \
    libexpat1 \
    libexif12 \
    libspng0 \
    libcgif0 \
    libimagequant0 \
    libhwy1t64 \
    libffi8 \
    libgd3 \
    libzip5 \
    libicu76 \
    rsync \
    inotify-tools \
    ffmpeg \
    exiftool \
    exiftran \
    --no-install-recommends \
    && for t in convert identify mogrify composite compare montage stream; do ln -s magick /usr/local/bin/$t; done \
    && ldconfig \
    && a2enmod rewrite && a2enmod ssl && a2enmod socache_shmcb \
    && sed -i 's/Listen 80/Listen 8080/' /etc/apache2/ports.conf \
    && sed -i 's/<VirtualHost \*:80>/<VirtualHost *:8080>/' /etc/apache2/sites-available/000-default.conf \
    && sed -i \
        -e 's/^ServerTokens .*/ServerTokens Prod/' \
        -e 's/^ServerSignature .*/ServerSignature Off/' \
        /etc/apache2/conf-available/security.conf \
    && chown -R www-data:www-data /var/run/apache2 /var/lock/apache2 /var/log/apache2 /var/www/html \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

ENV CHEVERETO_ERROR_LOG=/dev/stderr \
    CHEVERETO_MAX_EXECUTION_TIME_SECONDS=30 \
    CHEVERETO_MAX_MEMORY_SIZE=1G \
    CHEVERETO_MAX_POST_SIZE=64M \
    CHEVERETO_MAX_UPLOAD_FILE_SIZE=64M \
    CHEVERETO_SERVICING=docker \
    CHEVERETO_SESSION_SAVE_HANDLER=files \
    CHEVERETO_SESSION_SAVE_PATH=/tmp \
    CHEVERETO_IMAGE_LIBRARY=vips

RUN printf "%s\n" \
    "default_charset = UTF-8" \
    "display_errors = Off" \
    "error_log = \${CHEVERETO_ERROR_LOG}" \
    "expose_php = Off" \
    "ffi.enable = true" \
    "log_errors = On" \
    "max_execution_time = \${CHEVERETO_MAX_EXECUTION_TIME_SECONDS}" \
    "memory_limit = \${CHEVERETO_MAX_MEMORY_SIZE}" \
    "post_max_size = \${CHEVERETO_MAX_POST_SIZE}" \
    "session.cookie_httponly = On" \
    "session.save_handler = \${CHEVERETO_SESSION_SAVE_HANDLER}" \
    "session.save_path = \${CHEVERETO_SESSION_SAVE_PATH}" \
    "upload_max_filesize = \${CHEVERETO_MAX_UPLOAD_FILE_SIZE}" \
    > $PHP_INI_DIR/conf.d/php.ini

WORKDIR /var/www/html

COPY scripts/chevereto /var/scripts

RUN chmod +x \
    /var/scripts/demo-importing.sh \
    /var/scripts/logo.sh

RUN mkdir -p images/_assets \
    importing/no-parse \
    importing/parse-albums \
    importing/parse-users \
    && chown -R www-data:www-data /var/scripts /var/www/html

COPY --chown=www-data chevereto/ .

USER www-data

EXPOSE 8080
