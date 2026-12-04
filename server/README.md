# Relay server

`relay.py` is a dependency-free (Python 3.8+ standard library) WebSocket relay:
4-letter room codes, 2 players per room (`RELAY_MAX_PLAYERS`, up to 4), host
tracking, disconnect notices, empty-room cleanup, rate limiting and `GET /health`.

## Run locally

    python server/relay.py            # listens on 0.0.0.0:8790
    python server/test_relay.py       # protocol smoke test

Point the game at it with `-- --relay=ws://127.0.0.1:8790`, or edit
`net/server_config.cfg` (the only place the address lives).

## Deploy (systemd)

    scp server/relay.py server/last-light-relay.service <host>:/tmp/
    ssh <host> 'sudo mkdir -p /opt/last-light-relay &&
      sudo install -m 644 /tmp/relay.py /opt/last-light-relay/relay.py &&
      sudo install -m 644 /tmp/last-light-relay.service /etc/systemd/system/ &&
      sudo systemctl daemon-reload && sudo systemctl enable --now last-light-relay'

Then open TCP 8790 in the OS firewall and in the cloud security list.
Health check: `curl http://<server>:8790/health`
