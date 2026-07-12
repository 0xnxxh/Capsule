#!/usr/bin/python3
import base64
import hashlib
import json
import os
import re
import sys
import threading
import urllib.parse
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Store:
    def __init__(self, root):
        self.root = root
        self.blobs = {}
        self.manifests = {}
        self.uploads = {}
        self.lock = threading.Lock()

    def persist(self):
        payload = {
            "blobs": sorted(self.blobs),
            "manifests": sorted(f"{name}:{ref}" for name, ref in self.manifests),
            "uploads": sorted(self.uploads),
        }
        with open(os.path.join(self.root, "inventory.json"), "w", encoding="utf-8") as handle:
            json.dump(payload, handle, sort_keys=True)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    store = None
    authorization = None

    def log_message(self, format, *args):
        return

    def do_GET(self):
        if not self.authorized():
            return
        self.handle_read(False)

    def do_HEAD(self):
        if not self.authorized():
            return
        self.handle_read(True)

    def do_POST(self):
        if not self.authorized():
            return
        parsed = urllib.parse.urlparse(self.path)
        match = re.fullmatch(r"/v2/(.+)/blobs/uploads/?", parsed.path)
        if not match:
            self.error_response(404, "NAME_UNKNOWN")
            return
        upload_id = str(uuid.uuid4())
        with self.store.lock:
            self.store.uploads[upload_id] = bytearray()
            self.store.persist()
        self.send_response(202)
        self.send_header("Location", f"/v2/{match.group(1)}/blobs/uploads/{upload_id}")
        self.send_header("Docker-Upload-UUID", upload_id)
        self.send_header("Range", "0-0")
        self.finish_empty()

    def do_PATCH(self):
        if not self.authorized():
            return
        parsed = urllib.parse.urlparse(self.path)
        match = re.fullmatch(r"/v2/(.+)/blobs/uploads/([^/]+)", parsed.path)
        if not match:
            self.error_response(404, "BLOB_UPLOAD_UNKNOWN")
            return
        data = self.read_body()
        upload_id = match.group(2)
        with self.store.lock:
            upload = self.store.uploads.get(upload_id)
            if upload is None:
                self.error_response(404, "BLOB_UPLOAD_UNKNOWN")
                return
            upload.extend(data)
            length = len(upload)
        self.send_response(202)
        self.send_header("Location", self.path)
        self.send_header("Docker-Upload-UUID", upload_id)
        self.send_header("Range", f"0-{max(length - 1, 0)}")
        self.finish_empty()

    def do_PUT(self):
        if not self.authorized():
            return
        parsed = urllib.parse.urlparse(self.path)
        upload = re.fullmatch(r"/v2/(.+)/blobs/uploads/([^/]+)", parsed.path)
        if upload:
            self.finish_upload(upload.group(1), upload.group(2), parsed)
            return
        manifest = re.fullmatch(r"/v2/(.+)/manifests/([^/]+)", parsed.path)
        if manifest:
            self.put_manifest(manifest.group(1), manifest.group(2))
            return
        self.error_response(404, "NAME_UNKNOWN")

    def do_DELETE(self):
        if not self.authorized():
            return
        parsed = urllib.parse.urlparse(self.path)
        manifest = re.fullmatch(r"/v2/(.+)/manifests/([^/]+)", parsed.path)
        if not manifest:
            self.error_response(404, "NAME_UNKNOWN")
            return
        with self.store.lock:
            self.store.manifests.pop((manifest.group(1), manifest.group(2)), None)
            self.store.persist()
        self.send_response(202)
        self.finish_empty()

    def handle_read(self, head):
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path in ("/v2", "/v2/"):
            self.send_response(200)
            self.send_header("Docker-Distribution-API-Version", "registry/2.0")
            self.finish_empty()
            return
        blob = re.fullmatch(r"/v2/(.+)/blobs/(sha256:[0-9a-f]+)", parsed.path)
        if blob:
            with self.store.lock:
                data = self.store.blobs.get(blob.group(2))
            if data is None:
                self.error_response(404, "BLOB_UNKNOWN")
                return
            self.data_response(200, data, "application/octet-stream", blob.group(2), head)
            return
        manifest = re.fullmatch(r"/v2/(.+)/manifests/([^/]+)", parsed.path)
        if manifest:
            with self.store.lock:
                value = self.store.manifests.get((manifest.group(1), manifest.group(2)))
            if value is None:
                self.error_response(404, "MANIFEST_UNKNOWN")
                return
            data, media_type, digest = value
            self.data_response(200, data, media_type, digest, head)
            return
        self.error_response(404, "NAME_UNKNOWN")

    def authorized(self):
        if self.authorization is None:
            return True
        if self.headers.get("Authorization") == self.authorization:
            return True
        self.send_response(401)
        self.send_header("WWW-Authenticate", 'Basic realm="capsule-gate7"')
        self.send_header("Content-Length", "0")
        self.end_headers()
        return False

    def finish_upload(self, name, upload_id, parsed):
        values = urllib.parse.parse_qs(parsed.query)
        digest = values.get("digest", [None])[0]
        data = self.read_body()
        with self.store.lock:
            upload = self.store.uploads.pop(upload_id, None)
            if upload is None:
                self.error_response(404, "BLOB_UPLOAD_UNKNOWN")
                return
            upload.extend(data)
            payload = bytes(upload)
            actual = "sha256:" + hashlib.sha256(payload).hexdigest()
            if digest != actual:
                self.error_response(400, "DIGEST_INVALID")
                return
            self.store.blobs[digest] = payload
            self.store.persist()
        self.send_response(201)
        self.send_header("Location", f"/v2/{name}/blobs/{digest}")
        self.send_header("Docker-Content-Digest", digest)
        self.finish_empty()

    def put_manifest(self, name, reference):
        data = self.read_body()
        digest = "sha256:" + hashlib.sha256(data).hexdigest()
        media_type = self.headers.get(
            "Content-Type", "application/vnd.oci.image.manifest.v1+json"
        ).split(";", 1)[0]
        with self.store.lock:
            value = (data, media_type, digest)
            self.store.manifests[(name, reference)] = value
            self.store.manifests[(name, digest)] = value
            self.store.persist()
        self.send_response(201)
        self.send_header("Location", f"/v2/{name}/manifests/{digest}")
        self.send_header("Docker-Content-Digest", digest)
        self.finish_empty()

    def read_body(self):
        if self.headers.get("Transfer-Encoding", "").lower() == "chunked":
            chunks = bytearray()
            while True:
                size_line = self.rfile.readline().split(b";", 1)[0].strip()
                size = int(size_line, 16)
                if size == 0:
                    self.rfile.readline()
                    break
                chunks.extend(self.rfile.read(size))
                self.rfile.read(2)
            return bytes(chunks)
        length = int(self.headers.get("Content-Length", "0"))
        return self.rfile.read(length) if length else b""

    def data_response(self, status, data, media_type, digest, head):
        self.send_response(status)
        self.send_header("Content-Type", media_type)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Docker-Content-Digest", digest)
        self.send_header("Docker-Distribution-API-Version", "registry/2.0")
        self.end_headers()
        if not head:
            self.wfile.write(data)

    def finish_empty(self):
        self.send_header("Content-Length", "0")
        self.send_header("Docker-Distribution-API-Version", "registry/2.0")
        self.end_headers()

    def error_response(self, status, code):
        data = json.dumps({"errors": [{"code": code, "message": code}]}).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


def main():
    if len(sys.argv) not in (3, 5):
        raise SystemExit("usage: local-registry-fixture.py root port-file [username password-file]")
    root, port_file = sys.argv[1:3]
    if len(sys.argv) == 5:
        username, password_file = sys.argv[3:5]
        if password_file == "-":
            password = sys.stdin.readline().strip()
        else:
            with open(password_file, "r", encoding="utf-8") as handle:
                password = handle.read().strip()
        if not username or not password:
            raise SystemExit("registry credentials must not be empty")
        token = base64.b64encode(f"{username}:{password}".encode()).decode()
        Handler.authorization = f"Basic {token}"
    os.makedirs(root, exist_ok=True)
    Handler.store = Store(root)
    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    with open(port_file, "w", encoding="utf-8") as handle:
        handle.write(str(server.server_port))
    server.serve_forever()


if __name__ == "__main__":
    main()
