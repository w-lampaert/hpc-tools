#!/bin/bash
#SBATCH --job-name=restricted-agent
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=4
#SBATCH --time=04:00:00
#SBATCH --requeue
#SBATCH --signal=B:USR1@600
#SBATCH --open-mode=append
#SBATCH --output=restricted-agent-%j.out
#SBATCH --error=restricted-agent-%j.err

set -euo pipefail
umask 077

: "${SLURM_JOB_ID:?This launcher must run in a Slurm allocation}"
: "${SLURM_TMPDIR:?The site must provide a private per-job temporary directory}"

manifest=/path/to/protected/delegation.toml
ledger=/path/to/protected/delegations.sqlite3
config=${HPC_TOOLS_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/hpc-tools/config.toml}
agent=__HPC_TOOLS_AGENT__
case "$agent" in
    codex|copilot) ;;
    *) echo "Unsupported agent: $agent" >&2; exit 2 ;;
esac
agent_image=/path/to/restricted-"$agent".sif
agent_env_file=/path/to/protected/"$agent".env
prompt_file=/path/to/reviewed-task.md

# The agent environment file must be mode 0600 and outside every bind root.
# The reviewed prompt must also be mode 0600 and outside every bind root.
# Use OPENAI_API_KEY=<key> for Codex or COPILOT_GITHUB_TOKEN=<token> for Copilot.
# Start from the generated task.md and keep the $hpc-delegated-slurm invocation.
hpc-agent-launch \
    --manifest "$manifest" \
    --ledger "$ledger" \
    --config "$config" \
    --profile example \
    --agent-env-file "$agent_env_file" \
    --agent-image "$agent_image" \
    --prompt-file "$prompt_file" \
    -- "${agent}-agent" - &
launcher_pid=$!

forward_requeue() {
    kill -USR1 "$launcher_pid" 2>/dev/null || true
}
forward_termination() {
    kill -TERM "$launcher_pid" 2>/dev/null || true
}
trap forward_requeue USR1
trap forward_termination TERM INT

set +e
while true; do
    wait "$launcher_pid"
    status=$?
    if ! kill -0 "$launcher_pid" 2>/dev/null; then
        break
    fi
done
set -e
exit "$status"
