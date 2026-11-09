#!/usr/bin/env python3
# Print a herdr pane's whole scrollback with colours, paging its viewport
# because `herdr pane read` stops at 1000 rows
import json
import os
import re
import socket
import sys

socket_path = os.path.expanduser("~/.config/herdr/herdr.sock")
sgr_sequence = re.compile(r"\x1b\[[0-9;]*m")
anchor_length = 40


def call(method, params):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
        connection.connect(socket_path)
        request = {"id": "scrollback-dump", "method": method, "params": params}
        connection.sendall((json.dumps(request) + "\n").encode())

        response = b""
        while not response.endswith(b"\n"):
            chunk = connection.recv(1 << 20)
            if not chunk:
                break
            response += chunk

    return json.loads(response)["result"]


def scroll_to(pane_id, offset):
    call("pane.scroll", {"pane_id": pane_id, "offset_from_bottom": offset})


def read_viewport(pane_id):
    params = {"pane_id": pane_id, "source": "visible", "format": "ansi"}
    return call("pane.read", params)["read"]["text"].split("\r\n")


def dump(pane_id):
    scroll = call("pane.get", {"pane_id": pane_id})["pane"]["scroll"]
    top_offset = scroll["max_offset_from_bottom"]
    total = top_offset + scroll["viewport_rows"]
    rows = []

    try:
        while True:
            offset = max(top_offset - len(rows), 0)
            scroll_to(pane_id, offset)
            viewport = read_viewport(pane_id)
            first_row = top_offset - offset
            new_rows = viewport[len(rows) - first_row :]

            if not new_rows:
                break

            rows.extend(new_rows)
            sys.stderr.write(f"\rReading scrollback: {len(rows)}/{total} rows")

            if offset == 0:
                break
    finally:
        scroll_to(pane_id, scroll["offset_from_bottom"])

    if scroll["offset_from_bottom"] == 0:
        return rows, None

    viewport_top = top_offset - scroll["offset_from_bottom"]
    return rows, (viewport_top, scroll["viewport_rows"])


# Wrapping changes line numbers in the viewer, so the scrolled-to screen is
# found again by text: the first distinctive row on it, and how many times
# that text appears above
def write_anchor(rows, viewport, path):
    viewport_top, viewport_rows = viewport
    plain_rows = [sgr_sequence.sub("", row).strip() for row in rows]
    candidates = range(
        viewport_top, min(viewport_top + viewport_rows, len(rows))
    )
    anchor_row = next(
        (index for index in candidates if len(plain_rows[index]) >= 8), None
    )
    anchor = {"viewport_line": viewport_top + 1}

    if anchor_row is not None:
        needle = plain_rows[anchor_row][:anchor_length]
        anchor["needle"] = needle
        anchor["occurrence"] = sum(
            row.count(needle) for row in plain_rows[:anchor_row]
        )
        anchor["rows_above"] = anchor_row - viewport_top

    with open(path, "w") as anchor_file:
        json.dump(anchor, anchor_file)


# Line N of the dump is row N-1 from the top; new output since only adds
# rows below, so the offset is taken from the pane's current size
def scroll_to_line(pane_id, line):
    scroll = call("pane.get", {"pane_id": pane_id})["pane"]["scroll"]
    offset = scroll["max_offset_from_bottom"] - (line - 1)
    scroll_to(pane_id, min(max(offset, 0), scroll["max_offset_from_bottom"]))


if __name__ == "__main__":
    if sys.argv[2:3] == ["--scroll-to-line"]:
        scroll_to_line(sys.argv[1], int(sys.argv[3]))
        sys.exit()

    rows, viewport = dump(sys.argv[1])
    sys.stdout.write("\n".join(rows) + "\n")

    anchor_path = os.environ.get("SCROLLBACK_ANCHOR")
    if anchor_path and viewport:
        write_anchor(rows, viewport, anchor_path)
