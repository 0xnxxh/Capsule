"""Dependency-free parser for the small YAML subset used by Trellis config."""

from __future__ import annotations


def _unquote(value: str) -> str:
    if len(value) >= 2 and value[0] == value[-1] and value[0] in ('"', "'"):
        return value[1:-1]
    return value


def _strip_inline_comment(value: str) -> str:
    in_quote: str | None = None
    for index, character in enumerate(value):
        if in_quote:
            if character == in_quote:
                in_quote = None
            continue
        if character in ('"', "'"):
            in_quote = character
            continue
        if character == "#" and (index == 0 or value[index - 1].isspace()):
            return value[:index]
    return value


def _next_content_line(lines: list[str], start: int) -> tuple[int, str]:
    index = start
    while index < len(lines):
        stripped = lines[index].strip()
        if stripped and not stripped.startswith("#"):
            return index, lines[index]
        index += 1
    return index, ""


def _parse_yaml_block(
    lines: list[str], start: int, minimum_indent: int, target: dict
) -> int:
    index = start
    current_list: list | None = None

    while index < len(lines):
        line = lines[index]
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            index += 1
            continue

        indent = len(line) - len(line.lstrip())
        if indent < minimum_indent:
            break

        if stripped.startswith("- "):
            if current_list is not None:
                current_list.append(_unquote(stripped[2:].strip()))
            index += 1
            continue

        if ":" not in stripped:
            index += 1
            continue

        key, _, value = stripped.partition(":")
        key = key.strip()
        value = _unquote(_strip_inline_comment(value).strip())
        current_list = None

        if value:
            target[key] = value
            index += 1
            continue

        next_index, next_line = _next_content_line(lines, index + 1)
        if next_index >= len(lines):
            target[key] = {}
            index = next_index
        elif next_line.strip().startswith("- "):
            current_list = []
            target[key] = current_list
            index += 1
        else:
            next_indent = len(next_line) - len(next_line.lstrip())
            if next_indent > indent:
                nested: dict = {}
                target[key] = nested
                index = _parse_yaml_block(lines, index + 1, next_indent, nested)
            else:
                target[key] = {}
                index += 1

    return index


def parse_simple_yaml(content: str) -> dict:
    """Parse scalar, list, and nested mapping values from Trellis config."""
    result: dict = {}
    _parse_yaml_block(content.splitlines(), 0, 0, result)
    return result
