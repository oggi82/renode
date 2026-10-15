#!/usr/bin/env python3
"""Small web view of the XMC4500 port pins of a running Renode instance (standard library only).

    scripts/xmc4500/debug-server.sh start GPIO_Toggle --run      # Renode with monitor on :1234
    scripts/xmc4500/pinview.py                                   # then open http://localhost:8080

The script talks to Renode (robot remote server, default localhost:1234), reads Pn_IN / Pn_IOCRx / Pn_PDISC of
every port periodically via the Renode robot remote server and serves a page with one LED per pin:
  green = pad is high, grey = pad is low;  square = pin is an output, round = input;  hatched = alternate function.
A click on an *input* pin toggles the level that is driven onto the pad from outside (buttons), the
buttons above the grid start/pause the emulation and reset the machine.
See docs/xmc4500/pinview.md.
"""
import argparse
import json
import re
import socket
import threading
import time
import xmlrpc.client
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

PORTS = [0, 1, 2, 3, 4, 5, 6, 14, 15]
REG_IN, REG_IOCR, REG_PDISC = 0x24, 0x10, 0x60
# board specific labels of the Relax Lite Kit (platforms/boards/xmc4500_relax_lite_kit.repl)
LABELS = {"1.0": "LED2", "1.1": "LED1", "1.14": "BUTTON1", "1.15": "BUTTON2", "5.0": "USB_DP", "5.1": "USB_DM",
          "1.5": "UART TX", "1.4": "UART RX"}

class MonitorError(Exception):
    pass


class Monitor:
    """Client of the Renode Robot Framework remote server (XML-RPC, the same interface renode-test uses).

    The telnet monitor is not used: Renode serves only one telnet session and does not accept a new one
    once the first client has disconnected.
    """

    def __init__(self, host, port, timeout=10.0):
        self.lock = threading.Lock()
        socket.setdefaulttimeout(timeout)
        self.proxy = xmlrpc.client.ServerProxy(f"http://{host}:{port}/", allow_none=True)
        self.command("version")   # fails early if Renode is not reachable

    def command(self, line):
        """Runs one monitor command and returns its output."""
        try:
            with self.lock:
                result = self.proxy.run_keyword("ExecuteCommand", [line])
        except (OSError, xmlrpc.client.Error) as e:
            raise MonitorError(f"Renode not reachable: {e}") from e
        if result.get("status") != "PASS":
            raise MonitorError(result.get("error", "command failed").strip().splitlines()[0])
        return str(result.get("return", "")).strip()

    def read(self, peripheral, offset):
        out = self.command(f"sysbus.{peripheral} ReadDoubleWord 0x{offset:X}")
        m = re.search(r"0x[0-9A-Fa-f]+", out)
        if not m:
            raise MonitorError(f"unexpected answer to a read of {peripheral}+0x{offset:X}: {out!r}")
        return int(m.group(0), 16)


def read_port(mon, n):
    """Pad levels and pin configuration of port n as plain data."""
    name = f"port{n}"
    iocr = []
    for r in range(4):
        word = mon.read(name, REG_IOCR + 4 * r)
        iocr += [(word >> (8 * i + 3)) & 0x1F for i in range(4)]    # PCx
    return {"port": n, "in": mon.read(name, REG_IN) & 0xFFFF, "pc": iocr, "pdisc": mon.read(name, REG_PDISC) & 0xFFFF}


class State:
    """Keeps the last snapshot; polled by a background thread."""

    def __init__(self, mon):
        self.mon, self.lock = mon, threading.Lock()
        self.data = {"ports": [], "error": "waiting for the first poll"}

    def poll_forever(self, interval):
        while True:
            try:
                snapshot = {"ports": [read_port(self.mon, n) for n in PORTS], "labels": LABELS, "error": None}
            except (MonitorError, OSError) as e:
                snapshot = {"ports": [], "labels": LABELS, "error": str(e)}
            with self.lock:
                self.data = snapshot
            time.sleep(interval)

    def snapshot(self):
        with self.lock:
            return self.data


COMMANDS = {"start": "start", "pause": "pause", "reset": "machine Reset"}


def make_handler(state, mon, page):
    class Handler(BaseHTTPRequestHandler):
        def _send(self, code, body, ctype="application/json"):
            body = body if isinstance(body, bytes) else body.encode()
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            path = urlparse(self.path).path
            if path == "/":
                self._send(200, page, "text/html; charset=utf-8")
            elif path == "/state":
                self._send(200, json.dumps(state.snapshot()))
            else:
                self._send(404, "{}")

        def do_POST(self):
            url = urlparse(self.path)
            q = {k: v[0] for k, v in parse_qs(url.query).items()}
            try:
                if url.path == "/drive":
                    port, pin, level = int(q["port"]), int(q["pin"]), q["level"] == "1"
                    if port not in PORTS or not 0 <= pin < 16:
                        raise ValueError("no such pin")
                    mon.command(f"sysbus.port{port} OnGPIO {pin} {'true' if level else 'false'}")
                elif url.path == "/cmd" and q.get("name") in COMMANDS:
                    mon.command(COMMANDS[q["name"]])
                else:
                    return self._send(404, "{}")
                self._send(200, '{"ok":true}')
            except (KeyError, ValueError, MonitorError, OSError) as e:
                self._send(400, json.dumps({"ok": False, "error": str(e)}))

        def log_message(self, *args):
            pass
    return Handler


