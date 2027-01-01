# Local Agent

Claude Code session launcher for a local Ollama model. The default tag is `qwen3.5:9b`. The script points Claude Code at loopback for that process only, checks that the model is installed, and leaves the normal tool permission prompts in place.

I wanted to open a folder, give an agent a small job, and see what it actually did. Getting a model to respond was easy. Figuring out why it could sit there for an hour without finishing anything took longer. This is the setup I kept.

## What it does

`./local-agent` starts `claude --bare` with:

- `ANTHROPIC_BASE_URL` set to the local Ollama server (`127.0.0.1:11434` unless `OLLAMA_HOST` is set)
- `ANTHROPIC_AUTH_TOKEN=ollama` (Ollama ignores this placeholder; it is not a personal key)
- `ANTHROPIC_API_KEY` unset so a cloud key in the environment cannot override the local endpoint
- Bedrock, Vertex, and Foundry routing disabled
- every Claude Code model alias set to `LOCAL_MODEL`

`./local-agent doctor` repeats those checks, then asks Claude Code for the exact reply `LOCAL_OK` with tools disabled. A model list alone does not prove that Claude Code can complete a request.

The launcher does not install Ollama, Claude Code, or the model. It does not start a background worker.

## Requirements

- [Ollama](https://ollama.com/download) with the Anthropic-compatible API (Ollama 0.14 or later). This setup was tested with Ollama 0.40.26.
- [Claude Code](https://code.claude.com/docs/en/setup). Tested with Claude Code 2.1.326.
- Bash, Python 3, and curl

Ollama's macOS build is at [ollama.com/download/mac](https://ollama.com/download/mac). The same launcher runs on Linux and on Apple Silicon or Intel Macs. There are no architecture-specific binaries.

## Run it

Open Ollama, then from this folder:

```sh
ollama pull qwen3.5:9b
./local-agent --help
./local-agent --dry-run
./local-agent doctor
```

Look for **LOCAL_OK**. A cold start can take a while. `DOCTOR_TIMEOUT` defaults to 300 seconds.

To use another installed model, copy the exact tag from `ollama list`:

```sh
LOCAL_MODEL=your-tag ./local-agent doctor
LOCAL_MODEL=your-tag ./local-agent
```

If Ollama listens on a non-default address, set `OLLAMA_HOST` the same way the Ollama CLI does, for example `OLLAMA_HOST=127.0.0.1:11435`.

## Example

From this folder, save the launcher path and start in a scratch directory.

```sh
agent="$PWD/local-agent"
mkdir -p ~/agent-practice
cd ~/agent-practice
printf 'tea,20\nbus,40\ntea,15\n' > expenses.csv
"$agent"
```

Try this in the session:

> Read expenses.csv. Write a small Python script that adds expenses by category. Skip empty lines, report malformed rows and never edit the source file. Run it and show me the totals. Add one test for a repeated category.

Check the result yourself. Tea should total 35 and bus 40. Ask it to explain the line that combines repeated entries. If it only describes a solution, ask which file it actually wrote and which test ran.

For a quick task without file access, run this in the same shell after closing the session:

```sh
"$agent" --tools '' -p 'Make a 20-minute revision plan for Python dictionaries. End with one exercise.'
```

## Design decisions

- **`--bare`**. Claude Code's default system prompt is large enough to overflow a small local context window. Bare mode skips hooks, CLAUDE.md, skills, MCP servers, and similar auto-discovery so the local model sees a shorter prompt.
- **Session-only environment**. The script exports variables for the child process. It does not edit shell rc files, so a normal `claude` session still uses your usual backend.
- **Exact model tag**. The doctor compares `LOCAL_MODEL` to the names returned by `/api/tags`. A missing `:latest` suffix is accepted when the installed name uses that default tag.
- **Permission prompts stay on**. The launcher passes `--permission-mode default`. Local inference does not sandbox tools.
- **Loopback by default**. Requests go to `127.0.0.1` rather than `localhost`, which avoids IPv6/IPv4 mismatches when Ollama is bound to IPv4 only. `curl` is called with `--noproxy '*'` so an HTTP proxy cannot intercept the local check.

## What went wrong on my Mac

| Symptom | What helped |
| --- | --- |
| Claude Code warned about an unrecognized model even though Qwen was installed | I checked the exact tag, ran the doctor and confirmed a successful request in Ollama. The warning still appears. Claude Code can overestimate the context window, so keep tasks short and check the actual context with `ollama ps`. |
| A process was running but nothing was finishing | Track the last completed task separately from the last heartbeat. A live process can be waiting for work or blocked on a prerequisite. |
| Repeated BlockingIOError retries | Two processes competed for a lock. Lock only while claiming work or updating shared state. Release it before inference, network requests and tests. Recheck the version before saving a result. |
| Network resets and timeouts | Check the local endpoint separately from downloads. Save progress before retrying, cap retries and check for an existing result before repeating a write. |
| The Mac slept during a long job | After waking, run the doctor and inspect the last saved output before resuming. This launcher runs on demand and doesn't restart jobs in the background. |
| Memory stayed high after closing the session | Check `ollama ps`. When no other app needs the model, run `ollama stop qwen3.5:9b`. |
| The terminal filled with the letter y | I typed `yes` at a shell prompt. That's a command that prints forever. Control-C stops it. Only answer a permission question when the app is actually asking one. |

## Limitations

- Tool use depends on the model. A tag that can answer `LOCAL_OK` can still fail a multi-step edit.
- Context length is whatever Ollama is configured to use. Large repositories need a higher `OLLAMA_CONTEXT_LENGTH`; this launcher does not change that setting.
- `--bare` skips project hooks, MCP servers, and CLAUDE.md. Use a normal Claude Code session when you need those.
- The doctor waits for one fixed reply. It does not measure tokens per second or score coding quality.
- CI runs ShellCheck and smoke tests for `--help`, `--dry-run`, and clean failure paths. It does not download a model or call Claude Code.

## Boundaries

Work in a scratch folder first, read command prompts, and keep secrets outside the workspace. Avoid running in untrusted projects. The launcher does not install services, change system permissions, or bundle a background worker.

## License

MIT. See [LICENSE](LICENSE).
