# keeganmjgreen.github.io

## Setup

```sh
./init.sh
```

This initializes the submodules, checks out the books' latest `main` and deletes their `myst.yml` files.

## Run locally

```sh
uv run jupyter-book start
```

Then open http://localhost:3000.

## Run on a Tailscale network

```sh
HOST=0.0.0.0 CONTENT_CDN=http://$(tailscale ip -4):3100 uv run jupyter-book start --keep-host
```

Then open `http://<tailscale-ip>:3000` from any device on the tailnet. `HOST=0.0.0.0` with `--keep-host` serves on all interfaces, and `CONTENT_CDN` points image links at the Tailscale IP instead of `localhost`.
