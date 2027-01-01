# Local Agent for Mac

I wanted to open a folder, give an agent a small job and see what it actually did. Getting a model to respond was easy. Figuring out why it could sit there for an hour without finishing anything took longer.

This is the small setup I kept. Claude Code is the interface. Qwen runs on the Mac through Ollama. The launcher checks the model before starting and leaves the normal tool permission prompts in place.

## Get it running

Install [Ollama](https://ollama.com/download/mac) and [Claude Code](https://code.claude.com/docs/en/setup). Open Ollama. You'll also need Python 3, curl and zsh. In this folder run

```sh
ollama pull qwen3.5:9b
./local-agent doctor
```

Look for **LOCAL_OK**. The check asks Claude Code for a fixed reply with tools disabled. It catches a broken connection that a simple model list would miss. A cold start can take a while.

Tested with Claude Code 2.1.326 and Ollama 0.40.26. To try another installed model, copy its exact tag from `ollama list` and run `LOCAL_MODEL=your-tag ./local-agent doctor`. Set the same variable when starting the agent.

## Give it a real job

From this folder, save the launcher path and start in a scratch directory.

```sh
agent="$PWD/local-agent"
mkdir -p ~/agent-practice
cd ~/agent-practice
printf 'tea,20\nbus,40\ntea,15\n' > expenses.csv
"$agent"
```

Try this in the session

> Read expenses.csv. Write a small Python script that adds expenses by category. Skip empty lines, report malformed rows and never edit the source file. Run it and show me the totals. Add one test for a repeated category.

Check the result yourself. Tea should total 35 and bus 40. Ask it to explain the line that combines repeated entries. If it only describes a solution, ask which file it actually wrote and which test ran.

For a quick task without file access, run this in the same shell after closing the session

```sh
"$agent" --tools '' -p 'Make a 20-minute revision plan for Python dictionaries. End with one exercise.'
```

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

## Boundaries

The launcher points model requests at loopback for this session. The word `ollama` in the launcher is a placeholder, not a personal key. Local inference doesn't isolate the tools. Work in a scratch folder first, read command prompts and keep secrets outside the workspace. Avoid running in untrusted projects. The launcher doesn't install services, change system permissions or bundle a background worker.
