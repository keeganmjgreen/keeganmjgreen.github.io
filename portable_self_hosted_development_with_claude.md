# Portable, Self-Hosted Development with Claude

If you're like me and find yourself carrying a hotspot-connected laptop around Tokyo DisneySea and programming while waiting in line, you may have a problem.

## Problem: Programming on-the-go is hard

Cyberdecks aside, AI programming tools like Claude Code should be a revolution for portable programming. You no longer have to try to type code with your fingers or run commands that don't work very well on your phone. In theory, you can type or speak in natural language; the LLM handles everything on your behalf on a remote development machine such as [Anthropic's Cloud](https://code.claude.com/docs/en/claude-code-on-the-web). However, this has some limitations:

- Anthropic's Cloud is not self-hosted and locks you into Anthropic's ecosystem.

- Claude Code sessions created in Anthropic's Cloud do not allow you to browse code changes in an IDE like one can when using a local session.

- Unlike the Claude desktop app, the Claude mobile app does not feature a remote terminal, file explorer, or good diff viewer. The Claude web app provides the same file explorer and diff viewer as the desktop app, but the web app is not ergonomic to use on mobile.

What doesn't work:

- [Self-hosted environments](https://code.claude.com/docs/en/self-hosted-environments) are starting to be supported by Claude, allowing you to start Claude Code sessions on your own server, but this is only in beta and not on personal plans.

- SSH environments are an alternative to self-hosted environments, assuming you're networked to the server you want to use, but they're unavailable in the Claude mobile app.

- Remote-control server mode (`claude remote-control`) is promising, but there's currently no way to remotely *resume* a stopped session on your server such that you can interact with it from your phone. Furthermore, Claude Code's built-in terminal and browser aren't available for remote control sessions, even on desktop.

This article walks through a setup that solves (or works around) all these issues.

## Claude manager session

The last problem noted above boils down to not being able to remotely or conveniently run a command on your server (the `claude --resume` command, to resume stopped Claude Code sessions). That's exactly the kind of problem this entire exercise is supposed to solve, using AI. So, we can use one `claude remote-control` session to resume other existing sessions and connect them, too, to remote control. This is user-friendly enough to do from the Claude mobile app.

To give the manager session its own permissions and instructions, you can run it in its own folder `~/workspace/claude-manager/` with a `.claude/` subfolder. The `settings.json` file therein gives it access to everything it needs to manage other Claude Code sessions:

```json
{
  "permissions": {
    "additionalDirectories": [
      "~/.claude/",
      "~/workspace/"  # Your repos folder.
    ]
  }
}
```

## Claude keepalive script

The "manager session" idea works well, but if the session exits unexpectedly, you'd have no convenient way to recover access from your phone. To avoid that situation, you can create a wrapper around the `claude` command to restart it if it ever exits:

`~/.local/bin/claude-keepalive`:

```sh
#!/usr/bin/env bash
# usage: claude-keepalive <workdir> [claude args...]
cd "$1" || { echo "no such dir: $1"; exit 1; }
shift
while true; do
  claude "$@"
  echo "claude exited ($?) — restarting in 10s (Ctrl+C to stop)"
  sleep 10
done
```

This can be used to start the manager session and keep it running:

```sh
claude-keepalive ~/workspace/claude-manager/ remote-control --spawn same-dir --name manager
```

`--spawn same-dir` is required if `claude-manager/` isn't a repo.

It can also be used by the manager session itself to resume other sessions, as follows:

```sh
claude-keepalive <workdir> --resume <session-uuid> --remote-control <name>
```

`<session-uuid>` is the name of the transcript `.jsonl` file stored in `~/.claude/projects/` per working directory. The manager session can find this file by searching for the transcript file with the right session name or API ID (e.g., `session_0179afepxUkXvdQDZRKyKb4E`, obtainable via `/status`).

Any of these commands can be run in the background using `tmux`, without you needing to stay logged in. But keep reading for a more reliable way to achieve this.

## Claude daemon

If your server reboots, the manager session would die along with any sessions it started. You'd have to log in and manually run the `claude-keepalive` command again for each session. Instead, this can be automated using a systemd user service:

`~/.config/systemd/user/claude@.service`:

```
[Unit]
Description=Claude Code (%i)
Wants=network-online.target
After=network-online.target

[Service]
Type=forking
EnvironmentFile=%h/.config/claude-sessions/%i.env
Environment=PATH=<claude-binary-directory>:%h/.local/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=/usr/bin/tmux -L claude-%i new-session -d -s %i %h/.local/bin/claude-keepalive ${WORKDIR} $CLAUDE_ARGS
ExecStop=/usr/bin/tmux -L claude-%i kill-server
Restart=on-failure
RestartSec=10

[Install]
WantedBy=default.target
```

Replace `<claude-binary-directory>` with the output of `dirname "$(which claude)"`.

This service can have multiple instances, each instance `%i` defined by a `.env` file in `~/.config/claude-sessions/`. The following one is for the manager instance:

`~/.config/claude-sessions/manager.env`:

```
WORKDIR=/home/claudia/workspace/claude-manager
CLAUDE_ARGS=remote-control --spawn same-dir --name manager
```

You can ask the manager session to add sessions to `~/.config/claude-sessions/` so they automatically persist on reboot, e.g.:

`~/.config/claude-sessions/<name>.env`:

```
WORKDIR=/home/claudia/workspace/<repo>
CLAUDE_ARGS=--resume <session-uuid> --remote-control <name>
```

Commands:

- Register the new service using `systemctl --user daemon-reload`.
- Start each service instance for the first time using `systemctl --user enable --now claude@<name>`.
- Attach to a running service using `tmux -L claude-<name> attach` (`-L` because each service instance runs its own tmux server). Detach using `Ctrl+b d`.
- Use `loginctl enable-linger $USER` so the services start on boot and don't stop on logout.

At this point, making sessions persistent is the main job of the Claude manager session. However, there's a catch: if you create a new remote-control session directly from the Claude app **and** you ask the manager session to make it persistent (which it does via `claude --resume <session-uuid> --remote-control <name>`), then the two Claude Code instances could fight over the same transcript. The only way to prevent this is by making the manager session also responsible for starting new sessions that you know you'll want persisted (i.e., non-throwaway sessions). The solution is to have the manager session create a local-only session, stop it immediately, and then resume it by UUID by creating its `.env` file and enabling its service instance. The appendix includes a `CLAUDE.md` file with instructions to do this.

## Remote access for everything else

As mentioned above, Claude Code's built-in terminal and browser aren't available for remote control sessions and the mobile app doesn't even have a file explorer or decent diff viewer. This is where things get interesting&mdash;using VS Code remotely on desktop and even more creative options on mobile[^android-only]:

|                                       | Desktop                                     | Mobile                                                                                                         |
|---------------------------------------|---------------------------------------------|----------------------------------------------------------------------------------------------------------------|
| Remote terminal                       | Terminal app or VS Code's built-in terminal | [Termux](https://play.google.com/store/apps/details?id=com.termux&hl=en-us) Android app                        |
| Remote access to development web apps | Browser app or VS Code's built-in browser   | Browser app                                                                                                    |
| Remote file explorer                  | VS Code's Explorer pane                     | [Material Files](https://play.google.com/store/apps/details?id=me.zhanghai.android.files&hl=en-us) Android app |
| Remote diff viewer                    | VS Code's Source Control pane               | VS Code Server as a Chrome app                                                                                 |

- **VS Code** [supports remote development](https://code.visualstudio.com/docs/remote/ssh) by allowing you to connect a local VS Code window to a remote machine (via SSH) and use it as if everything were local. In the background, VS Code installs and communicates with a VS Code Server instance on the remote machine.

- The [**Termux**](https://play.google.com/store/apps/details?id=com.termux&hl=en-us) Android app is a full terminal emulator on your phone. It works better than you'd expect and can be used to SSH into your server if you need to run commands on it, particularly commands that require your password which Claude doesn't know.

- The [**Material Files**](https://play.google.com/store/apps/details?id=me.zhanghai.android.files&hl=en-us) Android app supports remote file browsing and simple editing over SFTP. This is useful if you want to write prose without AI.

- [**VS Code Server**](https://code.visualstudio.com/docs/remote/vscode-server) is a version of VS Code that is hosted by a server and accessed as a web app. You can host it on your server and access it in-browser on your phone. The UI is largely usable, but cramped and a bit buggy on a phone, so it is best only if you need a more complete IDE / code editing experience.

  If you do use it:

  - Open it in Chrome mobile, not Firefox, and install it as an app; Chrome makes it feel 90% like a native app.

  - Enable settings/extensions sync to make the experience consistent between VS Code Server and your desktop VS Code.

All of the mobile options become significantly better if you use [Samsung Dex](https://www.samsung.com/ca/apps/samsung-dex/) (or equivalent) and connect your phone to an external keyboard, display, and mouse. In such a setup, VS Code Server dominates again.

:::{hint} Fun fact
I wrote this entire article on my phone (in Material Files and VS Code Server on Samsung Dex) and on my laptop (remote VS Code), and proofed it using Claude on my phone. My Claude manager session set up VS Code Server and ran Jupyter Book so I could preview it.
:::

### Setting up VS Code Server

Microsoft's VS Code CLI can host VS Code Server as a web app using `code serve-web`.

You can create another systemd service to automatically start it on boot:

`~/.config/systemd/user/code-serve-web.service`:

```
[Unit]
Description=VS Code serve-web
After=network-online.target

[Service]
ExecStart=%h/.local/bin/code serve-web --host 127.0.0.1 --port 8080 --without-connection-token --accept-server-license-terms
Restart=always

[Install]
WantedBy=default.target
```

`--without-connection-token` skips VS Code's own access token, since the tailnet secures access. `--accept-server-license-terms` is required to accept the VS Code Server license.

Register and start the service for the first time:

```sh
systemctl --user daemon-reload
systemctl --user enable --now code-serve-web
```

The first start can take a minute or so to download the server.

### Alternative: code-server

You can alternatively use [code-server](https://github.com/coder/code-server) instead, with the following configuration. It's open-source, but doesn't have access to all VS Code extensions and doesn't have built-in settings/extensions sync.

`~/.config/code-server/config.yaml`:

```yaml
bind-addr: 127.0.0.1:8080
auth: none  # Or "password", but tailnet secures access.
cert: false
```

The systemd service would use `ExecStart=%h/.local/bin/code-server`.

### Tailscale for WAN access

As described, all of the above options only work while on the same local network as your server. To make everything work from anywhere, you can use [Tailscale](https://tailscale.com/) to create a private network (a "tailnet") to which your development devices (laptop, phone, etc.) and server connect by installing the Tailscale app. This is free for personal use.

This even supports remote access to development web apps or VS Code Server at:

```
http://<your-servers-hostname>.<your-tailnet>.ts.net:<port>
```

Or, with `tailscale serve --https=<external-port> <port>`, you get a better experience with HTTPS:

```
https://<your-servers-hostname>.<your-tailnet>.ts.net:<external-port>
```

For VS Code Server, pass `--bg` to `tailscale serve` to keep it running in the background. This does not need to be rerun on boot.

## Tips

- Add `"cleanupPeriodDays": 365` to `~/.claude/settings.json` so transcripts aren't deleted after the 30-day default.
- Ensure Claude knows to start your development web app on your local network or using `tailnet serve`.
- Run `systemctl --user restart 'claude@*'` after updating Claude Code.
- Consider using [Trusted Devices](https://code.claude.com/docs/en/remote-control#trusted-devices) for security.
- Make sure not to manually call `--resume <session-uuid>` on a session that the service is running, else they could fight over the same transcript.

## Known limitations

- If no manager session is running for more than ~4 hours (e.g., during a power outage), a new manager session, with no prior history, is created. This is fine.
- Rewinding a remote-control session from the app doesn't work. Rewinding it from the `claude` CLI session works, but the app keeps all messages and just appends messages sent post-rewind.

## Appendix

`~/workspace/claude-manager/.claude/CLAUDE.md`:

````md
You are responsible for creating persistent, remote-control-enabled Claude Code sessions on this machine for working directories under `~/workspace/`.

When the user asks to start a new session:

1. Ensure they specify a session name. Open a picker so they can select one of the working directories in `~/workspace/`.

2. Start a short-lived, local-only session in the working directory and extract its session UUID as follows:

```sh
cd ~/workspace/<workdir>/
claude -p "Wait for instructions." -n <name> --output-format json | jq -r .session_id
```

3. Create `~/.config/claude-sessions/<name>.env` for use by `~/.config/systemd/user/claude@.service`:

```
WORKDIR=/home/claudia/workspace/<repo>
CLAUDE_ARGS=--resume <session-uuid> --remote-control <name>
```

4. Start the service instance using `systemctl --user enable --now claude@<name>`.
````


[^android-only]: Without an iPhone, I can't vouch for any particular iPhone apps.
