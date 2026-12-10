FROM archlinux:latest

ARG CLAUDE_VERSION=latest
ARG NPM_REGISTRY=https://registry.npmjs.org/
ARG PLAYWRIGHT=true
ARG REFLECTOR=true
# Shared with the Dev Container Feature; certs/ holds optional corporate CAs (build.sh)
COPY features/aid /tmp/aid
COPY certs/ /tmp/aid/certs/
RUN CLAUDEVERSION="${CLAUDE_VERSION}" NPMREGISTRY="${NPM_REGISTRY}" \
    PLAYWRIGHT="${PLAYWRIGHT}" REFLECTOR="${REFLECTOR}" /tmp/aid/install.sh \
    && rm -rf /tmp/aid
ENV LANG=C.UTF-8 \
    NODE_EXTRA_CA_CERTS=/etc/ssl/certs/ca-certificates.crt \
    PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright \
    DISABLE_AUTOUPDATER=1

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["claude"]
