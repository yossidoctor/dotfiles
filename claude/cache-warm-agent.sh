#!/bin/bash
# Idempotent LaunchAgent install — re-runnable on every ./install.
# Starts the sibling cache-warm.sh every 240 seconds; its header carries why
# the interval sits inside its ping band. The job starts under zsh because
# launchd hands it the bare system PATH and zsh reads zshenv, the PATH SoT.
# Stdout is discarded since the script writes its own log; stderr is kept.
# The install itself is mac/launchagent-lib.sh.
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../mac/launchagent-lib.sh"

label="dev.yossidoctor.claude-cache-warm"
script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/cache-warm.sh"

keys=$(cat <<EOF
	<key>ProgramArguments</key>
	<array>
		<string>/bin/zsh</string>
		<string>-c</string>
		<string>exec "$script"</string>
	</array>
	<key>StartInterval</key>
	<integer>240</integer>
	<key>StandardOutPath</key>
	<string>/dev/null</string>
	<key>StandardErrorPath</key>
	<string>$HOME/Library/Logs/claude-cache-warm-agent.log</string>
EOF
)

install_launchagent "$label" "$keys"
