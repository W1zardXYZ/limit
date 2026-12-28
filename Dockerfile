FROM swift:6.2-noble AS build
WORKDIR /src
COPY Package.swift Package.resolved ./
COPY Server Server
COPY Shared Shared
COPY App/Gatekeeper App/Gatekeeper
RUN swift build -c release --static-swift-stdlib --product limit-server && cp "$(swift build -c release --show-bin-path)/limit-server" /limit-server

FROM ubuntu:24.04
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl tzdata libcurl4t64 libxml2 && rm -rf /var/lib/apt/lists/*
COPY --from=build /limit-server /usr/local/bin/limit-server
ENV LIMIT_DATA=/data LIMIT_HOST=0.0.0.0 LIMIT_PORT=8430
RUN install -d -o 568 -g 568 /data
USER 568:568
VOLUME /data
EXPOSE 8430
HEALTHCHECK --interval=30s --timeout=5s CMD curl -fs http://127.0.0.1:8430/health || exit 1
CMD ["limit-server"]
