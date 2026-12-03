FROM 3arthqu4ke/headlessmc:3.0.0-RC9

ARG MINECRAFT_VERSION=1.21.11
ENV WYNNMARKET_MINECRAFT_VERSION=${MINECRAFT_VERSION}

ENV WAYLAND_DISPLAY=headless
ENV ALSOFT_DRIVERS=null

# --dry-run installs the JVM, Fabric, assets and libraries without needing a logged-in account.
# hmc-specifics is the companion mod that provides in-game commands (connect, disconnect, etc.) --
# without it the client has no way to join a server at all.
RUN java -jar /deployments/quarkus-run.jar launch fabric "${MINECRAFT_VERSION}" -lwjgl --dry-run \
	&& java -jar /deployments/quarkus-run.jar mod add mod hmc-specifics fabric "${MINECRAFT_VERSION}"

COPY --chmod=644 fabric/build/libs/wynnmarket-1.0.0.jar /home/default/.minecraft/fabric-${MINECRAFT_VERSION}/mods/wynnmarket.jar
COPY --chmod=644 fabric/build/standaloneMods/ /home/default/.minecraft/fabric-${MINECRAFT_VERSION}/mods/
COPY --chmod=755 docker/headlessmc-entrypoint.sh /usr/local/bin/wynnmarket-entrypoint
COPY --chmod=755 docker/healthcheck.sh /usr/local/bin/wynnmarket-healthcheck

ENTRYPOINT ["/usr/local/bin/wynnmarket-entrypoint"]
HEALTHCHECK --interval=30s --timeout=5s --start-period=10m --retries=2 CMD ["/usr/local/bin/wynnmarket-healthcheck"]
