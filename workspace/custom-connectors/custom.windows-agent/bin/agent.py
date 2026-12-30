
import base64
import hashlib
import json
import os
import re
import secrets
import shutil
import sqlite3
import struct
import subprocess
import sys
import threading
import time
import zlib
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

PORT = int(os.environ.get("WINDOWS_AGENT_PORT", "8742"))
VERSION = "2.3"
MAX_COMMAND = 65536
MAX_OUTPUT = 200000
MAX_STREAM = 65536
MAX_READ = 1024 * 1024
MAX_RESULTS = 200
TIMEOUT_SECONDS = 120

AGENT_HOME = Path(
    os.environ.get(
        "WINDOWS_AGENT_HOME",
        os.path.join(
            os.environ.get("LOCALAPPDATA", str(Path.home() / "AppData" / "Local")),
            "windows-agent",
        ),
    )
)
TOKEN_FILE = AGENT_HOME / "token"
AUDIT_FILE = AGENT_HOME / "audit.jsonl"
BASELINE_FILE = AGENT_HOME / "baseline.json"
INDEX_DB = AGENT_HOME / "index.db"
TOKEN = ""


def load_or_create_token():
    AGENT_HOME.mkdir(parents=True, exist_ok=True)
    try:
        token = TOKEN_FILE.read_text(encoding="utf-8").strip()
    except OSError:
        token = ""
    if len(token) < 20:
        token = "windows_" + secrets.token_urlsafe(32)
        TOKEN_FILE.write_text(token, encoding="utf-8")
        try:
            os.chmod(TOKEN_FILE, 0o600)
        except OSError:
            pass
    print("TOKEN (windows-agent, mostrado a cada inicio):")
    print(token)
    return token


def tailnet_ip():
    """Resolve o IP da tailnet na inicializacao (IP dinamico)."""
    candidates = [
        [r"C:\Program Files\Tailscale\tailscale.exe", "ip", "-4"],
        ["tailscale", "ip", "-4"],
    ]
    for cmd in candidates:
        try:
            out = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
        except (OSError, subprocess.SubprocessError):
            continue
        for line in (out.stdout or "").splitlines():
            line = line.strip()
            if line.startswith("100."):
                return line
    return ""


def _audit(tool, args, ok):
    """Grava uma linha JSONL com cadeia de hashes. Conteudo nao vai pro log."""
    try:
        prev = "0" * 64
        if AUDIT_FILE.exists():
            with open(AUDIT_FILE, "rb") as fh:
                fh.seek(0, os.SEEK_END)
                size = fh.tell()
                fh.seek(max(0, size - 8192))
                lines = fh.read().decode("utf-8", "replace").strip().splitlines()
                if lines:
                    try:
                        prev = json.loads(lines[-1]).get("hash", prev)
                    except ValueError:
                        pass
        summary = {}
        for key in ("path", "root", "command", "query", "pid", "pattern"):
            if key in args and isinstance(args[key], (str, int)):
                value = str(args[key])
                summary[key] = value[:200]
        record = {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "tool": tool,
            "args": summary,
            "ok": bool(ok),
            "prev_hash": prev,
        }
        payload = json.dumps(record, sort_keys=True, ensure_ascii=False)
        record["hash"] = hashlib.sha256((prev + payload).encode("utf-8")).hexdigest()
        with open(AUDIT_FILE, "a", encoding="utf-8") as fh:
            fh.write(json.dumps(record, ensure_ascii=False) + "\n")
    except OSError:
        pass


def _err(message):
    return {"ok": False, "error": message}


def _run_powershell(script, timeout=TIMEOUT_SECONDS):
    """Roda um trecho PowerShell e devolve (exit_code, stdout, stderr)."""
    try:
        proc = subprocess.run(
            ["powershell", "-NoLogo", "-NoProfile", "-Command", script],
            capture_output=True,
            text=True,
            errors="replace",
            timeout=timeout,
        )
        return proc.returncode, (proc.stdout or "")[:MAX_OUTPUT], (proc.stderr or "")[:MAX_OUTPUT]
    except subprocess.TimeoutExpired:
        return None, "", "tempo esgotado"
    except OSError as exc:
        return None, "", "falha ao executar: " + str(exc)


def _resolve(path):
    """Resolve um caminho para absoluto (sem exigir que exista)."""
    if not isinstance(path, str) or not path.strip():
        raise ValueError("caminho invalido")
    return str(Path(os.path.expandvars(os.path.expanduser(path))).resolve())


def _is_system_root(path):
    resolved = Path(path)
    return str(resolved) in (str(resolved.anchor), resolved.anchor.rstrip("\\/")) or len(
        str(resolved)
    ) <= 3


