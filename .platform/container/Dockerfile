FROM python:3.14-slim@sha256:6d1ef73b35eb9aa9e2e268517bc82e2e8ec7a74dbac397b46c70b020331084d0

# The secret scanner, checked against its published checksum.
RUN set -eu; \
    case "$(uname -m)" in \
      x86_64|amd64) file=betterleaks_2.0.3_linux_x64.tar.gz; \
        sum=08300905d9c526a19712779ba05084a734ed9fdcc633da72a8ec4a708a6ba2ac ;; \
      aarch64|arm64) file=betterleaks_2.0.3_linux_arm64.tar.gz; \
        sum=8790663ed57553f56aa8b750773c745fc900a5bf88055a224317fea37f096927 ;; \
      *) echo "No secret scanner for $(uname -m)" >&2; exit 1 ;; \
    esac; \
    python3 -c 'import sys, urllib.request; urllib.request.urlretrieve(sys.argv[1], "/tmp/scanner.tar.gz")' \
      "https://github.com/betterleaks/betterleaks/releases/download/v2.0.3/$file"; \
    echo "$sum  /tmp/scanner.tar.gz" | sha256sum -c -; \
    tar -xzf /tmp/scanner.tar.gz -C /usr/local/bin betterleaks; \
    rm /tmp/scanner.tar.gz; \
    chmod 755 /usr/local/bin/betterleaks

COPY tools.py /tools.py
USER 65534:65534
ENV HOME=/tmp PYTHONDONTWRITEBYTECODE=1
ENTRYPOINT ["python3", "/tools.py"]
