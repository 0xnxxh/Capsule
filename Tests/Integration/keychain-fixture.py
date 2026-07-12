#!/usr/bin/python3
import json
import os
import pty
import select
import shlex
import subprocess
import sys
import time


SECURITY = "/usr/bin/security"


def query(command):
    output = subprocess.check_output(
        [SECURITY, command, "-d", "user"],
        text=True,
        stderr=subprocess.DEVNULL,
    )
    return shlex.split(output)


def snapshot(path):
    defaults = query("default-keychain")
    if len(defaults) > 1:
        raise RuntimeError("unexpected default keychain output")
    payload = {
        "default": defaults[0] if defaults else None,
        "searchList": query("list-keychains"),
    }
    with open(path, "w", encoding="utf-8") as handle:
        json.dump(payload, handle, sort_keys=True)


def load(path):
    with open(path, encoding="utf-8") as handle:
        payload = json.load(handle)
    if not isinstance(payload.get("searchList"), list):
        raise RuntimeError("invalid keychain snapshot")
    return payload


def configure(snapshot_path, keychain_path):
    password = os.environ.get("CAPSULE_TEMP_KEYCHAIN_PASSWORD")
    if not password:
        raise RuntimeError("missing temporary keychain password")
    snapshot(snapshot_path)
    subprocess.run(
        [SECURITY, "create-keychain", "-p", password, keychain_path],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    subprocess.run(
        [SECURITY, "set-keychain-settings", "-lut", "21600", keychain_path],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    subprocess.run(
        [SECURITY, "unlock-keychain", "-p", password, keychain_path],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    subprocess.run(
        [SECURITY, "list-keychains", "-d", "user", "-s", keychain_path],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    subprocess.run(
        [SECURITY, "default-keychain", "-d", "user", "-s", keychain_path],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


def restore(snapshot_path, keychain_path):
    payload = load(snapshot_path)
    default = payload.get("default")
    if default:
        subprocess.run(
            [SECURITY, "default-keychain", "-d", "user", "-s", default],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    search = payload["searchList"]
    subprocess.run(
        [SECURITY, "list-keychains", "-d", "user", "-s", *search],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    if os.path.exists(keychain_path):
        subprocess.run(
            [SECURITY, "delete-keychain", keychain_path],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    expected = payload
    actual = {
        "default": (query("default-keychain") or [None])[0],
        "searchList": query("list-keychains"),
    }
    if actual != expected:
        raise RuntimeError("keychain default/search-list restoration mismatch")


def authorize(endpoint, account):
    secret = bytearray(sys.stdin.buffer.read())
    try:
        if not secret or b"\n" in secret or not endpoint or not account:
            raise RuntimeError("invalid registry authorization input")
        command = [
            SECURITY,
            "add-internet-password",
            "-a",
            account,
            "-s",
            endpoint,
            "-d",
            "com.apple.container.registry",
            "-T",
            "/usr/local/bin/container",
            "-T",
            "/usr/local/libexec/container/plugins/container-core-images/bin/container-core-images",
            "-w",
        ]
        pid, descriptor = pty.fork()
        if pid == 0:
            os.execv(SECURITY, command)
        prompts = [b"password data for new item:", b"retype password for new item:"]
        output = bytearray()
        next_prompt = 0
        deadline = time.monotonic() + 20
        try:
            while time.monotonic() < deadline:
                completed, status = os.waitpid(pid, os.WNOHANG)
                if completed:
                    if os.waitstatus_to_exitcode(status) != 0 or next_prompt != len(prompts):
                        raise RuntimeError("temporary keychain authorization failed")
                    return
                readable, _, _ = select.select([descriptor], [], [], 0.2)
                if descriptor not in readable:
                    continue
                try:
                    data = os.read(descriptor, 4096)
                except OSError:
                    data = b""
                if not data:
                    continue
                output.extend(data)
                if next_prompt < len(prompts) and prompts[next_prompt] in output:
                    os.write(descriptor, secret + b"\n")
                    output.clear()
                    next_prompt += 1
            os.kill(pid, 15)
            os.waitpid(pid, 0)
            raise RuntimeError("temporary keychain authorization timed out")
        finally:
            os.close(descriptor)
    finally:
        secret[:] = b"\0" * len(secret)


def main():
    action = sys.argv[1]
    if action == "authorize":
        authorize(sys.argv[2], sys.argv[3])
        return
    snapshot_path, keychain_path = sys.argv[2:4]
    if action == "configure":
        configure(snapshot_path, keychain_path)
    elif action == "restore":
        restore(snapshot_path, keychain_path)
    elif action == "snapshot":
        snapshot(snapshot_path)
    else:
        raise RuntimeError("unknown action")


if __name__ == "__main__":
    main()
