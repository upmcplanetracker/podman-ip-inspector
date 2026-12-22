# podman-ip-inspector

A Bash script that lists your Podman networks, their subnets, and every attached container's IPv4/IPv6 addresses — as a table or a tree, with optional IPv4 usage stats and a warning for duplicate subnets.

> ⚠️ Written with heavy AI (Claude) assistance. Read it before you run it.

```
📡  adsb.network (10.89.0.0/24, fd52:317c:ee6:631::/64)
   ├── airspy 10.89.0.2, fd52:317c:ee6:631::2
   └── litellm 10.89.0.5

📡  llm.network (10.89.1.0/24)
   └── litellm 10.89.1.7
```

## Requirements

- `podman` 5.0+ (older versions don't report containers in `podman network inspect`; the script refuses to run on them)
- `jq`, `timeout` (coreutils)
- `column` (table view) — `bsdextrautils` on Debian/Ubuntu, `util-linux` on Fedora
- `perl` (optional, for color)

```bash
sudo apt install jq bsdextrautils perl   # Debian/Ubuntu
sudo dnf install jq util-linux perl      # Fedora/RHEL
```

## Install

```bash
cd ~/.local/bin && curl -fsSL -o podman-ip-inspector.new \
  https://raw.githubusercontent.com/upmcplanetracker/podman-ip-inspector/main/podman-ip-inspector \
  && chmod +x podman-ip-inspector.new && mv podman-ip-inspector.new podman-ip-inspector
```

The same command updates it; an interrupted download leaves the installed version untouched.

For rootful use with `sudo`, install to `/usr/local/bin` instead — `sudo` won't find scripts in `~/.local/bin`.

## Usage

```
podman-ip-inspector [OPTIONS]

  -h, --help              Show help
  -n, --network NAME      Show only this network
  -c, --container NAME    Show only this container (on every network it's attached to)
  -m, --map               Tree view instead of a table
  -u, --usage             Add IPv4 usage summary (used / assignable) per network
  -d, --driver            Add network driver column
  -g, --gateway           Add gateway column
      --dns               Add DNS-enabled column
      --internal          Add internal-only column
      --mac               Add container MAC addresses
  -a, --all-extra         All of -d, -g, --dns, --internal, --mac
      --color / --no-color
```

Run it as your user for rootless Podman, or with `sudo` for rootful.

Exit status: `0` success, `1` error (podman query failed, bad option, missing dependency), `2` the `-n`/`-c` filter matched nothing, `3` incomplete (see Notes) — so `podman-ip-inspector -c plex >/dev/null` works as a check in scripts.

Each podman call may take 30 seconds; set `PODMAN_IP_INSPECTOR_TIMEOUT` to change that.

## Notes

- **Only running containers on a Podman network are listed.** Stopped containers, and those using pasta / slirp4netns (the rootless default when no network is given) or `host` networking, aren't attached to a Podman network, so there's nothing to inspect. If `-c NAME` finds nothing, a hint on stderr says whether the container exists and its state / network mode.
- **Output is a point-in-time snapshot,** checked against `podman ps`. If a network or container changes mid-run (e.g. a Quadlet or compose restart), the query is repeated up to 3 times; a running container still missing after that is named on stderr and the exit status is `3`. Re-run.
- **`-` as subnet** means Podman manages no addresses on that network (e.g. macvlan with DHCP), so its containers show `No IP`.
- **Usage summary** counts IPv4 only, one line per IPv4 subnet; only addresses inside that subnet count. "Assignable" excludes the network, broadcast (except `/31` and `/32`), and gateway addresses.
- **Duplicate subnet warning** only catches exact matches, not overlapping ranges (e.g. a `/16` that contains a `/24`).
- **Color** is on when output is a terminal, unless `NO_COLOR` is set or `TERM=dumb`.

## Development

`tests/run-tests.sh` runs against a stub `podman`, so it needs no containers.

## Hobby project

I'm a hobbyist. This isn't meant for sale, and I never intend to make money from this repository. No thanks needed: I'm not doing this for attention.
