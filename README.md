# podman-ip-inspector

A Bash script that lists your Podman networks, their subnets, and every attached container's IPv4/IPv6 addresses — as a table or a tree, with optional IPv4 usage stats and a warning for duplicate subnets.

```
📡  adsb.network (10.89.0.0/24, fd52:317c:ee6:631::/64)
   ├── airspy 10.89.0.2, fd52:317c:ee6:631::2
   └── litellm 10.89.0.5

📡  llm.network (10.89.1.0/24)
   └── litellm 10.89.1.7
```

## Requirements

- `podman`
- `jq`
- `column` (table view) — `bsdextrautils` on Debian/Ubuntu, `util-linux` on Fedora
- `perl` (optional, for color)

```bash
sudo apt install jq bsdextrautils perl   # Debian/Ubuntu
sudo dnf install jq util-linux perl      # Fedora/RHEL
```

## Install

```bash
curl -fsSL -o ~/.local/bin/podman-ip-inspector \
  https://raw.githubusercontent.com/upmcplanetracker/podman-ip-inspector/main/podman-ip-inspector
chmod +x ~/.local/bin/podman-ip-inspector
```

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

## Notes

- **Pasta / slirp4netns containers aren't listed.** Those modes (the rootless default when no network is given) don't attach the container to a Podman network, so there's nothing to inspect. Only containers on a `bridge`, `macvlan`, or `ipvlan` network appear.
- **Usage summary** counts IPv4 only. "Assignable" excludes the network, broadcast, and gateway addresses.
- **Duplicate subnet warning** only catches exact matches, not overlapping ranges (e.g. a `/16` that contains a `/24`).
- **Color** is on when output is a terminal, unless `NO_COLOR` is set or `TERM=dumb`.