def tool_read_file(args):
    try:
        path = _resolve(args.get("path", ""))
    except ValueError:
        return _err("caminho invalido")
    offset = args.get("offset", 0)
    limit = args.get("limit", MAX_READ)
    try:
        offset = int(offset)
        limit = int(limit)
    except (TypeError, ValueError):
        return _err("offset/limit invalidos")
    if offset < 0 or limit <= 0:
        return _err("offset/limit invalidos")
    limit = min(limit, MAX_READ)
    try:
        size = os.path.getsize(path)
    except OSError as exc:
        return _err("nao foi possivel ler: " + str(exc))
    try:
        with open(path, "rb") as fh:
            fh.seek(offset)
            chunk = fh.read(limit + 1)
    except OSError as exc:
        return _err("nao foi possivel ler: " + str(exc))
    truncated = len(chunk) > limit
    data = chunk[:limit]
    return {
        "ok": True,
        "content": data.decode("utf-8", "replace"),
        "bytes": size,
        "offset": offset,
        "next_offset": (offset + len(data)) if truncated else None,
        "truncated": truncated,
    }


def tool_write_file(args):
    try:
        path = _resolve(args.get("path", ""))
    except ValueError:
        return _err("caminho invalido")
    content = args.get("content", "")
    if not isinstance(content, str):
        return _err("content deve ser texto")
    try:
        parent = Path(path).parent
        parent.mkdir(parents=True, exist_ok=True)
        Path(path).write_text(content, encoding="utf-8")
    except OSError as exc:
        return _err("nao foi possivel escrever: " + str(exc))
    return {"ok": True, "path": path, "bytes": len(content.encode("utf-8"))}


def tool_edit_file(args):
    try:
        path = _resolve(args.get("path", ""))
    except ValueError:
        return _err("caminho invalido")
    old = args.get("old", "")
    new = args.get("new", "")
    replace_all = bool(args.get("replace_all", False))
    if not isinstance(old, str) or not old or not isinstance(new, str):
        return _err("trechos invalidos")
    try:
        text = Path(path).read_text(encoding="utf-8", errors="replace")
    except OSError as exc:
        return _err("nao foi possivel ler: " + str(exc))
    count = text.count(old)
    if count == 0:
        return _err("trecho nao encontrado")
    if count > 1 and not replace_all:
        return _err("trecho ambiguo: ocorre %d vezes; use replace_all" % count)
    text = text.replace(old, new)
    try:
        Path(path).write_text(text, encoding="utf-8")
    except OSError as exc:
        return _err("nao foi possivel escrever: " + str(exc))
    return {"ok": True, "path": path, "substituicoes": count}


def tool_list_directory(args):
    try:
        path = _resolve(args.get("path", ""))
    except ValueError:
        return _err("caminho invalido")
    try:
        entries = []
        for entry in sorted(Path(path).iterdir(), key=lambda e: e.name.lower()):
            try:
                stat = entry.stat()
                entries.append(
                    {
                        "name": entry.name,
                        "type": "directory" if entry.is_dir() else "file",
                        "size": stat.st_size,
                        "modified": datetime.fromtimestamp(
                            stat.st_mtime, tz=timezone.utc
                        ).isoformat(),
                    }
                )
            except OSError:
                continue
    except OSError as exc:
        return _err("nao foi possivel listar: " + str(exc))
    return {"ok": True, "path": path, "entries": entries[:MAX_RESULTS]}


def tool_create_directory(args):
    try:
        path = _resolve(args.get("path", ""))
    except ValueError:
        return _err("caminho invalido")
    try:
        Path(path).mkdir(parents=True, exist_ok=True)
    except OSError as exc:
        return _err("nao foi possivel criar: " + str(exc))
    return {"ok": True, "path": path}


def tool_move_file(args):
    try:
        source = _resolve(args.get("source", ""))
        destination = _resolve(args.get("destination", ""))
    except ValueError:
        return _err("caminho invalido")
    try:
        Path(destination).parent.mkdir(parents=True, exist_ok=True)
        shutil.move(source, destination)
    except OSError as exc:
        return _err("nao foi possivel mover: " + str(exc))
    return {"ok": True, "source": source, "destination": destination}


def tool_delete_path(args):
    try:
        path = _resolve(args.get("path", ""))
    except ValueError:
        return _err("caminho invalido")
    if _is_system_root(path):
        return _err("a raiz do sistema e recusada")
    target = Path(path)
    if not target.exists() and not target.is_symlink():
        return _err("caminho nao existe")
    try:
        if target.is_dir() and not target.is_symlink():
            shutil.rmtree(target)
        else:
            target.unlink()
    except OSError as exc:
        return _err("nao foi possivel apagar: " + str(exc))
    return {"ok": True, "path": path}


def tool_search_files(args):
    try:
        root = _resolve(args.get("root", ""))
    except ValueError:
        return _err("caminho invalido")
    pattern = args.get("pattern", "*")
    if not isinstance(pattern, str) or not pattern:
        return _err("pattern invalido")
    try:
        matches = sorted(str(p) for p in Path(root).rglob(pattern))[:MAX_RESULTS]
    except OSError as exc:
        return _err("nao foi possivel buscar: " + str(exc))
    return {"ok": True, "root": root, "pattern": pattern, "results": matches}


