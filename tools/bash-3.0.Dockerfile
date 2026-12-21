FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y \
    build-essential \
    curl \
    ca-certificates \
    bison \
    git \
    procps \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /tmp
# ftp.gnu.org times out often enough to have failed two unrelated PRs
# in one afternoon (curl exit 28). Retry, and fall back to a GNU
# mirror before giving up, so a red tick means the code is red.
RUN (curl -fsSL --retry 5 --retry-delay 3 --retry-connrefused --connect-timeout 20 \
          -o bash-3.0.tar.gz https://ftp.gnu.org/gnu/bash/bash-3.0.tar.gz \
      || curl -fsSL --retry 5 --retry-delay 3 --retry-connrefused --connect-timeout 20 \
          -o bash-3.0.tar.gz https://mirrors.kernel.org/gnu/bash/bash-3.0.tar.gz) \
    && tar xzf bash-3.0.tar.gz \
    && cd bash-3.0 \
    && curl -fsSL --retry 5 --retry-delay 3 --retry-connrefused --connect-timeout 20 \
          -o support/config.guess 'https://raw.githubusercontent.com/gcc-mirror/gcc/master/config.guess' \
    && curl -fsSL --retry 5 --retry-delay 3 --retry-connrefused --connect-timeout 20 \
          -o support/config.sub 'https://raw.githubusercontent.com/gcc-mirror/gcc/master/config.sub' \
    && chmod +x support/config.guess support/config.sub \
    && ./configure --prefix=/opt/bash-3.0 \
    && make \
    && make install \
    && rm -rf /tmp/bash-3.0*

# Tests start ./bashunit again, and its `env bash` shebang takes the first
# bash in PATH. Without this those runs use Debian's Bash 5.
ENV PATH=/opt/bash-3.0/bin:$PATH

WORKDIR /bashunit
CMD ["bash", "--version"]