PAGE = r"""<!doctype html>
<html lang="de"><head><meta charset="utf-8"><title>XMC4500 Pins</title>
<style>
 :root{--bg:#f6f7f9;--fg:#1d2330;--off:#c5cad3;--on:#2fb344;--line:#8a93a3}
 @media(prefers-color-scheme:dark){:root{--bg:#161a22;--fg:#e6e9ef;--off:#3a4150;--on:#3ddc5c;--line:#6b7488}}
 body{background:var(--bg);color:var(--fg);font:14px system-ui,sans-serif;margin:16px}
 h1{font-size:18px;margin:0 0 8px} #bar{margin:8px 0 16px;display:flex;gap:8px;align-items:center;flex-wrap:wrap}
 button{font:inherit;padding:4px 12px;cursor:pointer} #err{color:#d33;min-height:1.2em}
 .port{display:flex;align-items:center;margin:6px 0} .port b{width:44px}
 .pin{width:34px;margin:0 3px;text-align:center;font-size:10px;user-select:none}
 .led{width:22px;height:22px;margin:0 auto 2px;border:2px solid var(--line);background:var(--off);border-radius:50%}
 .led.hi{background:var(--on)} .led.out{border-radius:3px} .led.alt{background-image:repeating-linear-gradient(45deg,transparent 0 3px,rgba(0,0,0,.28) 3px 5px)}
 .led.in{cursor:pointer} .led.hidden{visibility:hidden} .lbl{height:12px;color:var(--line);overflow:hidden;white-space:nowrap}
 #legend{margin-top:16px;color:var(--line)}
</style></head><body>
<h1>XMC4500 Relax Lite Kit – Port Pins</h1>
<div id="bar"><button onclick="cmd('start')">Start</button><button onclick="cmd('pause')">Pause</button>
<button onclick="cmd('reset')">Reset</button><span id="err"></span></div>
<div id="grid"></div>
<div id="legend">grün = Pad high, grau = low · Quadrat = Ausgang, Kreis = Eingang · schraffiert = Alternativfunktion ·
Klick auf einen Eingang schaltet den von außen angelegten Pegel (Taster).</div>
<script>
const driven = {};            // "port.pin" -> level that was driven by a click
async function cmd(n){ await fetch('/cmd?name='+n,{method:'POST'}); }
async function drive(p,i,l){ driven[p+'.'+i]=l; await fetch(`/drive?port=${p}&pin=${i}&level=${l?1:0}`,{method:'POST'}); }
function render(s){
  document.getElementById('err').textContent = s.error ? 'Renode: '+s.error : '';
  const g = document.getElementById('grid'); if(!s.ports.length) return;
  g.innerHTML = s.ports.map(p => '<div class="port"><b>P'+p.port+'</b>'+[...Array(16).keys()].map(i=>{
    const hi=(p.in>>i)&1, pc=p.pc[i], out=(pc&0x10)!==0, alt=out&&(pc&7)!==0, hid=!(p.port>=14)&&((p.pdisc>>i)&1);
    const key=p.port+'.'+i, lbl=(s.labels||{})[key]||'';
    const cls='led'+(hi?' hi':'')+(out?' out':' in')+(alt?' alt':'')+(hid?' hidden':'');
    const click = out||hid ? '' : ` onclick="drive(${p.port},${i},${driven[key]?0:1})"`;
    return `<div class="pin"><div class="${cls}"${click} title="P${key}${lbl?' – '+lbl:''}, PC=0x${pc.toString(16)}"></div>${i}<div class="lbl">${lbl}</div></div>`;
  }).join('')+'</div>').join('');
}
async function tick(){ try{ render(await (await fetch('/state')).json()); }catch(e){ document.getElementById('err').textContent='Viewer-Server nicht erreichbar'; } }
setInterval(tick,250); tick();
</script></body></html>
"""


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--monitor", default="localhost:1234", help="host:port of the Renode robot remote server")
    ap.add_argument("--http", type=int, default=8080, help="port of the web view")
    ap.add_argument("--interval", type=float, default=0.25, help="poll interval in seconds")
    args = ap.parse_args()
    host, _, port = args.monitor.partition(":")
    mon = Monitor(host, int(port or 1234))
    state = State(mon)
    threading.Thread(target=state.poll_forever, args=(args.interval,), daemon=True).start()
    server = ThreadingHTTPServer(("127.0.0.1", args.http), make_handler(state, mon, PAGE))
    print(f"pin view on http://localhost:{args.http} (Renode {args.monitor}), Ctrl+C to quit")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
