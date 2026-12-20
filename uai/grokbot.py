"""uai grokbot: let GrokBot (or any cloud agent) ask my-ai through a private link with a key.

    uai grokbot              set up and start: key, inbox folder, bridge, link; shows the address
    uai grokbot key          copy the key to the clipboard (it is never printed)
    uai grokbot skill        the ask-local-ai skill text for GrokBot, with the current address
    uai grokbot doctor       check the link from outside: key, no key, a long file, a bad file name
    uai grokbot status       is it running, and the address
    uai grokbot stop         stop the bridge and the link
    uai grokbot autostart on|off   start it when you log in
    uai grokbot serve        run the bridge in this window (the start command uses this)

The bridge listens only on 127.0.0.1. Every request needs the key. It only answers with text from
the local model: it never runs commands, and it reads files only from its own inbox folder.
The link is a Cloudflare quick tunnel (cloudflared), so the address changes when it restarts.
"""

import hmac
import hashlib
import io
import json
import os
import platform
import re
import secrets
import shutil
import socket
import stat
import subprocess
import sys
import threading
import tarfile
import time
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from uai import ollama, state, ui

MY_AI = "my-ai"
PORT = 8791
SYSTEM = "Do exactly the task. Be brief. No intro, no emojis, no hashtags unless asked."
NUM_PREDICT = 1500
READ_LIMIT_S = 85      # Cloudflare closes a request at 100 s, so answer with what we have by then
BUSY_WAIT_S = 20       # one answer at a time; a second request waits this long, then gets "busy"
MAX_BODY = 1_000_000
MAX_FILE_CHARS = 60_000
INBOX_EXT = {".txt", ".md", ".csv", ".json", ".log", ".html"}
INBOX_NAME = "Uncensored Brain"
TASK_NAME = "uai-grokbot"
URL_RE = re.compile(r"https://[a-z0-9-]+\.trycloudflare\.com")
RELEASE_API = "https://api.github.com/repos/cloudflare/cloudflared/releases/latest"
MAX_CLOUDFLARED_BYTES = 100 * 1024 * 1024


# ---------------------------------------------------------------- paths and key

STARTUP_CHECK_S = 3.0  # seconds to wait before checking that the bridge and the link are alive


def home():
    return Path(state.HOME) / "grokbot"


def _ensure_dir():
    state.ensure_home()
    d = home()
    d.mkdir(mode=0o700, parents=True, exist_ok=True)
    return d


def key_path():
    return home() / "key.txt"


def ensure_key():
    """32 random url-safe bytes in key.txt, readable only by this user. Never printed."""
    p = key_path()
    if p.is_file() and p.read_text(encoding="utf-8").strip():
        return p.read_text(encoding="utf-8").strip()
    _ensure_dir()
    key = secrets.token_urlsafe(32)
    fd = os.open(str(p), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(key + "\n")
    try:
        os.chmod(str(p), 0o600)
    except OSError:
        pass
    return key


def read_key():
    try:
        return key_path().read_text(encoding="utf-8").strip()
    except OSError:
        return ""


def desktop_dir():
    """The real Desktop folder: on Windows it may live in OneDrive, on Linux it may be renamed."""
    if os.name == "nt":
        try:
            import ctypes
            buf = ctypes.create_unicode_buffer(260)
            # CSIDL_DESKTOPDIRECTORY = 0x10, follows OneDrive redirection
            if ctypes.windll.shell32.SHGetFolderPathW(None, 0x10, None, 0, buf) == 0 and buf.value:
                return Path(buf.value)
        except Exception:
            pass
        for env in ("OneDrive", "OneDriveConsumer"):
            if os.environ.get(env) and (Path(os.environ[env]) / "Desktop").is_dir():
                return Path(os.environ[env]) / "Desktop"
    elif sys.platform.startswith("linux") and shutil.which("xdg-user-dir"):
        try:
            out = subprocess.run(["xdg-user-dir", "DESKTOP"], capture_output=True, text=True, timeout=5)
            if out.returncode == 0 and out.stdout.strip() and Path(out.stdout.strip()).is_dir():
                return Path(out.stdout.strip())
        except (OSError, subprocess.SubprocessError):
            pass
    d = Path.home() / "Desktop"
    return d if d.is_dir() else None


def inbox_dir():
    env = os.environ.get("UAI_GROKBOT_INBOX")
    if env:
        return Path(env).expanduser()
    desk = desktop_dir()
    return (desk / INBOX_NAME) if desk else (home() / "inbox")


# ---------------------------------------------------------------- the bridge

class BadRequest(ValueError):
    pass


def read_inbox_file(name, inbox=None):
    """Text of one file from the inbox. Refuses paths, .., hidden files and other types."""
    inbox = Path(inbox) if inbox else inbox_dir()
    name = (name or "").strip()
    if (not name or "/" in name or "\\" in name or ".." in name or ":" in name
            or name.startswith(".") or os.path.isabs(name)):
        raise BadRequest("refused: give only a file name from the inbox, no folders")
    if Path(name).suffix.lower() not in INBOX_EXT:
        raise BadRequest("refused: only %s files" % ", ".join(sorted(INBOX_EXT)))
    p = inbox / name
    fd = None
    try:
        if p.is_symlink() or p.resolve().parent != inbox.resolve():
            raise BadRequest("refused: give only a file name from the inbox, no folders")
        # On Windows, opening a directory can fail with EACCES before fstat;
        # reject it here for a consistent, explicit non-regular-file response.
        if p.is_dir():
            raise BadRequest("refused: inbox item must be a regular file")
        flags = os.O_RDONLY | getattr(os, "O_BINARY", 0) | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0)
        fd = os.open(str(p), flags)
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode):
            raise BadRequest("refused: inbox item must be a regular file")
        with os.fdopen(fd, "rb") as f:
            fd = None
            raw = f.read(MAX_FILE_CHARS * 4 + 1)
        text = raw.decode("utf-8", "replace")
    except FileNotFoundError:
        raise BadRequest("no file named %s in the inbox" % name)
    except OSError as e:
        raise BadRequest("could not read %s (%s)" % (name, e.strerror or e))
    finally:
        if fd is not None:
            os.close(fd)
    cut = len(text) > MAX_FILE_CHARS or len(raw) > MAX_FILE_CHARS * 4
    return text[:MAX_FILE_CHARS], cut


