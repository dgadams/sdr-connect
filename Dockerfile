# syntax=docker/dockerfile:1
#
# Dockerfile for building the sdrconnect docker images:
#   docker build --target headless -t sdrconnect:headless .
#   docker build --target server   -t sdrconnect:server .
#
# The SDR devices need USB read/write permissions.
# Add: SUBSYSTEMS=="usb", ATTRS{idVendor}=="1df7", MODE="0666"
# to a file in the docker host /etc/udev/rules.d to allow read/write access.
# When running non-root, USB firmware re-enumeration also needs:
#   device_cgroup_rules: ['c 189:* rmw']

#######################################################################
# Stage 1: install SDRconnect and its libraries into a clean Debian,
# then stage the shared base filesystem in /out.
#######################################################################
FROM debian:trixie-slim AS install

WORKDIR /sdr

RUN <<'EOR'
    set -e
    apt-get -yq update && apt-get -yq install --no-install-recommends \
        busybox curl ca-certificates sudo \
        libusb-1.0-0 libasound2t64 libuuid1 libudev1 libmp3lame0

    mkdir -p \
        /etc/udev/rules.d \
        /usr/share/applications \
        /usr/share/icons/hicolor/64x64/apps
    useradd -m builder
    echo "builder ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/builder
    BASE="https://sdrplay.com"
    SCRIPT="/software/install.sh"
    su - builder -c \
        "curl -fsSL ${BASE}${SCRIPT} | ACCEPTLICENSE=1 NOTSUPPORTED=1 bash"
    cp -a /opt/sdrconnect/. /sdr/
    chmod -R a+rX /sdr
    chown -R 1000:1000 /sdr
EOR

ENV OUT=/out

RUN <<'EOR'
#!/bin/bash
    set -euo pipefail
    shopt -s nullglob

    mkdir -p $OUT/lib64 $OUT/tmp $OUT/etc $OUT/sdr
    chmod 1777 $OUT/tmp
    ln -s usr/lib $OUT/lib
    ln -s usr/bin $OUT/bin

    cd /

    # Shared native libraries used by both binaries
    APP=(
        sdr/swig* sdr/libSystem*
    )
    [[ ${#APP[@]} -gt 0 ]] || { echo "Missing native libs in /sdr"; exit 1; }

    LIBS=(
        usr/lib/*-linux-gnu/{libc.,libm.,libdl.,librt.,libpthread.,libresolv.}*
        usr/lib/*-linux-gnu/{libstdc++,libgcc_s}*
        usr/lib/*-linux-gnu/{libssl,libcrypto,libz}*
        usr/lib/*-linux-gnu/{libusb,libudev,libcap}*
        usr/lib/*-linux-gnu/{libasound,libmp3,libuuid}*
    )

    cp -a --parents -t $OUT "${APP[@]}" "${LIBS[@]}" usr/bin/busybox

    /usr/bin/busybox --install -s $OUT/usr/bin
    cp -L --parents /lib64/ld-linux-x86-64.so.2 $OUT

    printf 'root:x:0:0:root:/root:/bin/sh\nsdruser:x:1000:1000::/tmp:/bin/sh\n' \
        > $OUT/etc/passwd
    printf 'root:x:0:\nsdruser:x:1000:\n' > $OUT/etc/group

    chmod -R a+rX $OUT/sdr
    chown -R 1000:1000 $OUT/sdr
EOR

# Verify all shared library dependencies against /out
RUN <<'EOR'
#!/bin/bash
    set -euo pipefail

    check() {
        if chroot $OUT /lib64/ld-linux-x86-64.so.2 --list "$1" \
               2>/dev/null | grep 'not found'; then
            echo "^ MISSING LIBS for $1"
            exit 1
        fi
    }

    # The app binaries are only copied in by the final stages, so stage
    # them temporarily to check them against the same library set.
    cp /sdr/SDRconnect* $OUT/sdr/

    check /usr/bin/busybox

    for f in $(find $OUT/sdr -type f \( -executable -o -name '*.so*' \)); do
        check "${f#$OUT}"
    done

    rm -f $OUT/sdr/SDRconnect*
EOR

#######################################################################
# Stage 2a: Shared scratch base (libraries, busybox, user, env)
#######################################################################
FROM scratch AS base
COPY --from=install /out/ /
USER sdruser
WORKDIR /sdr
ENV DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1 \
    HOME=/tmp

#######################################################################
# Stage 2b: Headless WebSocket server image (port 5454)
#######################################################################
FROM base AS headless
COPY --from=install --chown=1000:1000 /sdr/SDRconnect_headless /sdr/
ENTRYPOINT ["/sdr/SDRconnect_headless"]
HEALTHCHECK --interval=30s --timeout=10s --start-period=10s --retries=3 \
  CMD pidof SDRconnect_headless >/dev/null \
      && nc -w 2 127.0.0.1 5454 </dev/null || exit 1

#######################################################################
# Stage 2c: Server image (port 50000)
#######################################################################
FROM base AS server
COPY --from=install --chown=1000:1000 /sdr/SDRconnect /sdr/
ENTRYPOINT ["/sdr/SDRconnect", "--server"]
HEALTHCHECK --interval=30s --timeout=10s --start-period=10s --retries=3 \
  CMD pidof SDRconnect >/dev/null \
      && nc -w 2 127.0.0.1 50000 </dev/null || exit 1