def tool_get_file_info(args):
    try:
        path = _resolve(args.get("path", ""))
    except ValueError:
        return _err("caminho invalido")
    try:
        stat = Path(path).stat()
    except OSError as exc:
        return _err("nao foi possivel ler: " + str(exc))
    return {
        "ok": True,
        "path": path,
        "size": stat.st_size,
        "mode": oct(stat.st_mode),
        "created": datetime.fromtimestamp(stat.st_ctime, tz=timezone.utc).isoformat(),
        "modified": datetime.fromtimestamp(stat.st_mtime, tz=timezone.utc).isoformat(),
        "accessed": datetime.fromtimestamp(stat.st_atime, tz=timezone.utc).isoformat(),
    }


def tool_execute_command(args):
    command = args.get("command", "")
    cwd = args.get("cwd") or None
    if (
        not isinstance(command, str)
        or not command.strip()
        or len(command) > MAX_COMMAND
        or (cwd is not None and not isinstance(cwd, str))
    ):
        return _err("comando invalido")
    try:
        proc = subprocess.run(
            ["powershell", "-NoLogo", "-NoProfile", "-Command", command],
            capture_output=True,
            text=True,
            errors="replace",
            timeout=TIMEOUT_SECONDS,
            cwd=cwd,
        )
        return {
            "ok": True,
            "exit_code": proc.returncode,
            "stdout": (proc.stdout or "")[:MAX_STREAM],
            "stderr": (proc.stderr or "")[:MAX_STREAM],
        }
    except subprocess.TimeoutExpired:
        return _err("tempo esgotado")
    except OSError as exc:
        return _err("falha ao executar: " + str(exc))


def tool_list_processes(args):
    script = (
        "Get-CimInstance Win32_Process | Select-Object ProcessId,ParentProcessId,"
        "Name,ExecutablePath,CommandLine | ConvertTo-Json -Compress"
    )
    code, out, err = _run_powershell(script)
    if code is None:
        return _err(err or "falha ao listar processos")
    try:
        data = json.loads(out) if out.strip() else []
    except ValueError:
        return _err("saida inesperada do sistema")
    if isinstance(data, dict):
        data = [data]
    processes = []
    for item in data[:MAX_RESULTS]:
        processes.append(
            {
                "pid": item.get("ProcessId"),
                "ppid": item.get("ParentProcessId"),
                "name": item.get("Name"),
                "path": item.get("ExecutablePath"),
                "command": (item.get("CommandLine") or "")[:500],
            }
        )
    return {"ok": True, "processes": processes}


def tool_kill_process(args):
    try:
        pid = int(args.get("pid", 0))
    except (TypeError, ValueError):
        return _err("pid invalido")
    if pid <= 0 or pid == os.getpid():
        return _err("recusado: proprio servidor")
    code, out, err = _run_powershell(
        "Stop-Process -Id %d -Force -ErrorAction Stop; 'ok'" % pid
    )
    if code is None:
        return _err(err or "falha ao encerrar processo")
    if code != 0:
        return _err("nao foi possivel encerrar o processo: " + (err or out).strip()[:300])
    return {"ok": True, "pid": pid}


def tool_clean_temp(args):
    dry_run = bool(args.get("dry_run", True))
    temp_dirs = []
    for var in ("TEMP", "TMP"):
        value = os.environ.get(var)
        if value:
            temp_dirs.append(value)
    system_temp = os.path.join(os.environ.get("SystemRoot", r"C:\Windows"), "Temp")
    temp_dirs.append(system_temp)
    seen = set()
    files = []
    for folder in temp_dirs:
        try:
            root = Path(folder)
        except (TypeError, ValueError):
            continue
        if not root.is_dir():
            continue
        for item in root.iterdir():
            try:
                if item.is_file() and str(item) not in seen:
                    seen.add(str(item))
                    files.append(str(item))
            except OSError:
                continue
    deleted = 0
    if not dry_run:
        for item in files:
            try:
                os.unlink(item)
                deleted += 1
            except OSError:
                continue
    return {
        "ok": True,
        "dry_run": dry_run,
        "files": files[:MAX_RESULTS],
        "total": len(files),
        "deleted": deleted,
    }


def _index_connection():
    AGENT_HOME.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(str(INDEX_DB))
    conn.execute(
        "CREATE VIRTUAL TABLE IF NOT EXISTS files USING fts5(path, content, tokenize='unicode61')"
    )
    conn.commit()
    return conn


def tool_index_files(args):
    try:
        root = _resolve(args.get("root", ""))
    except ValueError:
        return _err("caminho invalido")
    if not Path(root).is_dir():
        return _err("raiz nao e um diretorio")
    indexed = 0
    skipped = 0
    try:
        conn = _index_connection()
        try:
            conn.execute("DELETE FROM files WHERE path LIKE ?", (root.replace("'", "''") + "%",))
            for path in sorted(Path(root).rglob("*")):
                if indexed + skipped >= 10000:
                    break
                try:
                    if not path.is_file() or path.is_symlink():
                        continue
                    if path.stat().st_size > MAX_READ:
                        skipped += 1
                        continue
                    text = path.read_text(encoding="utf-8", errors="strict")
                except (OSError, ValueError, UnicodeDecodeError):
                    skipped += 1
                    continue
                conn.execute(
                    "INSERT INTO files(path, content) VALUES (?, ?)", (str(path), text)
                )
                indexed += 1
            conn.commit()
        finally:
            conn.close()
    except (OSError, sqlite3.Error) as exc:
        return _err("nao foi possivel indexar: " + str(exc))
    return {"ok": True, "root": root, "indexed": indexed, "skipped": skipped}


