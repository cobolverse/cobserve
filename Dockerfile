# SPDX-License-Identifier: MIT
FROM docker.io/library/ubuntu:26.04@sha256:59ece4bf6b7ecc5850550e13c2703fd252715fa4b0108bddb402651f68274c4c
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl gcc gnucobol3 make libpq-dev libcurl4-openssl-dev libmicrohttpd-dev libssl-dev openssl socat && rm -rf /var/lib/apt/lists/*
WORKDIR /opt
ENV COB_CFLAGS="-pipe -std=gnu17"
RUN mkdir collector sdk && \
    curl -fsSL https://codeload.github.com/cobolverse/cobcollect/tar.gz/887c369a86fd54bc24618c5e2be0af88357c5960 -o collector.tgz && \
    curl -fsSL https://codeload.github.com/cobolverse/cobotel/tar.gz/e7895b751b99b1f21bb758a1572882bdb6631e7b -o sdk.tgz && \
    echo '59f6d768fa09304e8c33909e65b07bd3db574d34e069d260b4f87ecb240b9860  collector.tgz' | sha256sum -c - && \
    echo 'e7d44982db99ddd9bb857c90b425b2d227d867f392a79dbe1d2fad656ebe94fd  sdk.tgz' | sha256sum -c - && \
    tar -xf collector.tgz --strip-components=1 -C collector && tar -xf sdk.tgz --strip-components=1 -C sdk && \
    make -C collector build && make -C sdk build && rm collector.tgz sdk.tgz
COPY Makefile .
COPY src src/
RUN make build
COPY web web/
COPY deploy deploy/
USER 10001:10001
CMD ["build/cobserve","read"]