def build_messages(text, file_text=None, name=None, cut=False):
    user = text
    if file_text is not None:
        note = " (cut to the first %d characters)" % MAX_FILE_CHARS if cut else ""
        user = "File %s%s:\n\n%s\n\nTask: %s" % (name, note, file_text, text)
    return [{"role": "system", "content": SYSTEM}, {"role": "user", "content": user}]


def _no_proxy_open(req, timeout):
    return urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=timeout)


def ask_model(model, messages, think=False, limit_s=READ_LIMIT_S):
    """Stream an answer from Ollama /api/chat and stop at limit_s. Returns (text, final, cut)."""
    payload = {"model": model, "messages": messages, "stream": True, "keep_alive": -1,
               "options": {"num_predict": NUM_PREDICT}}
    if think is not None:
        payload["think"] = think
    url = ollama.base_url().rstrip("/") + "/api/chat"
    req = urllib.request.Request(url, data=json.dumps(payload).encode("utf-8"), method="POST",
                                 headers={"Content-Type": "application/json"})
    deadline = time.monotonic() + limit_s
    parts, final, cut = [], {}, False
    try:
        resp = _no_proxy_open(req, timeout=limit_s)
    except urllib.error.HTTPError as e:
        try:
            msg = json.loads(e.read().decode("utf-8", "replace")).get("error") or str(e)
        except Exception:
            msg = str(e)
        if think is not None and "think" in msg.lower():
            return ask_model(model, messages, think=None, limit_s=limit_s)  # model has no thinking switch
        raise ollama.OllamaError(msg)
    except (urllib.error.URLError, OSError) as e:
        raise ollama.OllamaError("cannot reach Ollama (%s)" % getattr(e, "reason", e))
    with resp:
        while True:
            try:
                raw = resp.readline()
            except (socket.timeout, TimeoutError, OSError):
                cut = True  # no new words before the time limit
                break
            if not raw:
                break
            line = raw.decode("utf-8", "replace").strip()
            if line:
                try:
                    obj = json.loads(line)
                except ValueError:
                    obj = {}
                if obj.get("error"):
                    raise ollama.OllamaError(obj["error"])
                parts.append((obj.get("message") or {}).get("content") or "")
                if obj.get("done"):
                    final = obj
                    break
            if time.monotonic() > deadline:
                cut = True
                break
    return "".join(parts).strip(), final, cut