def tool_search_index(args):
    query = args.get("query", "")
    if not isinstance(query, str) or not query.strip():
        return _err("query invalida")
    limit = args.get("limit", 50)
    try:
        limit = max(1, min(int(limit), MAX_RESULTS))
    except (TypeError, ValueError):
        limit = 50
    try:
        conn = _index_connection()
        try:
            rows = conn.execute(
                "SELECT path, snippet(files, 1, '<b>', '</b>', '...', 64) "
                "FROM files WHERE files MATCH ? ORDER BY rank LIMIT ?",
                (query, limit),
            ).fetchall()
        finally:
            conn.close()
    except sqlite3.Error as exc:
        return _err("nao foi possivel buscar: " + str(exc))
    return {
        "ok": True,
        "query": query,
        "results": [{"path": path, "snippet": snippet} for path, snippet in rows],
    }


def tool_verify_audit(args):
    if not AUDIT_FILE.exists():
        return {"ok": True, "lines": 0, "altered": [], "chain_ok": True}
    altered = []
    chain_ok = True
    prev = "0" * 64
    count = 0
    try:
        lines = AUDIT_FILE.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError as exc:
        return _err("nao foi possivel ler o log: " + str(exc))
    for number, line in enumerate(lines, start=1):
        if not line.strip():
            continue
        count += 1
        try:
            record = json.loads(line)
        except ValueError:
            altered.append({"line": number, "reason": "linha invalida"})
            chain_ok = False
            continue
        if record.get("prev_hash") != prev:
            altered.append({"line": number, "reason": "quebra na cadeia"})
            chain_ok = False
        expected = dict(record)
        stored = expected.pop("hash", "")
        payload = json.dumps(expected, sort_keys=True, ensure_ascii=False)
        if hashlib.sha256((prev + payload).encode("utf-8")).hexdigest() != stored:
            altered.append({"line": number, "reason": "hash divergente"})
            chain_ok = False
        prev = stored
    return {"ok": True, "lines": count, "altered": altered, "chain_ok": chain_ok}


def _file_hash(path):
    digest = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _snapshot(roots):
    files = {}
    for root in roots:
        try:
            base = Path(root)
        except (TypeError, ValueError):
            continue
        if base.is_file():
            try:
                files[str(base)] = _file_hash(base)
            except OSError:
                continue
        elif base.is_dir():
            for path in sorted(base.rglob("*")):
                try:
                    if path.is_file() and not path.is_symlink():
                        files[str(path)] = _file_hash(path)
                except OSError:
                    continue
    code, out, _ = _run_powershell(
        "Get-Process | Select-Object -ExpandProperty ProcessName"
    )
    processes = sorted(set(out.split())) if code == 0 else []
    return {
        "files": files,
        "processes": processes,
        "machine": os.environ.get("COMPUTERNAME", ""),
        "user": os.environ.get("USERNAME", ""),
    }


def tool_capture_baseline(args):
    roots = args.get("roots") or [str(AGENT_HOME)]
    if isinstance(roots, str):
        roots = [roots]
    try:
        snapshot = _snapshot(roots)
    except OSError as exc:
        return _err("nao foi possivel fotografar: " + str(exc))
    snapshot["captured_at"] = datetime.now(timezone.utc).isoformat()
    try:
        BASELINE_FILE.write_text(
            json.dumps(snapshot, ensure_ascii=False, indent=2), encoding="utf-8"
        )
    except OSError as exc:
        return _err("nao foi possivel salvar: " + str(exc))
    return {
        "ok": True,
        "files": len(snapshot["files"]),
        "processes": len(snapshot["processes"]),
    }


