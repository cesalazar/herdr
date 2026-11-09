#!/usr/bin/env python3
# Print the Claude Code session running in a herdr pane as ANSI text, read
# from its JSONL transcript; exit 2 when the pane runs no Claude session
import glob
import json
import os
import subprocess
import sys

dim = '\x1b[2m'
reset = '\x1b[0m'
# Same as the clamproved rows: prompts in #e6e9f5 behind a bold #fab387
# marker on the theme's #2c4163 userMessageBackground, replies on #2a2438
# behind a bold #b1b9f9 marker
prompt_marker = '\x1b[1;38;2;250;179;135;48;2;44;65;99m'
prompt_text = '\x1b[22;38;2;230;233;245;48;2;44;65;99m'
reply_marker = '\x1b[1;38;2;177;185;249;48;2;42;36;56m'
reply_text = '\x1b[22;39;48;2;42;36;56m'
# Tool output can hold NULs and escapes that break the viewer; keep tab/LF
control_characters = {
    code: None for code in [*range(32), 127] if code not in (9, 10)
}


def clean(text):
    return text.translate(control_characters)


def find_transcript(pane_id):
    command = ['herdr', 'pane', 'process-info', '--pane', pane_id]
    output = subprocess.run(command, capture_output=True, text=True).stdout
    processes = json.loads(output)['result']['process_info']
    processes = processes['foreground_processes']

    for process in processes:
        if process['name'] != 'claude.exe':
            continue

        with open(f"/proc/{process['pid']}/environ", 'rb') as environ:
            variables = dict(
                entry.split('=', 1)
                for entry in environ.read().decode().split('\0')
                if '=' in entry
            )

        config_dir = variables.get(
            'CLAUDE_CONFIG_DIR', os.path.expanduser('~/.claude')
        )
        session_file = f"{config_dir}/sessions/{process['pid']}.json"

        with open(session_file) as session:
            session_id = json.load(session)['sessionId']

        matches = glob.glob(f'{config_dir}/projects/*/{session_id}.jsonl')
        if matches:
            return matches[0]

    return None


def render_prompt(text):
    lines = text.splitlines() or ['']
    padding = f'{prompt_text} {reset}'
    rendered = [f'{prompt_marker} >>> {prompt_text}{lines[0]} {reset}']
    rendered += [f'{prompt_text}     {line} {reset}' for line in lines[1:]]
    return ['', padding, *rendered, padding, '']


def render_command(text):
    def tag(name):
        start = text.find(f'<{name}>')
        end = text.find(f'</{name}>')
        if start == -1 or end == -1:
            return ''
        return text[start + len(name) + 2 : end].strip()

    command = f"{tag('command-name')} {tag('command-args')}".strip()
    padding = f'{prompt_text} {reset}'
    rendered = [f'{prompt_marker} >>> {prompt_text}{command} {reset}']
    stdout = tag('local-command-stdout')
    output = [f'{dim}  ⎿  {line}{reset}' for line in stdout.splitlines()]
    return ['', padding, *rendered, padding, *output, '']


def render_reply(text):
    lines = text.splitlines() or ['']
    padding = f'{reply_text} {reset}'
    rendered = [f'{reply_marker} <<< {reply_text}{lines[0]} {reset}']
    rendered += [f'{reply_text}     {line} {reset}' for line in lines[1:]]
    return ['', padding, *rendered, padding, '']


# Only the conversation: prompts, commands and reply text; thinking, tool
# calls and their results are left out
def render(entry):
    if entry.get('isSidechain') or entry.get('isMeta'):
        return []

    kind = entry.get('type')
    content = entry.get('message', {}).get('content')

    if kind == 'user' and isinstance(content, str):
        if '<command-name>' in content:
            return render_command(content)
        if (entry.get('origin') or {}).get('kind') == 'human':
            return render_prompt(content)
        return []

    if kind == 'assistant':
        return [
            line
            for block in content
            if block['type'] == 'text'
            for line in render_reply(block['text'])
        ]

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