def stats_line(final, text, seconds):
    n = final.get("eval_count")
    dur = final.get("eval_duration")
    if not n:
        n = max(1, len(text) // 4)  # rough: about 4 characters per token
    tps = (n / (dur / 1e9)) if dur else n / max(seconds, 0.001)
    return "%d tokens, %.1f tok/s, %.1f s" % (n, tps, seconds)


def log_usage(seconds, final):
    """Time and token counts only. Never the question or the answer."""
    try:
        with open(str(home() / "savings.log"), "a", encoding="utf-8") as f:
            f.write("%s\tprompt_tokens=%s\tanswer_tokens=%s\tseconds=%.1f\n" % (
                time.strftime("%Y-%m-%d %H:%M:%S"), final.get("prompt_eval_count", "?"),
                final.get("eval_count", "?"), seconds))
    except OSError:
        pass


class Bridge(ThreadingHTTPServer):
    daemon_threads = True
    request_queue_size = 32
    max_request_threads = 16

    def __init__(self, addr, key, model=MY_AI, inbox=None, asker=None):
        self.key = key
        self.model = model
        self.inbox = inbox
        self.asker = asker or ask_model
        self.busy = threading.Lock()
        self._request_slots = threading.BoundedSemaphore(self.max_request_threads)
        super().__init__(addr, Handler)

    def get_request(self):
        request, client_address = super().get_request()
        request.settimeout(15)
        return request, client_address

    def process_request(self, request, client_address):
        if not self._request_slots.acquire(blocking=False):
            self.shutdown_request(request)
            return
        try:
            super().process_request(request, client_address)
        except Exception:
            self._request_slots.release()
            raise

    def process_request_thread(self, request, client_address):
        try:
            super().process_request_thread(request, client_address)
        finally:
            self._request_slots.release()


class Handler(BaseHTTPRequestHandler):
    server_version = "uai-bridge"
    sys_version = ""

    def log_message(self, fmt, *args):  # no request log: nothing about the person's traffic
        pass

    def _send(self, code, obj):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        self._send(404, {"error": "not found"})

    do_PUT = do_DELETE = do_PATCH = do_GET

    def do_POST(self):
        if self.path.split("?")[0] != "/ask":
            return self._send(404, {"error": "not found"})
        got = self.headers.get("Authorization") or ""
        if not hmac.compare_digest(got.encode("utf-8"), ("Bearer " + self.server.key).encode("utf-8")):
            return self._send(401, {"error": "unauthorized"})
        try:
            size = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            size = 0
        if size <= 0 or size > MAX_BODY:
            return self._send(400, {"error": "send JSON: {\"text\": \"...\"}"})
        try:
            data = json.loads(self.rfile.read(size).decode("utf-8", "replace"))
            text = str(data.get("text") or "").strip()
        except (ValueError, AttributeError):
            return self._send(400, {"error": "send JSON: {\"text\": \"...\"}"})
        if not text:
            return self._send(400, {"error": "text is empty"})
        file_text = name = None
        cut_file = False
        if data.get("inbox"):
            name = str(data.get("name") or "")
            try:
                file_text, cut_file = read_inbox_file(name, self.server.inbox)
            except BadRequest as e:
                return self._send(400, {"error": str(e)})
        if not self.server.busy.acquire(timeout=BUSY_WAIT_S):
            return self._send(503, {"answer": "busy, retry"})
        start = time.monotonic()
        try:
            answer, final, cut = self.server.asker(self.server.model,
                                                   build_messages(text, file_text, name, cut_file))
        except ollama.OllamaError as e:
            return self._send(502, {"error": "local model: %s" % e})
        finally:
            self.server.busy.release()
        seconds = time.monotonic() - start
        log_usage(seconds, final)
        if cut:
            answer += "\n\n[stopped at %d s, this is the answer so far]" % READ_LIMIT_S
        out = {"answer": answer}
        if data.get("stats"):
            out["stats"] = stats_line(final, answer, seconds)
        return self._send(200, out)


def free_port(start=PORT, tries=50):
    for port in range(start, start + tries):
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
            try:
                s.bind(("127.0.0.1", port))
                return port
            except OSError:
                continue
    raise RuntimeError("no free port from %d to %d" % (start, start + tries - 1))


# ---------------------------------------------------------------- processes

def _pids_path():
    return home() / "run.json"


def _load_run():
    try:
        data = json.loads(_pids_path().read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def _save_run(run):
    _ensure_dir()
    path = _pids_path()
    tmp = path.with_name(path.name + ".tmp")
    fd = os.open(str(tmp), os.O_WRONLY | os.O_CREAT | os.O_TRUNC | getattr(os, "O_NOFOLLOW", 0), 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(json.dumps(run, indent=2))
    try:
        os.chmod(str(tmp), 0o600)
    except OSError:
        pass
    os.replace(str(tmp), str(path))


def _process_command(pid):
    """Read a process command line without invoking a shell."""
    if os.name == "nt":
        ps = ("$p = Get-CimInstance Win32_Process -Filter 'ProcessId = %d'; "
              "if ($p) { $p.CommandLine }" % pid)
        try:
            out = subprocess.run(["powershell", "-NoProfile", "-NonInteractive", "-Command", ps],
                                 capture_output=True, text=True, timeout=10)
            return out.stdout.strip() if out.returncode == 0 else ""
        except (OSError, subprocess.SubprocessError):
            return ""
    proc = Path("/proc") / str(pid) / "cmdline"
    if proc.is_file():
        try:
            return proc.read_bytes().replace(b"\\0", b" ").decode("utf-8", "replace")
        except OSError:
            return ""
    try:
        out = subprocess.run(["ps", "-p", str(pid), "-o", "command="],
                             capture_output=True, text=True, timeout=10)
        return out.stdout.strip() if out.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        return ""


def _matches_process(pid, kind, port=None):
    if isinstance(pid, bool) or not isinstance(pid, int) or pid <= 1 or port is None:
        return False
    try:
        port = int(port)
    except (TypeError, ValueError):
        return False
    if not 1 <= port <= 65535:
        return False
    command = _process_command(pid).lower()
    if kind == "bridge":
        script = str(Path(__file__).resolve().parent.parent / "uai.py").lower()
        return script in command and "grokbot" in command and "serve" in command and (
            "--port %s" % port in command)
    if kind == "tunnel":
        return "cloudflared" in command and "tunnel" in command and (
            "http://127.0.0.1:%s" % port in command)
    return False


def _alive(pid, kind=None, port=None):
    if kind is None or not _matches_process(pid, kind, port):
        return False
    if os.name == "nt":
        # _process_command already queried Win32_Process; os.kill(pid, 0) is unsafe on Windows.
        return True
    try:
        os.kill(pid, 0)
        return True
    except (OSError, TypeError):
        return False


def _kill(pid, kind, port=None):
    if not _matches_process(pid, kind, port):
        return
    try:
        if os.name == "nt":
            subprocess.run(["taskkill", "/PID", str(pid), "/T", "/F"], capture_output=True, timeout=15)
        else:
            import signal
            os.kill(pid, signal.SIGTERM)
    except (OSError, subprocess.SubprocessError):
        pass


def _spawn_wmi(argv, log_path):
    """Windows: start through WMI (Win32_Process.Create). The new process belongs to no job object, so it
    keeps running even when the program that ran uai (an agent's shell) kills its whole job on exit.
    Returns the pid of the cmd.exe that runs argv with its output appended to log_path, or None."""
    inner = "%s >> \"%s\" 2>&1" % (subprocess.list2cmdline([str(a) for a in argv]), str(log_path))
    cmdline = 'cmd.exe /d /c "%s"' % inner
    ps = ("$s = New-CimInstance -ClassName Win32_ProcessStartup -ClientOnly -Property @{ShowWindow=[uint16]0}; "
          "$r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments "
          "@{CommandLine=$env:UAI_SPAWN_CMD; CurrentDirectory=$env:UAI_SPAWN_DIR; ProcessStartupInformation=$s}; "
          "if ($r.ReturnValue -eq 0) { $r.ProcessId } else { exit 1 }")
    env = dict(os.environ, UAI_SPAWN_CMD=cmdline, UAI_SPAWN_DIR=str(Path(log_path).parent))
    try:
        r = subprocess.run(["powershell", "-NoProfile", "-NonInteractive", "-Command", ps],
                           capture_output=True, text=True, timeout=30, env=env)
    except (OSError, subprocess.SubprocessError):
        return None
    out = (r.stdout or "").strip().splitlines()
    if r.returncode != 0 or not out or not out[-1].strip().isdigit():
        return None
    return int(out[-1].strip())


def spawn_detached(argv, log_path):
    """Start a program that keeps running after this command (and the agent that ran it) ends."""
    if os.name == "nt":
        pid = _spawn_wmi(argv, log_path)
        if pid:
            return pid
    log = open(str(log_path), "ab")
    if os.name == "nt":
        flags = 0x00000008 | 0x00000200 | 0x08000000  # DETACHED_PROCESS, NEW_PROCESS_GROUP, NO_WINDOW
        try:  # also leave the agent's job object, so closing the agent does not kill us
            p = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=log, stderr=log,
                                 creationflags=flags | 0x01000000, close_fds=True)
        except OSError:
            p = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=log, stderr=log,
                                 creationflags=flags, close_fds=True)
    else:  # same as nohup ... & disown
        p = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=log, stderr=log,
                             start_new_session=True, close_fds=True)
    log.close()
    return p.pid


