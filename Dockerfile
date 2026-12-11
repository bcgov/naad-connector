FROM php:8.5

# Set working directory
WORKDIR /app

# Install dependencies and PHP extensions
RUN apt update \
    # install, accepting prompts and avoiding unnecessary packages
    && apt install -y --no-install-recommends \
    libzip-dev \
    && docker-php-ext-install sockets zip pdo pdo_mysql \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# Install Composer
COPY --from=composer:latest /usr/bin/composer /usr/local/bin/composer

# Copy application source code (.dockerignore masks out all the unneeded files from the root directory)
COPY ./ ./

# Copy entrypoint and migration scripts into /app
COPY ./entrypoint.sh /app/entrypoint.sh
COPY ./run-migrations.sh /app/run-migrations.sh

# Create non-root user, set permissions, and prepare the environment
RUN chmod +x /app/entrypoint.sh /app/src/alert-cleanup.php /app/run-migrations.sh && \
    useradd -m -u 1001 appuser && \
    mkdir -p /app/vendor && \
    touch /app/heartbeat.log && \
    chown -R 1001:0 /app && \
    chmod -R g+rw /app/heartbeat.log

# https://curl.se/ca/cacert.pem.sha256
ARG CACERT_SHA256=e356a5219f234da64b8589947e3a6f1ed9fc0906358c8d354d804bf3c0ff2f12

# Downloads the latest Mozilla CA bundle and verifies with checksum, and configures curl to use this bundle.
RUN curl -fsSL --proto '=https' --tlsv1.2 https://curl.se/ca/cacert.pem -o /tmp/cacert.pem \
    && echo "${CACERT_SHA256}  /tmp/cacert.pem" | sha256sum -c - \
    && mv /tmp/cacert.pem /etc/ssl/certs/cacert.pem \
    && echo "curl.cainfo=/etc/ssl/certs/cacert.pem" \
        > /usr/local/etc/php/conf.d/curl-ca.ini


ENV CURL_CA_BUNDLE=/etc/ssl/certs/cacert.pem

# Switch to non-root user
USER appuser

# Install Composer dependencies
RUN composer install --no-dev --optimize-autoloader \
    && composer clear-cache

# Set entrypoint script
ENTRYPOINT ["/app/entrypoint.sh"]
