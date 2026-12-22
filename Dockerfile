ARG PARADEDB_VERSION=v0.28.3
ARG PG_VERSION=18
FROM paradedb/paradedb:${PARADEDB_VERSION}-pg${PG_VERSION}

ARG PG_VERSION
ARG VCHORD_VERSION=1.1.1
ARG PGVECTORSCALE_VERSION=0.9.1
ARG PGROONGA_VERSION=4.1.1
ARG TARGETARCH

RUN set -eux; \
    arch="${TARGETARCH:-amd64}"; \
    apt-get update; \
    apt-get install -y --no-install-recommends ca-certificates curl unzip; \
    curl -fsSL -o /tmp/vchord.deb \
      "https://github.com/supervc-stack/VectorChord/releases/download/${VCHORD_VERSION}/postgresql-${PG_VERSION}-vchord_${VCHORD_VERSION}-1_${arch}.deb"; \
    apt-get install -y --no-install-recommends /tmp/vchord.deb; \
    curl -fsSL -o /tmp/pgvectorscale.zip \
      "https://github.com/timescale/pgvectorscale/releases/download/${PGVECTORSCALE_VERSION}/pgvectorscale-${PGVECTORSCALE_VERSION}-pg${PG_VERSION}-${arch}.zip"; \
    mkdir -p /tmp/pgvectorscale; \
    unzip -q /tmp/pgvectorscale.zip -d /tmp/pgvectorscale; \
    apt-get install -y --no-install-recommends /tmp/pgvectorscale/pgvectorscale-postgresql-${PG_VERSION}_*.deb; \
    . /etc/os-release; \
    curl -fsSL -o /tmp/groonga-apt-source.deb \
      "https://packages.groonga.org/debian/groonga-apt-source-latest-${VERSION_CODENAME}.deb"; \
    apt-get install -y --no-install-recommends /tmp/groonga-apt-source.deb; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
      "postgresql-${PG_VERSION}-pgdg-pgroonga=${PGROONGA_VERSION}-1"; \
    apt-get purge -y --auto-remove curl unzip; \
    rm -rf /var/lib/apt/lists/* /tmp/vchord.deb /tmp/pgvectorscale.zip /tmp/pgvectorscale /tmp/groonga-apt-source.deb

RUN set -eux; \
    CONF="/usr/share/postgresql/${PG_VERSION}/postgresql.conf.sample"; \
    if grep -q "^shared_preload_libraries" "$CONF"; then \
      sed -i "s/^shared_preload_libraries = '\(.*\)'/shared_preload_libraries = '\1,vchord'/" "$CONF"; \
    else \
      echo "shared_preload_libraries = 'vchord'" >> "$CONF"; \
    fi; \
    grep shared_preload_libraries "$CONF"