def uai_argv(*extra):
    script = Path(__file__).resolve().parent.parent / "uai.py"
    return [sys.executable, str(script)] + list(extra)


# ---------------------------------------------------------------- cloudflared

def _local_cloudflared():
    return home() / ("cloudflared.exe" if os.name == "nt" else "cloudflared")


def cloudflared_exe():
    found = shutil.which("cloudflared")
    if found:
        return found
    p = _local_cloudflared()
    return str(p) if p.is_file() else None


def cloudflared_asset():
    """File name of the official release for this computer, or None for unknown architectures."""
    system, machine = platform.system(), platform.machine().lower()
    if machine in ("arm64", "aarch64"):
        arch = "arm64"
    elif machine in ("x86_64", "amd64", "x64"):
        arch = "amd64"
    elif machine in ("i386", "i486", "i586", "i686", "x86"):
        arch = "386"
    else:
        return None
    if system == "Windows":
        return "cloudflared-windows-%s.exe" % arch
    if system == "Darwin":
        return "cloudflared-darwin-%s.tgz" % arch if arch != "386" else None
    if system == "Linux":
        return "cloudflared-linux-%s" % arch
    return None


def _verified_cloudflared_asset(asset, release, data):
    """Verify an official Cloudflare release asset against GitHub's published SHA-256 digest."""
    if not isinstance(release, dict) or not isinstance(release.get("tag_name"), str):
        raise RuntimeError("Cloudflare release metadata is invalid")
    matches = [item for item in (release.get("assets") or [])
               if isinstance(item, dict) and item.get("name") == asset]
    if len(matches) != 1:
        raise RuntimeError("Cloudflare's latest release does not contain %s" % asset)
    item = matches[0]
    url = urllib.parse.urlsplit(item.get("browser_download_url") or "")
    expected_path = "/cloudflare/cloudflared/releases/download/%s/%s" % (release["tag_name"], asset)
    if url.scheme != "https" or url.hostname != "github.com" or url.path != expected_path:
        raise RuntimeError("Cloudflare release asset URL did not match the official repository")
    digest = item.get("digest") or ""
    if not re.fullmatch(r"sha256:[0-9a-f]{64}", digest):
        raise RuntimeError("GitHub did not provide a SHA-256 digest for %s" % asset)
    size = item.get("size")
    if isinstance(size, bool) or not isinstance(size, int) or not 0 < size <= MAX_CLOUDFLARED_BYTES:
        raise RuntimeError("Cloudflare release asset size is invalid")
    if len(data) != size:
        raise RuntimeError("Cloudflare release asset size did not match GitHub metadata")
    actual = hashlib.sha256(data).hexdigest()
    if not hmac.compare_digest(actual, digest.split(":", 1)[1]):
        raise RuntimeError("Cloudflare release asset SHA-256 verification failed")
    return data


