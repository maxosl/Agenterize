# Close to the shell and awk of macOS: bash 3.2 as /bin/sh, and the "one true awk".
# tests/run-mac-like uses it. It isn't a replacement for running the tests on a Mac.
FROM bash:3.2
RUN apk add --no-cache git python3 build-base bison coreutils
RUN wget -qO- https://github.com/onetrueawk/awk/archive/refs/tags/20220122.tar.gz | tar -xz -C /tmp \
 && make -C /tmp/awk-20220122 CFLAGS="-O2 -std=gnu89 -w" \
 && cp /tmp/awk-20220122/a.out /usr/local/bin/original-awk \
 && ln -sf original-awk /usr/local/bin/awk \
 && ln -sf "$(command -v bash)" /bin/sh
# A stand-in that finds nothing, so that commits work. The scan is tested with the real image.
RUN printf '#!/bin/sh\necho "{\\"findings\\":[]}"\n' >/usr/local/bin/betterleaks && chmod +x /usr/local/bin/betterleaks
COPY mac-like-docker /usr/local/bin/docker
ENV TEST_SHELLS="sh"
WORKDIR /src
ENTRYPOINT ["/bin/sh"]
