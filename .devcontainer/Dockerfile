FROM mcr.microsoft.com/devcontainers/php:8.5

# Install MariaDB client
RUN apt-get update && export DEBIAN_FRONTEND=noninteractive \
    && apt-get install -y mariadb-client \ 
    && apt-get install -y libzip-dev \
    && apt-get clean -y && rm -rf /var/lib/apt/lists/*

# Install php-mysql driver
RUN docker-php-ext-install mysqli pdo pdo_mysql zip sockets \
    && docker-php-ext-enable sockets

# https://curl.se/ca/cacert.pem.sha256
# Downloads the latest Mozilla CA bundle and verifies with checksum, and configures curl to use this bundle.
ADD --checksum=sha256:e356a5219f234da64b8589947e3a6f1ed9fc0906358c8d354d804bf3c0ff2f12 \
    https://curl.se/ca/cacert.pem /etc/ssl/certs/cacert.pem

RUN echo "curl.cainfo=/etc/ssl/certs/cacert.pem" \
    > /usr/local/etc/php/conf.d/curl-ca.ini
RUN chmod 644 /etc/ssl/certs/cacert.pem
ENV CURL_CA_BUNDLE=/etc/ssl/certs/cacert.pem

# [Optional] Uncomment this section to install additional OS packages.
# RUN apt-get update && export DEBIAN_FRONTEND=noninteractive \
#     && apt-get -y install --no-install-recommends <your-package-list-here>

# [Optional] Uncomment this line to install global node packages.
# RUN su vscode -c "source /usr/local/share/nvm/nvm.sh && npm install -g <your-package-here>" 2>&1