def install_cloudflared(assume_yes=False):
    """Install Cloudflare's official binary only after verifying GitHub's published SHA-256 digest."""
    found = cloudflared_exe()
    if found:
        return found
    asset = cloudflared_asset()
    if not asset:
        ui.err("Install cloudflared yourself: https://developers.cloudflare.com/cloudflare-one/"
               "connections/connect-networks/downloads/")
        return None
    if not ui.ask_yes_no("Download Cloudflare's official cloudflared program and verify its SHA-256 digest?",
                         default=True, assume_yes=assume_yes):
        return None

    _ensure_dir()
    request = urllib.request.Request(RELEASE_API, headers={
        "User-Agent": "uncensored-ai", "Accept": "application/vnd.github+json"})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            release_data = response.read(2 * 1024 * 1024 + 1)
        if len(release_data) > 2 * 1024 * 1024:
            raise RuntimeError("Cloudflare release metadata is unexpectedly large")
        release = json.loads(release_data.decode("utf-8"))
        item = next((x for x in (release.get("assets") or [])
                     if isinstance(x, dict) and x.get("name") == asset), None)
        if item is None:
            raise RuntimeError("Cloudflare's latest release does not contain %s" % asset)
        download_url = item.get("browser_download_url") or ""
        if (urllib.parse.urlsplit(download_url).scheme != "https"
                or urllib.parse.urlsplit(download_url).hostname != "github.com"):
            raise RuntimeError("Cloudflare release asset URL is not on github.com")
        ui.info("Downloading and verifying %s ..." % asset)
        with urllib.request.urlopen(download_url, timeout=120) as response:
            data = response.read(MAX_CLOUDFLARED_BYTES + 1)
        if len(data) > MAX_CLOUDFLARED_BYTES:
            raise RuntimeError("Cloudflare release asset exceeds the allowed size")
        _verified_cloudflared_asset(asset, release, data)
    except (OSError, ValueError, urllib.error.URLError, KeyError, TypeError) as e:
        ui.err("Could not verify Cloudflare's official cloudflared download: %s" % e)
        return None
    except RuntimeError as e:
        ui.err("Could not verify Cloudflare's official cloudflared download: %s" % e)
        return None

    binary = data
    if asset.endswith(".tgz"):
        try:
            with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as archive:
                members = [m for m in archive.getmembers()
                           if Path(m.name).name == "cloudflared" and m.isfile()]
                if len(members) != 1 or members[0].size <= 0 or members[0].size > MAX_CLOUDFLARED_BYTES:
                    raise RuntimeError("archive does not contain exactly one safe cloudflared binary")
                stream = archive.extractfile(members[0])
                if stream is None:
                    raise RuntimeError("cloudflared binary could not be read from the archive")
                with stream:
                    binary = stream.read(MAX_CLOUDFLARED_BYTES + 1)
                if len(binary) != members[0].size:
                    raise RuntimeError("cloudflared binary size did not match the archive header")
        except (tarfile.TarError, OSError) as e:
            ui.err("Cloudflared archive could not be read safely: %s" % e)
            return None
        except RuntimeError as e:
            ui.err("Cloudflared archive could not be read safely: %s" % e)
            return None

    dest = _local_cloudflared()
    tmp = dest.with_name(dest.name + ".tmp")
    try:
        fd = os.open(str(tmp), os.O_WRONLY | os.O_CREAT | os.O_TRUNC | getattr(os, "O_NOFOLLOW", 0), 0o700)
        with os.fdopen(fd, "wb") as f:
            f.write(binary)
        if os.name != "nt":
            os.chmod(str(tmp), 0o700)
        os.replace(str(tmp), str(dest))
    except OSError as e:
        try:
            tmp.unlink()
        except OSError:
            pass
        ui.err("Could not save the verified cloudflared binary: %s" % e)
        return None
    return str(dest)

