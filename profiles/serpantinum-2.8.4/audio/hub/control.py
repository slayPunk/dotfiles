#!/usr/bin/env python3
"""Serpantinum Audio Hub: small, allowlisted bridge to native audio controls."""
import json, os, re, subprocess, sys
from pathlib import Path
BIN = Path.home() / ".local/bin"
PROFILES = {"flat", "music", "game", "voice", "night"}
def call(*args, timeout=5):
    return subprocess.check_output(args, text=True, stderr=subprocess.PIPE, timeout=timeout).strip()
def backend(name, *args):
    return call(str(BIN / name), *args, timeout=15)
def safe_status(name):
    try:
        return json.loads(backend(name, "status"))
    except (OSError, ValueError, subprocess.SubprocessError):
        return {"available": False}
def lists(kind):
    return json.loads(call("pactl", "--format=json", "list", kind))
def volume(item):
    try:
        return min(150, max(0, round(next(iter(item["volume"].values()))["value"] / 655.36)))
    except (KeyError, TypeError, StopIteration):
        return 0
def snapshot():
    sinks = lists("sinks")
    inputs = lists("sink-inputs")
    default = call("pactl", "get-default-sink")
    sources = lists("sources")
    source = call("pactl", "get-default-source")
    def sink_item(s):
        p = s.get("properties", {})
        return {"id": s["index"], "name": s["name"], "label": s.get("description", s["name"]),
                "codec": p.get("api.bluez5.codec", ""), "volume": volume(s), "muted": s.get("mute",False),
                "state": s.get("state",""), "latency": s.get("latency",{}).get("actual",0)}
    outputs = [sink_item(s) for s in sinks]
    streams = []
    for i in inputs:
        p = i.get("properties", {})
        app = p.get("application.name") or p.get("application.process.binary") or "Приложение"
        if str(app).lower().startswith("serpantinum") or p.get("node.group") == "serpantinum-audio":
            continue
        streams.append({"id":i["index"],"serial":str(p.get("object.serial","")),"app":app,"sink":i.get("sink"),"volume":volume(i),"muted":i.get("mute",False)})
    raw = call("pw-metadata", "-n", "settings", "0")
    vals = dict(re.findall(r"key:'(clock\.[^']+)' value:'([^']+)'",raw))
    rate, quantum = int(vals.get("clock.rate","48000")), int(vals.get("clock.quantum","1024"))
    eff = int(vals.get("clock.force-quantum","0")) or quantum
    current = next((s for s in outputs if s["name"]==default),{})
    if not current.get("codec"):
        active_bt = next((s for s in outputs if s["codec"] and s["state"]=="RUNNING"),{})
    else:
        active_bt = current
    # Graph errors and a bounded recent Bluetooth warning count; no recordings or log text exposed.
    graph_errors = None
    bt_warnings = None
    try:
        table = call("pw-top", "-b", "-n", "1")
        errs = [int(cols[8]) for row in table.splitlines()
                if len(cols := row.split()) >= 9 and cols[0] in {"R","S","I","C"} and cols[8].isdigit()]
        graph_errors = sum(errs)
    except (OSError, ValueError, subprocess.SubprocessError):
        pass
    try:
        recent = call("journalctl","--user","-u","wireplumber","--since","15 minutes ago","--no-pager","-p","warning","-n","80")
        bt_warnings = sum("bluez5" in line for line in recent.splitlines())
    except (OSError, subprocess.SubprocessError):
        pass
    return {"playback":safe_status("ram-audio-playback"),"mic":safe_status("ram-audio-mic"),
            "graph_errors":graph_errors,"bt_warnings":bt_warnings,
            "peq":safe_status("ram-audio-peq"),
            "outputs":outputs,"streams":streams,"default":default,"source":source,
            "source_muted":next((s.get("mute",False) for s in sources if s["name"]==source),False),
            "codec":active_bt.get("codec",""),"rate":rate,"quantum":eff,
            "buffer_ms":round(eff*1000/rate,1),
            "device":current.get("label",default),"volume":current.get("volume",0)}
def validated_stream(raw, serial):
    index=int(raw)
    if not serial or not any(i["index"]==index and str(i.get("properties",{}).get("object.serial",""))==serial for i in lists("sink-inputs")):
        raise ValueError("Поток больше не существует")
    return str(index)
def validated_sink(name):
    if not any(s["name"]==name for s in lists("sinks")):
        raise ValueError("Устройство больше не доступно")
    return name
def run(argv):
    if not argv or argv==["status"]:
        return snapshot()
    action,*args=argv
    if action=="profile" and len(args)==1 and args[0] in PROFILES:
        backend("ram-audio-playback","profile",args[0])
    elif action=="auto" and len(args)==1 and args[0] in {"on","off"}:
        backend("ram-audio-playback","auto",args[0])
    elif action=="mic" and len(args)==1 and args[0] in {"raw","clean"}:
        backend("ram-audio-mic","mode",args[0])
    elif action=="bt" and len(args)==1 and args[0] in {"on","off"}:
        backend("ram-audio-mic","bt",args[0])
    elif action=="micmute" and args==["toggle"]:
        backend("ram-audio-mic","mute","toggle")
    elif action=="peq" and len(args)==1 and args[0] in {"on","off"}:
        backend("ram-audio-peq",args[0])
    elif action=="peq-preset" and len(args)==1 and args[0] in {"flat","headphones","speakers"}:
        backend("ram-audio-peq","preset",args[0])
    elif action=="peq-band" and len(args)==4:
        # CLI owns full range/finite/attenuation validation.
        i=int(args[0]); freq=float(args[1]); q=float(args[2]); gain=float(args[3])
        if not (1<=i<=5 and 20<=freq<=20000 and 0.2<=q<=10 and -12<=gain<=6):
            raise ValueError("Полоса вне безопасного диапазона")
        backend("ram-audio-peq","band",str(i),str(freq),str(q),str(gain))
    elif action=="route" and len(args)==3:
        call("pactl","move-sink-input",validated_stream(args[0],args[1]),validated_sink(args[2]))
    elif action=="master" and len(args)==2:
        vol=int(args[1])
        if not 0<=vol<=150: raise ValueError("Громкость вне диапазона")
        call("pactl","set-sink-volume",validated_sink(args[0]),f"{vol}%")
    elif action=="volume" and len(args)==3:
        vol=int(args[2])
        if not 0<=vol<=150: raise ValueError("Громкость вне диапазона")
        call("pactl","set-sink-input-volume",validated_stream(args[0],args[1]),f"{vol}%")
    elif action=="mute" and len(args)==2:
        call("pactl","set-sink-input-mute",validated_stream(args[0],args[1]),"toggle")
    else:
        raise ValueError("Недопустимая команда")
    return snapshot()
if __name__=="__main__":
    try:
        print(json.dumps(run(sys.argv[1:]), ensure_ascii=False))
    except (OSError, ValueError, subprocess.SubprocessError) as e:
        msg = getattr(e,"stderr",None) or getattr(e,"output",None) or str(e)
        if isinstance(msg,bytes): msg=msg.decode(errors="replace")
        print(json.dumps({"error":str(msg).strip()[:250]},ensure_ascii=False)); sys.exit(1)