def tool_check_baseline(args):
    if not BASELINE_FILE.exists():
        return _err("nenhuma baseline capturada")
    try:
        baseline = json.loads(BASELINE_FILE.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        return _err("baseline invalida: " + str(exc))
    roots = args.get("roots") or [str(AGENT_HOME)]
    if isinstance(roots, str):
        roots = [roots]
    try:
        current = _snapshot(roots)
    except OSError as exc:
        return _err("nao foi possivel fotografar: " + str(exc))
    old_files = baseline.get("files", {})
    new_files = current["files"]
    changed = sorted(k for k in new_files if k in old_files and new_files[k] != old_files[k])
    removed = sorted(k for k in old_files if k not in new_files)
    added = sorted(k for k in new_files if k not in old_files)
    old_procs = set(baseline.get("processes", []))
    new_procs = set(current["processes"])
    return {
        "ok": True,
        "files_changed": changed,
        "files_removed": removed,
        "files_added": added,
        "processes_started": sorted(new_procs - old_procs),
        "processes_ended": sorted(old_procs - new_procs),
    }


def tool_sniff_log(args):
    try:
        path = _resolve(args.get("path", ""))
    except ValueError:
        return _err("caminho invalido")
    try:
        total_lines = 0
        head = b""
        with open(path, "rb") as fh:
            while True:
                chunk = fh.read(1024 * 1024)
                if not chunk:
                    break
                total_lines += chunk.count(b"\n")
                if len(head) < 65536:
                    head += chunk[: 65536 - len(head)]
        text = head.decode("utf-8", "replace")
    except OSError as exc:
        return _err("nao foi possivel ler: " + str(exc))
    lines = [line for line in text.splitlines()[:20]]
    delimiter = None
    best = 0
    for candidate in (",", ";", "\t", "|"):
        counts = [line.count(candidate) for line in lines if line.strip()]
        if counts and min(counts) > 0 and min(counts) == max(counts) and min(counts) > best:
            best = min(counts)
            delimiter = candidate
    timestamp = None
    sample = "\n".join(lines[:3])
    if re.search(r"\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}:\d{2}", sample):
        timestamp = "ISO 8601"
    elif re.search(r"\d{2}/[A-Za-z]{3}/\d{4}:\d{2}:\d{2}:\d{2}", sample):
        timestamp = "Apache"
    elif re.search(r"\b\d{10}(\.\d+)?\b", sample):
        timestamp = "epoch"
    header = None
    if lines and delimiter:
        first = lines[0].split(delimiter)
        if all(not part.strip().replace(".", "", 1).isdigit() for part in first):
            header = first
    return {
        "ok": True,
        "path": path,
        "delimiter": delimiter,
        "header": header,
        "timestamp": timestamp,
        "total_lines": total_lines,
        "sample": lines[:5],
    }


def _screenshot_png(scale=1.0):
    """Captura a tela via .NET e devolve (bytes, largura, altura)."""
    script = (
        "Add-Type -AssemblyName System.Windows.Forms,System.Drawing; "
        "$b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds; "
        "$w=[int]($b.Width*" + str(float(scale)) + "); $h=[int]($b.Height*" + str(float(scale)) + "); "
        "$bmp=New-Object System.Drawing.Bitmap($w,$h); "
        "$g=[System.Drawing.Graphics]::FromImage($bmp); "
        "$g.CopyFromScreen($b.X,$b.Y,0,0,$b.Size); $g.Dispose(); "
        "$f=[System.IO.Path]::Combine($env:TEMP,'muse-shot.png'); "
        "$bmp.Save($f,[System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose(); "
        "$f"
    )
    code, out, err = _run_powershell(script)
    if code is None or code != 0:
        raise OSError(err or out or "falha ao capturar a tela")
    shot = Path(out.strip().splitlines()[-1])
    data = shot.read_bytes()
    width, height = _png_size(data)
    return data, width, height


def _png_size(data):
    if len(data) >= 24 and data[:8] == b"\x89PNG\r\n\x1a\n":
        width, height = struct.unpack(">II", data[16:24])
        return width, height
    return 0, 0


def tool_screenshot(args):
    try:
        scale = float(args.get("scale", 1.0))
    except (TypeError, ValueError):
        return _err("scale invalido")
    scale = min(max(scale, 0.05), 1.0)
    try:
        data, width, height = _screenshot_png(scale)
    except OSError as exc:
        return _err(str(exc))
    if len(data) > 10 * 1024 * 1024:
        return _err("captura grande demais")
    return {
        "ok": True,
        "format": "png",
        "width": width,
        "height": height,
        "data": base64.b64encode(data).decode("ascii"),
    }


def tool_ui_elements(args):
    script = (
        "Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes; "
        "$root=[System.Windows.Automation.AutomationElement]::RootElement; "
        "$out=@(); $walk={param($el,$d); if($d -gt 3 -or $out.Count -ge 200){return}; "
        "try{$r=$el.Current.BoundingRectangle; $out+=@(@{name=$el.Current.Name;type=$el.Current.ControlType.ProgrammaticName;rect=@{x=[int]$r.X;y=[int]$r.Y;w=[int]$r.Width;h=[int]$r.Height}})}catch{}; "
        "try{foreach($c in $el.FindAll([System.Windows.Automation.TreeScope]::Children,[System.Windows.Automation.Condition]::TrueCondition)){& $walk $c ($d+1)}}catch{}}; "
        "& $walk $root 0; $out | ConvertTo-Json -Compress -Depth 4"
    )
    code, out, err = _run_powershell(script)
    if code is None or code != 0:
        return _err(err or out or "falha ao ler a tela")
    try:
        elements = json.loads(out) if out.strip() else []
    except ValueError:
        return _err("saida inesperada do sistema")
    if isinstance(elements, dict):
        elements = [elements]
    return {"ok": True, "elements": elements[:MAX_RESULTS]}


def tool_click(args):
    try:
        x = int(args.get("x", 0))
        y = int(args.get("y", 0))
    except (TypeError, ValueError):
        return _err("coordenadas invalidas")
    script = (
        "Add-Type -AssemblyName System.Windows.Forms; "
        "$s=@'using System;using System.Runtime.InteropServices;public static class M{"
        "[DllImport(\"user32.dll\")]public static extern bool SetCursorPos(int X,int Y);"
        "[DllImport(\"user32.dll\")]public static extern void mouse_event(uint f,uint x,uint y,uint d,UIntPtr e);} '@; "
        "Add-Type -TypeDefinition $s; "
        "[System.Windows.Forms.Cursor]::Position=New-Object System.Drawing.Point(" + str(x) + "," + str(y) + "); "
        "[M]::mouse_event(0x0002,0,0,0,[UIntPtr]::Zero); [M]::mouse_event(0x0004,0,0,0,[UIntPtr]::Zero); 'ok'"
    )
    code, out, err = _run_powershell(script)
    if code is None or code != 0:
        return _err(err or out or "falha ao clicar")
    return {"ok": True, "x": x, "y": y}


def _sendkeys_escape(text):
    return (
        text.replace("{", "{{}")
        .replace("}", "{}}")
        .replace("+", "{+}")
        .replace("^", "{^}")
        .replace("%", "{%}")
        .replace("~", "{~}")
        .replace("(", "{(}")
        .replace(")", "{)}")
    )


def tool_type_text(args):
    text = args.get("text", "")
    if not isinstance(text, str) or not text:
        return _err("texto invalido")
    escaped = _sendkeys_escape(text)
    script = (
        "Add-Type -AssemblyName System.Windows.Forms; "
        "[System.Windows.Forms.SendKeys]::SendWait('" + escaped.replace("'", "''") + "'); 'ok'"
    )
    code, out, err = _run_powershell(script)
    if code is None or code != 0:
        return _err(err or out or "falha ao digitar")
    return {"ok": True, "characters": len(text)}


_KEYS = {
    "enter": "{ENTER}", "tab": "{TAB}", "esc": "{ESC}", "escape": "{ESC}",
    "space": " ", "up": "{UP}", "down": "{DOWN}", "left": "{LEFT}",
    "right": "{RIGHT}", "backspace": "{BACKSPACE}", "delete": "{DEL}",
    "home": "{HOME}", "end": "{END}", "pageup": "{PGUP}", "pagedown": "{PGDN}",
    "insert": "{INSERT}",
}
for _n in range(1, 13):
    _KEYS["f%d" % _n] = "{F%d}" % _n


def tool_press_key(args):
    key = str(args.get("key", "")).strip().lower()
    if key not in _KEYS:
        return _err("tecla invalida")
    script = (
        "Add-Type -AssemblyName System.Windows.Forms; "
        "[System.Windows.Forms.SendKeys]::SendWait('" + _KEYS[key] + "'); 'ok'"
    )
    code, out, err = _run_powershell(script)
    if code is None or code != 0:
        return _err(err or out or "falha ao pressionar tecla")
    return {"ok": True, "key": key}


def _decode_png(data):
    """Decodifica PNG 8-bit nao entrelacado (tipos 2 e 6). Devolve (w, h, bytes RGB)."""
    if len(data) < 8 or data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("nao e PNG")
    pos = 8
    width = height = bit_depth = color_type = 0
    raw = b""
    while pos < len(data):
        length = struct.unpack(">I", data[pos : pos + 4])[0]
        kind = data[pos + 4 : pos + 8]
        chunk = data[pos + 8 : pos + 8 + length]
        if kind == b"IHDR":
            width, height, bit_depth, color_type = struct.unpack(">IIBB", chunk[:10])
        elif kind == b"IDAT":
            raw += chunk
        elif kind == b"IEND":
            break
        pos += 12 + length
    if bit_depth != 8 or color_type not in (2, 6):
        raise ValueError("PNG sem suporte (só 8-bit RGB/RGBA)")
    channels = 3 if color_type == 2 else 4
    pixels = zlib.decompress(raw)
    stride = width * channels
    out = bytearray()
    prev = bytearray(stride)
    offset = 0
    for _ in range(height):
        filter_type = pixels[offset]
        offset += 1
        line = bytearray(pixels[offset : offset + stride])
        offset += stride
        if filter_type == 1:
            for i in range(channels, stride):
                line[i] = (line[i] + line[i - channels]) & 0xFF
        elif filter_type == 2:
            for i in range(stride):
                line[i] = (line[i] + prev[i]) & 0xFF
        elif filter_type == 3:
            for i in range(stride):
                a = line[i - channels] if i >= channels else 0
                line[i] = (line[i] + ((a + prev[i]) // 2)) & 0xFF
        elif filter_type == 4:
            for i in range(stride):
                a = line[i - channels] if i >= channels else 0
                b = prev[i]
                c = prev[i - channels] if i >= channels else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                predictor = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[i] = (line[i] + predictor) & 0xFF
        rgb = bytearray()
        for i in range(0, stride, channels):
            rgb += line[i : i + 3]
        out += rgb
        prev = line
    return width, height, bytes(out)


def _decode_bmp(data):
    """Decodifica BMP 24-bit sem compressao. Devolve (w, h, bytes RGB)."""
    if len(data) < 54 or data[:2] != b"BM":
        raise ValueError("nao e BMP")
    offset = struct.unpack("<I", data[10:14])[0]
    width, height = struct.unpack("<ii", data[18:26])
    planes, bpp = struct.unpack("<HH", data[26:30])
    compression = struct.unpack("<I", data[30:34])[0]
    if bpp != 24 or compression != 0 or height <= 0:
        raise ValueError("BMP sem suporte (só 24-bit sem compressao)")
    row_size = ((width * 3 + 3) // 4) * 4
    out = bytearray()
    for row in range(height - 1, -1, -1):
        base = offset + row * row_size
        for col in range(width):
            i = base + col * 3
            out += bytes((data[i + 2], data[i + 1], data[i]))
    return width, height, bytes(out)


def _load_image(path):
    data = Path(path).read_bytes()
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return _decode_png(data)
    if data[:2] == b"BM":
        return _decode_bmp(data)
    raise ValueError("template deve ser PNG ou BMP")


def tool_find_template(args):
    try:
        template_path = _resolve(args.get("template", ""))
    except ValueError:
        return _err("caminho invalido")
    try:
        tw, th, template = _load_image(template_path)
    except (OSError, ValueError) as exc:
        return _err("template invalido: " + str(exc))
    if tw > 800 or th > 800:
        return _err("template grande demais (maximo 800x800)")
    try:
        shot_data, sw, sh = _screenshot_png(1.0)
    except OSError as exc:
        return _err(str(exc))
    try:
        _, _, shot = _decode_png(shot_data)
    except ValueError as exc:
        return _err("captura invalida: " + str(exc))
    if tw > sw or th > sh:
        return {"ok": True, "found": False}
    best = None
    stride = 2
    tw3, th3 = tw * 3, th * 3
    for y in range(0, sh - th + 1, stride):
        for x in range(0, sw - tw + 1, stride):
            diff = 0
            for row in range(0, th, stride):
                s_base = ((y + row) * sw + x) * 3
                t_base = row * tw3
                for col in range(0, tw3, stride * 3):
                    diff += abs(shot[s_base + col] - template[t_base + col])
                    diff += abs(shot[s_base + col + 1] - template[t_base + col + 1])
                    diff += abs(shot[s_base + col + 2] - template[t_base + col + 2])
            samples = max(1, (th // stride) * (tw // stride) * 3)
            score = diff / (samples * 255)
            if best is None or score < best[0]:
                best = (score, x + tw // 2, y + th // 2)
    if best is None:
        return {"ok": True, "found": False}
    score, cx, cy = best
    return {"ok": True, "found": score < 0.15, "x": cx, "y": cy, "score": round(score, 4)}


def tool_restart(args):
    """Responde OK e, 1 s depois, troca o processo pelo mesmo script.

    os.execv substitui o processo atual por um Python novo rodando o mesmo
    arquivo — por isso as permissoes (admin ou nao) sao preservadas e nao
    aparece pedido de UAC. O token e lido de novo na inicializacao.
    """

    def _do_restart():
        time.sleep(1.0)
        script = os.path.abspath(sys.argv[0])
        os.execv(sys.executable, [sys.executable, "-u", script])

    threading.Thread(target=_do_restart, daemon=True).start()
    return {"ok": True, "restarting": True, "version": VERSION}


TOOLS = {
    "read_file": tool_read_file,
    "write_file": tool_write_file,
    "edit_file": tool_edit_file,
    "list_directory": tool_list_directory,
    "create_directory": tool_create_directory,
    "move_file": tool_move_file,
    "delete_path": tool_delete_path,
    "search_files": tool_search_files,
    "get_file_info": tool_get_file_info,
    "execute_command": tool_execute_command,
    "list_processes": tool_list_processes,
    "kill_process": tool_kill_process,
    "clean_temp": tool_clean_temp,
    "index_files": tool_index_files,
    "search_index": tool_search_index,
    "verify_audit": tool_verify_audit,
    "capture_baseline": tool_capture_baseline,
    "check_baseline": tool_check_baseline,
    "sniff_log": tool_sniff_log,
    "screenshot": tool_screenshot,
    "ui_elements": tool_ui_elements,
    "click": tool_click,
    "type_text": tool_type_text,
    "press_key": tool_press_key,
    "find_template": tool_find_template,
}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def _send(self, code, obj):
        data = json.dumps(obj).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def _authorized(self):
        return (self.headers.get("Authorization") or "") == "Bearer " + TOKEN

    def _body(self):
        try:
            size = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            size = 0
        raw = self.rfile.read(min(size, MAX_COMMAND + 4096)) if size > 0 else b""
        try:
            parsed = json.loads(raw.decode("utf-8")) if raw else {}
        except (ValueError, UnicodeDecodeError):
            parsed = {}
        return parsed if isinstance(parsed, dict) else {}

    def do_GET(self):
        if not self._authorized():
            return self._send(401, {"ok": False, "error": "unauthorized"})
        if self.path == "/health":
            return self._send(
                200,
                {
                    "ok": True,
                    "agent": "windows-agent",
                    "version": VERSION,
                    "port": PORT,
                    "tools": len(TOOLS),
                },
            )
        if self.path == "/routes":
            routes = {"GET /health": "saude do agente", "GET /routes": "lista as rotas"}
            for name in TOOLS:
                routes["POST /" + name] = "tool " + name
            routes["POST /restart"] = "reinicia o proprio agente"
            return self._send(200, {"ok": True, "routes": routes})
        return self._send(404, {"ok": False, "error": "rota nao encontrada: " + self.path})

    def do_POST(self):
        if not self._authorized():
            return self._send(401, {"ok": False, "error": "unauthorized"})
        name = self.path.lstrip("/")
        if name == "execute":
            name = "execute_command"
        handler = TOOLS.get(name)
        if handler is None and name == "restart":
            handler = tool_restart
        if handler is None:
            return self._send(404, {"ok": False, "error": "rota nao encontrada: " + self.path})
        body = self._body()
        try:
            result = handler(body)
        except Exception as exc:  # noqa: BLE001 - a tool nunca pode derrubar o servidor
            result = _err("erro interno: " + str(exc))
        _audit(name, body, result.get("ok"))
        self._send(200 if result.get("ok") else 400, result)


def serve():
    global TOKEN
    TOKEN = load_or_create_token()
    print("Muse agent v2: token da API em " + str(TOKEN_FILE))
    print("Config: rotas em GET /routes (com o token)")
    hosts = ["127.0.0.1"]
    tip = tailnet_ip()
    if tip:
        hosts.append(tip)
    servers = []
    for host in hosts:
        server = ThreadingHTTPServer((host, PORT), Handler)
        server.daemon_threads = True
        threading.Thread(target=server.serve_forever, daemon=True).start()
        servers.append(server)
        print("AGENT_LISTENING " + host + " " + str(PORT))
    print("Rotas: GET /health, GET /routes, POST /<tool> (%d tools)" % len(TOOLS))
    try:
        while True:
            time.sleep(3600)
    except KeyboardInterrupt:
        pass
    finally:
        for server in servers:
            server.shutdown()



def discover_host():
    configured = os.environ.get("WINDOWS_AGENT_HOST", "").strip()
    if configured:
        return configured
    candidates = [
        [r"C:\Program Files\Tailscale\tailscale.exe", "status", "--json"],
        ["tailscale", "status", "--json"],
        ["/opt/hatch/bin/tailscale", "status", "--json"],
    ]
    for cmd in candidates:
        try:
            out = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
            name = json.loads(out.stdout)["Self"]["DNSName"].rstrip(".")
            if name:
                return name
        except Exception:
            continue
    return ""


def call(argv):
    import urllib.error
    import urllib.request
    if len(argv) != 3 or argv[1] not in ("GET", "POST") or not argv[2].startswith("/"):
        print("usage: agent.py serve | GET|POST /path", file=sys.stderr)
        return 2
    host = discover_host()
    if not host:
        print("windows agent host not discovered", file=sys.stderr)
        return 1
    method, path = argv[1], argv[2]
    data = None
    headers = {"Accept": "application/json"}
    if method == "POST":
        raw = sys.stdin.read().strip()
        body = json.loads(raw) if raw else {}
        if not isinstance(body, dict):
            print("body must be a JSON object", file=sys.stderr)
            return 2
        data = json.dumps(body).encode("utf-8")
        headers["Content-Type"] = "application/json"
    sys.path.insert(0, "/opt/muse/skills/custom-connector-setup/bin")
    from dynamic_credentials import add_surrogate_to_request, read_json_response
    request = urllib.request.Request("https://" + host + path, data=data, headers=headers, method=method)
    add_surrogate_to_request(
        request,
        os.environ.get("WINDOWS_AGENT_CREDENTIAL", "custom.windows-agent"),
        allowed_hosts=[host],
    )
    proxy = os.environ["HTTPS_PROXY"].rsplit(":", 1)[0] + ":3130"
    opener = urllib.request.build_opener(
        urllib.request.ProxyHandler({"https": proxy})
    )
    try:
        with opener.open(request, timeout=130) as response:
            print(json.dumps(read_json_response(response), ensure_ascii=False))
    except urllib.error.HTTPError as exc:
        try:
            payload = read_json_response(exc)
        except Exception:
            payload = {"ok": False, "error": "http %s" % exc.code}
        print(json.dumps(payload, ensure_ascii=False))
        return 1
    return 0


def main(argv):
    if len(argv) == 2 and argv[1] == "serve":
        return serve()
    return call(argv)

if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