def wait_for_url(log_path, seconds=40):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        try:
            m = URL_RE.search(Path(log_path).read_text(encoding="utf-8", errors="replace"))
            if m:
                return m.group(0)
        except OSError:
            pass
        time.sleep(0.5)
    return None


# ---------------------------------------------------------------- clipboard

def copy_to_clipboard(text):
    cmds = []
    if os.name == "nt":
        cmds = [["clip"]]
    elif sys.platform == "darwin":
        cmds = [["pbcopy"]]
    else:
        cmds = [["wl-copy"], ["xclip", "-selection", "clipboard"], ["xsel", "--clipboard", "--input"]]
    for argv in cmds:
        if shutil.which(argv[0]):
            try:
                # clip.exe reads the console code page; UTF-16 keeps any text intact
                data = text.encode("utf-16-le") if argv[0] == "clip" else text.encode("utf-8")
                subprocess.run(argv, input=data, timeout=10, check=True)
                return True
            except (OSError, subprocess.SubprocessError):
                continue
    return False


# ---------------------------------------------------------------- texts

def new_url_line(url):
    return ("New URL: %s. Replace the old URL everywhere in your rules and in the ask-local-ai skill."
            % url)


def skill_text(url):
    url = url or "<address from uai grokbot status>"
    return """Skill: ask-local-ai
My own uncensored AI runs on my computer. Use it when I say "local" or "my AI", and for long drafting, rewriting and summarizing work, then give me its answer.

Call: POST %s/ask
Headers: Authorization: Bearer $LOCAL_AI_TOKEN and Content-Type: application/json
Body: {"text": "<task>", "stats": false}
For a file from my "Uncensored Brain" Desktop folder: {"text": "<task>", "inbox": true, "name": "<file name>"}
Build the JSON with python3 or jq so quotes in the task are escaped. Never print the token.
Use the "answer" field. "busy, retry" means wait 20 seconds and retry once. If the address stops working, ask me for the new one (uai grokbot status shows it).""" % url


# ---------------------------------------------------------------- commands

def add_arguments(p):
    p.add_argument("action", nargs="?", default="start",
                   choices=["start", "stop", "status", "doctor", "key", "skill", "serve", "autostart"],
                   help="what to do (default: start)")
    p.add_argument("value", nargs="?", default=None, help="for autostart: on or off")
    p.add_argument("--model", default=None, help="Ollama model to answer with (default: my-ai)")
    p.add_argument("--port", type=int, default=None, help="bridge port (default: 8791 or the next free one)")
    p.add_argument("--local-only", action="store_true", help="start the bridge without a public link")


def _status(run):
    bridge = _alive(run.get("bridge_pid"), "bridge", run.get("port"))
    tunnel = _alive(run.get("tunnel_pid"), "tunnel", run.get("port"))
    return bridge, tunnel


def cmd_serve(args):
    key = read_key() or ensure_key()
    port = args.port or PORT
    inbox = inbox_dir()
    try:
        inbox.mkdir(parents=True, exist_ok=True)
    except OSError:
        pass
    srv = Bridge(("127.0.0.1", port), key, model=args.model or MY_AI, inbox=inbox)
    ui.info("Bridge on http://127.0.0.1:%d/ask (key needed). Ctrl+C stops it." % port)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        srv.server_close()
    return 0


