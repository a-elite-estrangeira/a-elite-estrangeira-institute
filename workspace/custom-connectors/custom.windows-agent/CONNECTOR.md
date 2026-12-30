# Windows Agent

- `custom.windows-agent` connects Muse to the Windows HTTP agent on the user's Windows machine over Tailscale HTTPS. It authenticates with the registered `api_key` credential as a bearer header and discovers its own MagicDNS host from the tailnet at call time, so no host value is stored here.

- The helper is `~/workspace/custom-connectors/custom.windows-agent/bin/agent.py`. It sends GET or POST requests through the Tailscale tunnel proxy and reads the POST JSON body from stdin.

- The agent exposes 25 tools for files, terminal commands, processes, search, audit and screen control on the user's machine. Use only the tools the user's task needs, and confirm before destructive or outward actions.

## Connect

- The connection was registered with `credentials.request_api_access` and these details. Reuse them to reconnect:

```json
{
  "provider": "windows-agent",
  "auth_scheme": "api_key",
  "placement": "bearer_header",
  "api_hosts": ["<discovered MagicDNS host>"]
}
```

- Before the first change in a conversation, prove access with a harmless read:

```text
python3 ~/workspace/custom-connectors/custom.windows-agent/bin/agent.py GET /health
```

## Credentials

- The registered connection holds the credential. Helpers import `/opt/muse/skills/custom-connector-setup/bin/dynamic_credentials.py`, which returns an `hsurr:` surrogate and places it where the provider reads the key. Muse swaps in the real credential only on an approved request to a registered host.

- Never put a key, token, password or cookie in this doc, a helper, a command argument, an environment variable or a log. Never ask the user to paste one in chat.

- Keep redirects disabled on authenticated requests.

- On a 401 or 403, check the request first. Confirm that the helper attached the credential, that the host is registered and that the placement and scopes match.

- Only when a request that carried the credential is still rejected, call `credentials.request_api_access` with the details above and `"reconnect": true`.

## Check health and routes

- Read the agent version and tool count. This operation only reads.

```text
python3 ~/workspace/custom-connectors/custom.windows-agent/bin/agent.py GET /health
```

- List every route. This operation only reads.

```text
python3 ~/workspace/custom-connectors/custom.windows-agent/bin/agent.py GET /routes
```


## Call a tool

- POST to `/<tool>` with a JSON object body on stdin. Pass the body through the exec tool stdin field so file content and commands stay out of command arguments.

```text
python3 ~/workspace/custom-connectors/custom.windows-agent/bin/agent.py POST /list_directory
```

- Example stdin for that command:

```json
{"path": "D:\Project"}
```

- Verified tools include `list_directory` with a `path` field. It returns `ok`, `path` and `entries` with name, type, size and modified time.

- Other tools from the agent source, untested through this connector, include `read_file`, `write_file`, `edit_file`, `create_directory`, `move_file`, `delete_path`, `search_files`, `get_file_info`, `execute_command`, `list_processes`, `kill_process`, `clean_temp`, `index_files`, `search_index`, `verify_audit`, `capture_baseline`, `check_baseline`, `sniff_log`, `screenshot`, `ui_elements`, `click`, `type_text`, `press_key` and `find_template`.

- Read the agent source the user supplied before using an untested tool, so field names match.

## Recover from errors

- A 401 `unauthorized` response means the request carried no credential or the wrong one. Check the helper and registered host before reconnecting.

- A connection failure usually means the Windows machine or agent is offline, or this VM is not on the tailnet. Check `/opt/hatch/bin/tailscale status` and ask the user to start the agent.

- After a failed or timed-out change, check the current state with a read before trying again, because the first request may have completed.

## Limits

- File reads cap at 1 MB, command output caps per stream, and commands time out at 120 seconds, per the agent source.

- The agent runs with administrator permissions on the user's machine. Treat write, delete, execute and screen tools as consequential and stay inside the user's request.

## Related skills

- Use `muse.skill_search` to find other skills and `muse.connector_search` to find other connectors.

## Serve

- One file, two roles: `agent.py serve` starts the agent server with the 25 machine tools on port 8742, bound to loopback and the tailnet address it discovers at startup; `agent.py GET|POST /<tool>` is the client.
- The server token is created on first start under the agent home and shown in its terminal. No host, token or machine value lives in this repository.
