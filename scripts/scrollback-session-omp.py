#!/usr/bin/env python3
# Print the omp session running in a herdr pane as ANSI text, read from its
# JSONL session file; exit 2 when the pane runs no omp session.
# Only the conversation: user prompts and assistant reply text; thinking,
# tool calls and their results are left out.
import json
import os
import re
import subprocess
import sys

reset = '\x1b[0m'
# The omp theme (clamproved): prompts in #e6e7f0 on the #3d4c6e user band,
# replies in #e6e7f0 with no background, both behind a bold #fab387 marker
prompt_marker = '\x1b[1;38;2;250;179;135;48;2;61;76;110m'
prompt_text = '\x1b[22;38;2;230;231;240;48;2;61;76;110m'
reply_marker = '\x1b[1;38;2;250;179;135m'
reply_text = '\x1b[22;38;2;230;231;240m'
# Tool output can hold NULs and escapes that break the viewer; keep tab/LF
control_characters = {
    code: None for code in [*range(32), 127] if code not in (9, 10)
}

# Space-separated markers, same MARKERS config as scrollback-nvim.sh:
# first is the prompt marker, second the reply marker
MARKERS = os.environ.get('MARKERS', '>>> <<<').split()
USER_MARKER = MARKERS[0] if len(MARKERS) > 0 else '>>>'
AGENT_MARKER = MARKERS[1] if len(MARKERS) > 1 else '<<<'


def clean(text):
    return text.translate(control_characters)


def session_cwd(path):
    # The session entry sits near the top of the JSONL; read until it shows
    with open(path) as lines:
        for raw in lines:
            try:
                entry = json.loads(raw)
            except json.JSONDecodeError:
                continue
            if entry.get('type') == 'session':
                return entry.get('cwd')
            if entry.get('type') == 'message':
                break  # session entry always precedes messages
    return None


def find_transcript(pane_id):
    command = ['herdr', 'pane', 'process-info', '--pane', pane_id]
    output = subprocess.run(command, capture_output=True, text=True).stdout
    processes = json.loads(output)['result']['process_info']
    processes = processes['foreground_processes']

    for process in processes:
        if process['name'] != 'omp':
            continue

        # The omp TUI carries no PI_* env vars (PI_SESSION_FILE is only
        # injected into tool-spawned shells), so match the pane's cwd against
        # each session file's own session entry; the newest match wins
        pane_cwd = process.get('cwd')
        if not pane_cwd:
            return None

        agent_dir = os.environ.get('PI_CODING_AGENT_DIR')
        roots = [f'{agent_dir}/sessions'] if agent_dir else []
        roots.append(os.path.expanduser('~/.omp/agent/sessions'))

        newest = None
        for root in roots:
            if not os.path.isdir(root):
                continue
            for dirpath, _, filenames in os.walk(root):
                for filename in filenames:
                    if not filename.endswith('.jsonl'):
                        continue
                    path = os.path.join(dirpath, filename)
                    if session_cwd(path) != pane_cwd:
                        continue
                    if newest is None or os.path.getmtime(path) > os.path.getmtime(newest):
                        newest = path
            if newest:
                break
        return newest

    return None


def text_blocks(content):
    if not isinstance(content, list):
        return []
    return [block['text'] for block in content if block.get('type') == 'text']


def strip_stored_prefix(text):
    # The extension writes the prompt marker into the message for real, each
    # leading ">" backslash-escaped against markdown (\>\>\>); undo that, then
    # drop any stored marker — escaped, bare, or absent — since the renderer
    # adds its own
    stripped = text.lstrip()
    stripped = re.sub(
        r'^(?:\\>)+', lambda match: match.group(0).replace('\\', ''), stripped
    )
    if stripped.startswith(USER_MARKER):
        stripped = stripped[len(USER_MARKER):].lstrip()
    return stripped


def render_prompt(text):
    text = strip_stored_prefix(text)
    lines = text.splitlines() or ['']
    padding = f'{prompt_text} {reset}'
    rendered = [f'{prompt_marker} {USER_MARKER} {prompt_text}{lines[0]} {reset}']
    rendered += [f'{prompt_text}     {line} {reset}' for line in lines[1:]]
    return ['', padding, *rendered, padding, '']


def render_reply(text):
    lines = text.splitlines() or ['']
    padding = f'{reply_text} {reset}'
    rendered = [f'{reply_marker} {AGENT_MARKER} {reply_text}{lines[0]} {reset}']
    rendered += [f'{reply_text}     {line} {reset}' for line in lines[1:]]
    return ['', padding, *rendered, padding, '']


# Only the conversation: prompts and reply text; thinking, tool calls,
# results, custom and developer noise are left out
def render(entry):
    if entry.get('type') != 'message':
        return []

    message = entry.get('message', {})
    role = message.get('role')

    if role == 'user':
        return [line for text in text_blocks(message.get('content'))
                for line in render_prompt(text)]

    if role == 'assistant':
        return [line for text in text_blocks(message.get('content'))
                for line in render_reply(text)]

    return []


if __name__ == '__main__':
    try:
        transcript = find_transcript(sys.argv[1])
    except (OSError, ValueError, KeyError):
        transcript = None

    if not transcript:
        sys.exit(2)

    # Neighbouring blocks each bring a blank line; print one between them
    was_blank = True
    with open(transcript) as lines:
        for raw in lines:
            entry = json.loads(raw, object_hook=lambda value: {
                key: clean(item) if isinstance(item, str) else item
                for key, item in value.items()
            })
            for line in render(entry):
                if line or not was_blank:
                    print(line)
                was_blank = not line