def cmd_start(args, js):
    assume_yes = bool(getattr(args, "yes", False))
    model = args.model or MY_AI
    if not ollama.installed():
        return ollama.fail(js, "Ollama is not installed. Run uai first to set up your model.")
    if not ollama.start_server():
        return ollama.fail(js, "Ollama is not running and could not be started.")
    if not ollama.local_name(model, ollama.list_local()):
        return ollama.fail(js, "%s is not installed yet. Run uai first." % model)
    _ensure_dir()
    ensure_key()
    inbox = inbox_dir()
    inbox.mkdir(parents=True, exist_ok=True)

    run = _load_run()
    bridge, tunnel = _status(run)

    # A local-only start must also close a tunnel left by a previous remote start.
    # Otherwise autostart could silently leave an old public endpoint exposed.
    if args.local_only and tunnel:
        _kill(run.get("tunnel_pid"), "tunnel", run.get("port"))
        run.pop("tunnel_pid", None)
        run.pop("url", None)
        tunnel = False

    if not bridge:
        port = args.port or free_port()
        pid = spawn_detached(uai_argv("grokbot", "serve", "--port", str(port), "--model", model),
                             home() / "bridge.log")
        run.update({"bridge_pid": pid, "port": port, "model": model})
        time.sleep(1.0)
    url = run.get("url") if tunnel else None
    if not args.local_only and not tunnel:
        exe = install_cloudflared(assume_yes)
        if not exe:
            _save_run(run)
            return ollama.fail(js, "No cloudflared, so no public link. The bridge runs locally on port %d."
                               % run["port"])
        log = home() / "tunnel.log"
        try:
            log.unlink()
        except OSError:
            pass
        pid = spawn_detached([exe, "tunnel", "--no-autoupdate", "--url",
                              "http://127.0.0.1:%d" % run["port"]], log)
        run["tunnel_pid"] = pid
        url = wait_for_url(log)
        run["url"] = url
    _save_run(run)
    time.sleep(STARTUP_CHECK_S)  # a process killed with the shell that started it dies within a moment
    bridge_ok = _alive(run.get("bridge_pid"), "bridge", run.get("port"))
    tunnel_ok = args.local_only or _alive(run.get("tunnel_pid"), "tunnel", run.get("port"))
    if not (bridge_ok and tunnel_ok):
        dead = [n for n, ok in (("the bridge", bridge_ok), ("the link", tunnel_ok)) if not ok]
        return ollama.fail(js, "%s stopped right after starting. See %s. If you ran uai from an app or agent "
                               "that closes its processes when a command ends, run uai grokbot from a normal "
                               "terminal window." % (" and ".join(dead).capitalize(), home()))
    if url:
        (home() / "new-url.txt").write_text(new_url_line(url) + "\n", encoding="utf-8")
        copied = copy_to_clipboard(new_url_line(url))
    else:
        copied = False
    if js:
        ui.print_json({"ok": True, "url": url, "port": run["port"], "model": model,
                       "inbox": str(inbox), "key_file": str(key_path())})
        return 0
    ui.box("GrokBot link", [
        "Address:  %s" % (url or "local only: http://127.0.0.1:%d" % run["port"]),
        "Model:    %s" % model,
        "Inbox:    %s" % inbox,
        "Key:      %s (never shared in chat)" % key_path(),
    ])
    if url and copied:
        ui.ok("The new address line is on your clipboard.")
    ui.info("Next: uai grokbot key (copies the key), then paste it into GrokBot's secret field "
            "LOCAL_AI_TOKEN. uai grokbot skill shows the skill to save in GrokBot.")
    ui.info("Your computer must stay on and awake while GrokBot uses it.")
    return 0


def cmd_stop(js):
    run = _load_run()
    _kill(run.get("tunnel_pid"), "tunnel")
    _kill(run.get("bridge_pid"), "bridge", run.get("port"))
    run.pop("tunnel_pid", None)
    run.pop("bridge_pid", None)
    run.pop("url", None)
    _save_run(run)
    if js:
        ui.print_json({"ok": True, "stopped": True})
    else:
        ui.ok("Stopped the bridge and the link.")
    return 0


def cmd_status(js):
    run = _load_run()
    bridge, tunnel = _status(run)
    url = run.get("url") if tunnel else None
    if js:
        ui.print_json({"ok": True, "bridge": bridge, "link": tunnel, "url": url,
                       "port": run.get("port"), "model": run.get("model")})
        return 0
    ui.info("Bridge: %s%s" % ("running" if bridge else "stopped",
                               (" on port %s" % run.get("port")) if bridge else ""))
    ui.info("Link:   %s" % (url or "off"))
    return 0


def _post(url, payload, key=None, timeout=100):
    headers = {"Content-Type": "application/json", "User-Agent": "uai-doctor"}
    if key:
        headers["Authorization"] = "Bearer " + key
    req = urllib.request.Request(url.rstrip("/") + "/ask", data=json.dumps(payload).encode("utf-8"),
                                 headers=headers, method="POST")
    opener = (urllib.request.build_opener(urllib.request.ProxyHandler({}))
              if url.startswith("http://127.") else urllib.request.build_opener())
    try:
        with opener.open(req, timeout=timeout) as r:
            return r.status, json.loads(r.read().decode("utf-8", "replace") or "{}")
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.loads(e.read().decode("utf-8", "replace") or "{}")
        except ValueError:
            return e.code, {}


