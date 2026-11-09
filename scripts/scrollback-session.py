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
bold = '\x1b[1m'
green = '\x1b[32m'
# Same as the clamproved prompt row: bold #7c2d12 marker, #181826 text on
# the theme's #89b4fa userMessageBackground
prompt_marker = '\x1b[1;38;2;124;45;18;48;2;137;180;250m'
prompt_text = '\x1b[22;38;2;24;24;38;48;2;137;180;250m'
result_lines_shown = 10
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


def tool_summary(tool_input):
    for key in ('command', 'file_path', 'pattern', 'skill', 'description'):
        if key in tool_input:
            return str(tool_input[key]).splitlines()[0]

    return ''


def result_text(content):
    if isinstance(content, str):
        return content

    parts = []
    for block in content or []:
        if block.get('type') == 'text':
            parts.append(block['text'])
        elif block.get('type') == 'image':
            parts.append('[image]')

    return '\n'.join(parts)


def render_prompt(text):
    lines = text.splitlines() or ['']
    rendered = [f'{prompt_marker} >>> {prompt_text}{lines[0]} {reset}']
    rendered += [f'{prompt_text}     {line} {reset}' for line in lines[1:]]
    return ['', *rendered, '']


def render_command(text):
    def tag(name):
        start = text.find(f'<{name}>')
        end = text.find(f'</{name}>')
        if start == -1 or end == -1:
            return ''
        return text[start + len(name) + 2 : end].strip()

    command = f"{tag('command-name')} {tag('command-args')}".strip()
    rendered = [f'{prompt_marker} >>> {prompt_text}{command} {reset}']
    stdout = tag('local-command-stdout')
    rendered += [f'{dim}  ⎿  {line}{reset}' for line in stdout.splitlines()]
    return ['', *rendered, '']


def render_result(content):
    lines = result_text(content).splitlines()
    shown = [
        f"{dim}{'  ⎿  ' if index == 0 else '     '}{line}{reset}"
        for index, line in enumerate(lines[:result_lines_shown])
    ]
    hidden = len(lines) - result_lines_shown

    if hidden > 0:
        shown.append(f'{dim}     … +{hidden} lines{reset}')

    return shown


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

    if kind == 'user':
        return [
            line
            for block in content
            if block.get('type') == 'tool_result'
            for line in render_result(block.get('content'))
        ]

    if kind == 'assistant':
        lines = []
        for block in content:
            if block['type'] == 'text':
                text_lines = block['text'].splitlines() or ['']
                lines += ['', f'● {text_lines[0]}']
                lines += [f'  {line}' for line in text_lines[1:]]
            elif block['type'] == 'tool_use':
                summary = tool_summary(block.get('input') or {})
                lines += [f"{green}●{reset} {bold}{block['name']}{reset}"
                          f'({summary})']
        return lines

    if kind == 'system' and entry.get('subtype') == 'turn_duration':
        seconds = round(entry.get('durationMs', 0) / 1000)
        return [f'{dim}✻ Took {seconds}s{reset}']

    return []


if __name__ == '__main__':
    try:
        transcript = find_transcript(sys.argv[1])
    except (OSError, ValueError, KeyError):
        transcript = None

    if not transcript:
        sys.exit(2)

    with open(transcript) as lines:
        for raw in lines:
            entry = json.loads(raw, object_hook=lambda value: {
                key: clean(item) if isinstance(item, str) else item
                for key, item in value.items()
            })
            for line in render(entry):
                print(line)
