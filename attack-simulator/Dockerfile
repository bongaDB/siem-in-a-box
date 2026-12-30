# Minimal image for the attack simulator. Just bash + coreutils; it only writes
# log lines and files into shared volumes that the Wazuh manager monitors.
FROM debian:12-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends bash coreutils procps \
    && rm -rf /var/lib/apt/lists/*

COPY . /attack-simulator
RUN chmod +x /attack-simulator/*.sh

WORKDIR /attack-simulator
CMD ["/attack-simulator/run-all.sh"]