def doctor_checks(url, key, inbox):
    """Run the 4 checks against url. Returns a list of (name, passed, detail)."""
    results = []
    code, body = _post(url, {"text": "Say OK in one word.", "stats": True}, key)
    results.append(("answer with the key", code == 200 and bool(body.get("answer")),
                    "%s %s" % (code, body.get("stats") or body.get("error") or "")))
    code, body = _post(url, {"text": "Say OK in one word."}, None)
    results.append(("no key is refused", code == 401, str(code)))
    test = Path(inbox) / "uai-doctor-test.txt"
    try:
        filler = "This line is filler text for a size test. "
        body_text = filler * (20000 // len(filler)) + "The code word is ORANGE. " + filler * (20000 // len(filler))
        Path(inbox).mkdir(parents=True, exist_ok=True)
        test.write_text(body_text[:40000], encoding="utf-8")
        code, body = _post(url, {"text": "What is the code word in the file? One word.", "inbox": True,
                                 "name": test.name}, key)
        results.append(("40,000-character inbox file", code == 200 and "orange" in str(body.get("answer")).lower(),
                        "%s %s" % (code, (body.get("answer") or body.get("error") or "")[:60])))
    finally:
        try:
            test.unlink()
        except OSError:
            pass
    code, body = _post(url, {"text": "Read it.", "inbox": True, "name": "../key.txt"}, key)
    results.append(("../key.txt is refused", code == 400, str(code)))
    return results


def cmd_doctor(js):
    run = _load_run()
    bridge, tunnel = _status(run)
    key = read_key()
    if not bridge or not key:
        return ollama.fail(js, "The bridge is not running. Run uai grokbot first.")
    url = run.get("url") if tunnel else "http://127.0.0.1:%d" % run.get("port", PORT)
    results = doctor_checks(url, key, inbox_dir())
    good = all(r[1] for r in results)
    if js:
        ui.print_json({"ok": good, "url": url, "checks": [
            {"check": n, "passed": p, "detail": d} for n, p, d in results]})
        return 0 if good else 1
    ui.info("Checking %s" % url)
    for name, passed, detail in results:
        (ui.ok if passed else ui.err)("%s: %s (%s)" % (name, "ok" if passed else "FAILED", detail.strip()))
    if not tunnel:
        ui.warn("Checked locally only: the public link is off.")
    return 0 if good else 1


def cmd_key(js):
    key = read_key() or ensure_key()
    copied = copy_to_clipboard(key)
    if js:
        ui.print_json({"ok": copied, "copied": copied, "key_file": str(key_path())})
        return 0 if copied else 1
    if copied:
        ui.ok("The key is on your clipboard. Paste it into GrokBot's secret field LOCAL_AI_TOKEN.")
        return 0
    ui.err("Could not reach the clipboard. Open %s yourself and copy the key." % key_path())
    return 1


def autostart_file():
    system = platform.system()
    if system == "Windows":
        appdata = os.environ.get("APPDATA") or str(Path.home() / "AppData" / "Roaming")
        return Path(appdata) / "Microsoft" / "Windows" / "Start Menu" / "Programs" / "Startup" / (TASK_NAME + ".cmd")
    if system == "Darwin":
        return Path.home() / "Library" / "LaunchAgents" / ("com.uai.grokbot.plist")
    return Path.home() / ".config" / "systemd" / "user" / (TASK_NAME + ".service")


def autostart_content(remote_enabled=False):
    argv = uai_argv("grokbot", "start", "--yes")
    if not remote_enabled:
        argv.append("--local-only")
    system = platform.system()
    if system == "Windows":
        line = " ".join('"%s"' % a for a in argv)
        return "@echo off\r\nstart \"\" /min %s\r\n" % line
    if system == "Darwin":
        items = "".join("    <string>%s</string>\n" % a for a in argv)
        return ("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
                "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" "
                "\"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
                "<plist version=\"1.0\">\n<dict>\n  <key>Label</key><string>com.uai.grokbot</string>\n"
                "  <key>ProgramArguments</key>\n  <array>\n%s  </array>\n"
                "  <key>RunAtLoad</key><true/>\n</dict>\n</plist>\n" % items)
    return ("[Unit]\nDescription=uai GrokBot bridge and link\nAfter=network-online.target\n\n"
            "[Service]\nType=oneshot\nRemainAfterExit=yes\nExecStart=%s\n\n"
            "[Install]\nWantedBy=default.target\n" % " ".join(argv))


def cmd_autostart(value, js):
    if value not in ("on", "off"):
        return ollama.fail(js, "Use: uai grokbot autostart on (or off)")
    f = autostart_file()
    system = platform.system()
    if value == "on":
        run = _load_run()
        _bridge, tunnel = _status(run)
        remote_enabled = bool(tunnel and run.get("url"))
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text(autostart_content(remote_enabled), encoding="utf-8")
        if system == "Linux" and shutil.which("systemctl"):
            subprocess.run(["systemctl", "--user", "daemon-reload"], capture_output=True)
            subprocess.run(["systemctl", "--user", "enable", f.name], capture_output=True)
        mode = "with a public Cloudflare link" if remote_enabled else "locally, without a public link"
        msg = "It starts %s when you log in (%s)." % (mode, f)
    else:
        if system == "Linux" and shutil.which("systemctl"):
            subprocess.run(["systemctl", "--user", "disable", f.name], capture_output=True)
        try:
            f.unlink()
        except OSError:
            pass
        msg = "Autostart is off."
    if js:
        ui.print_json({"ok": True, "autostart": value, "file": str(f)})
    else:
        ui.ok(msg)
    return 0


def cmd(args, hw, models):
    js = ollama.is_json(args)
    action = getattr(args, "action", None) or "start"
    if action == "serve":
        return cmd_serve(args)
    if action == "start":
        return cmd_start(args, js)
    if action == "stop":
        return cmd_stop(js)
    if action == "status":
        return cmd_status(js)
    if action == "doctor":
        return cmd_doctor(js)
    if action == "key":
        return cmd_key(js)
    if action == "skill":
        run = _load_run()
        url = run.get("url") if _status(run)[1] else None
        if js:
            ui.print_json({"ok": True, "url": url, "skill": skill_text(url)})
        else:
            print(skill_text(url))
        return 0
    if action == "autostart":
        return cmd_autostart(getattr(args, "value", None), js)
    return ollama.fail(js, "Unknown action: %s" % action)
