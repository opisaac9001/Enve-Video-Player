#!/usr/bin/env python3
import argparse
import json
import socket
import ssl
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse

requests = []
lock = threading.Lock()
chunk = bytes(range(256)) * 256

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_args):
        pass

    def do_GET(self):
        path = urlparse(self.path).path
        if path == '/state':
            with lock:
                data = json.dumps(requests).encode()
            self.send_response(200)
            self.send_header('Content-Length', str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            return
        if path.endswith('/Download') or path.startswith('/file/'):
            with lock:
                count = sum(r['path'] == path for r in requests)
                record = {'path': path, 'range': self.headers.get('Range'), 'tls': isinstance(self.connection, ssl.SSLSocket), 'completed': False}
                requests.append(record)
            if 'denied' in path or ('retry' in path and count == 0):
                self.send_response(403 if 'denied' in path else 503)
                self.send_header('Content-Length', '0')
                self.end_headers()
                return
            size = (32 if 'background' in path or 'relaunch' in path else 1) * 1024 * 1024
            start = int(self.headers.get('Range', 'bytes=0-').split('=')[-1].split('-')[0])
            self.send_response(206 if start else 200)
            self.send_header('Accept-Ranges', 'bytes')
            self.send_header('ETag', '"enve-download-fixture"')
            self.send_header('Last-Modified', 'Mon, 01 Jan 2024 00:00:00 GMT')
            self.send_header('Content-Length', str(size - start))
            self.send_header('Content-Disposition', 'attachment; filename="fixture.mp4"')
            if start:
                self.send_header('Content-Range', f'bytes {start}-{size-1}/{size}')
            self.end_headers()
            try:
                for offset in range(start, size, len(chunk)):
                    self.wfile.write(chunk[:min(len(chunk), size - offset)])
                    self.wfile.flush()
                    if 'partial' in path and count == 0 and offset >= 262144:
                        self.connection.shutdown(socket.SHUT_RDWR)
                        return
                    if not (start > 0 and path.startswith('/file/background-handoff-')):
                        time.sleep(0.05 if size > 1024 * 1024 else 0.005)
                with lock:
                    record['completed'] = True
            except (BrokenPipeError, ConnectionResetError, OSError):
                pass
            return
        self.send_response(200)
        data = b'{"Items":[],"TotalRecordCount":0}'
        self.send_header('Content-Length', str(len(data)))
        self.send_header('Content-Type', 'application/json')
        self.end_headers()
        self.wfile.write(data)

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--certificate', required=True)
    parser.add_argument('--key', required=True)
    args = parser.parse_args()
    plain = ThreadingHTTPServer(('127.0.0.1', 57871), Handler)
    secure = ThreadingHTTPServer(('127.0.0.1', 57872), Handler)
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.load_cert_chain(args.certificate, args.key)
    secure.socket = tls.wrap_socket(secure.socket, server_side=True)
    threading.Thread(target=secure.serve_forever, daemon=True).start()
    plain.serve_forever()
