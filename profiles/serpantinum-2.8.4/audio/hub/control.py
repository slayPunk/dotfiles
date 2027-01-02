#!/usr/bin/env python3
"""Serpantinum Audio Hub: small, allowlisted bridge to native audio controls."""
import json, os, re, subprocess, sys, time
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
def label(value):
    return str(value).replace("<","‹").replace(">","›").replace("&","＆").replace("\n"," ")[:96]

def devices(nodes, kind):
    result = []
    for node in nodes:
        name = node["name"]
        props = node.get("properties", {})
        if kind == "sink" and name in {"serpantinum_sink", "ram_audio_peq"}:
            continue
        if kind == "source" and (name.endswith(".monitor") or props.get("media.class") == "Audio/Sink"
                                 or node.get("monitor_of_sink") not in (None, "n/a", 4294967295)):
            continue
        label = node.get("description") or name
        if name.startswith("alsa_"):
            label = props.get("device.profile.description") or label
            label = re.sub(r"^(HDMI / DisplayPort [0-9]+) Output\Z", r"\1", label)
        result.append({"name": name, "serial": str(props.get("object.serial", "")), "label": label})
    return result

def validate_device(kind, name, serial):
    nodes = devices(lists(kind + "s"), kind)
    if not any(d["name"] == name and d["serial"] == serial for d in nodes):
        raise ValueError("Устройство больше не доступно")

def select_device(kind, name, serial):
    validate_device(kind, name, serial)
    current = call("pactl", "get-default-" + kind)
    if name == current:
        return
    if kind == "source":
        if name == "ram_mic_clean":
            backend("ram-audio-mic", "mode", "clean")
            return
        if current == "ram_mic_clean":
            # The mic backend owns the raw source identity and keeps both mutes in sync.
            mic = json.loads(backend("ram-audio-mic", "status"))
            if name == mic["raw_source"]:
                backend("ram-audio-mic", "mode", "raw")
                return
    call("pactl", "set-default-" + kind, name)

def visible_mixer_stream(item):
    p = item.get("properties", {})
    # The shell's own sounds already have a persistent volume/mute control.
    # Do not hide unrelated applications, including Serpantinum plugins.
    return (p.get("application.id") not in {"serpantinum-sfx", "serpantinum-audio-test"}
            and p.get("application.name") != "serpantinum-sfx"
            and p.get("node.group") != "serpantinum-audio"
            and p.get("node.link-group") not in {"ram_audio_peq", "serpantinum_audio_hub_peq"}
            and p.get("node.name") not in {"ram_audio_peq_out", "serpantinum_audio_hub_peq_out"})

def stream_metadata(item):
    p = item.get("properties", {})
    name = str(p.get("application.name") or p.get("application.process.binary") or "Application")
    binary = str(p.get("application.process.binary") or "")
    app_id = str(p.get("application.id") or "")
    serial = str(p.get("object.serial", ""))
    # Chromium inside Steam is the web helper, not the user's browser.
    if binary.lower() == "steamwebhelper":
        app = "Steam"
        group = "steam:webhelper"
    else:
        app = re.sub(r"\.exe$", "", name, flags=re.I)
        group = ("app:" + app_id if app_id else "binary:" + binary.lower() + ":" + name.lower()) if (app_id or binary or name != "Application") else "stream:" + str(item["index"])
    role = str(p.get("media.role") or "").lower()
    event = role in {"event", "notification", "system"}
    if event:
        group = "event:" + group
    detail = str(p.get("media.name") or "")
    if detail.lower() == name.lower():
        detail = ""
    return {"id": item["index"], "serial": serial, "app": label(app),
            "group": group, "detail": label(detail), "binary": label(binary), "event": event,
            "sink": item.get("sink"), "volume": volume(item), "muted": item.get("mute", False)}

def apply_group(op, encoded, amount):
    members = json.loads(encoded)
    if not isinstance(members, list) or not 1 <= len(members) <= 64:
        raise ValueError("Invalid stream group")
    pairs = []
    for member in members:
        if not isinstance(member, list) or len(member) != 2 or not str(member[0]).isdigit() or not isinstance(member[1], str) or not member[1]:
            raise ValueError("Invalid stream identity")
        pairs.append((int(member[0]), member[1]))
    if len(set(pairs)) != len(pairs) or len({i for i, _ in pairs}) != len(pairs):
        raise ValueError("Duplicate stream identity")
    current = {(i["index"], str(i.get("properties", {}).get("object.serial", ""))): i for i in lists("sink-inputs") if visible_mixer_stream(i)}
    if not all(pair in current for pair in pairs):
        raise ValueError("Audio streams changed. Refresh and retry.")
    if len({stream_metadata(current[pair])["group"] for pair in pairs}) != 1:
        raise ValueError("Streams do not belong to one application")
    if op == "volume":
        v = int(amount)
        if not 0 <= v <= 150:
            raise ValueError("Volume out of range")
        cmd, arg = "set-sink-input-volume", f"{v}%"
    elif op == "mute" and amount in {"0", "1"}:
        cmd, arg = "set-sink-input-mute", amount
    elif op == "route":
        cmd, arg = "move-sink-input", validated_sink(amount)
    else:
        raise ValueError("Invalid group operation")
    for index, serial in pairs:
        call("pactl", cmd, validated_stream(index, serial), arg)

def snapshot():
    sinks = lists("sinks")
    inputs = lists("sink-inputs")
    default = call("pactl", "get-default-sink") if sinks else ""
    sources = lists("sources")
    source = call("pactl", "get-default-source") if sources else ""
    current_source = next((s for s in sources if s["name"] == source), {})
    def sink_item(s):
        p = s.get("properties", {})
        return {"id": s["index"], "name": s["name"], "label": s.get("description", s["name"]),
                "codec": p.get("api.bluez5.codec", ""), "volume": volume(s), "muted": s.get("mute",False),
                "state": s.get("state",""), "latency": s.get("latency",{}).get("actual",0)}
    outputs = [sink_item(s) for s in sinks]
    streams = []
    for i in inputs:
        if not visible_mixer_stream(i):
            continue
        streams.append(stream_metadata(i))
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
            "sinks":devices(sinks, "sink"), "sources":devices(sources, "source"),
            "source_muted":current_source.get("mute"), "source_volume":volume(current_source),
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
    elif action=="peq-route" and len(args)==2:
        stream_id = validated_stream(args[0], args[1])
        eq = safe_status("ram-audio-peq")
        if not eq.get("enabled"):
            eq = json.loads(backend("ram-audio-peq", "on"))
        if not (eq.get("enabled") and eq.get("ready") and eq.get("controls_confirmed")):
            raise ValueError("PEQ not ready")
        stream_id = validated_stream(args[0], args[1])
        sink = validated_sink("ram_audio_peq")
        sink_id = next(x["index"] for x in lists("sinks") if x["name"] == sink)
        call("pactl", "move-sink-input", stream_id, sink)
        for _ in range(5):
            if any(str(i["index"]) == stream_id and
                   str(i.get("properties", {}).get("object.serial", "")) == args[1] and
                   i.get("sink") == sink_id for i in lists("sink-inputs")):
                break
            time.sleep(.08)
        else:
            raise ValueError("PEQ stream route was not confirmed")
    elif action=="peq-preset" and len(args)==1 and args[0] in {"flat","headphones","speakers","music","cinema","game","voice","bass","night","custom"}:
        backend("ram-audio-peq","preset",args[0])
    elif action=="peq-band" and len(args)==4:
        # CLI owns full range/finite/attenuation validation.
        i=int(args[0]); freq=float(args[1]); q=float(args[2]); gain=float(args[3])
        if not (1<=i<=5 and 20<=freq<=20000 and 0.2<=q<=10 and -12<=gain<=6):
            raise ValueError("Полоса вне безопасного диапазона")
        backend("ram-audio-peq","band",str(i),str(freq),str(q),str(gain))
    elif action in {"sink", "source"} and len(args)==2:
        select_device(action, *args)
    elif action=="input-volume" and len(args)==3:
        name, serial, amount = args
        vol = int(amount)
        if not 0 <= vol <= 100:
            raise ValueError("Громкость вне диапазона")
        validate_device("source", name, serial)
        if name != call("pactl", "get-default-source"):
            raise ValueError("Устройство больше не доступно")
        call("pactl", "set-source-volume", name, f"{vol}%")
    elif action=="group" and len(args)==3:
        apply_group(*args)
    elif action=="route" and len(args)==3:
        call("pactl","move-sink-input",validated_stream(args[0],args[1]),validated_sink(args[2]))
    elif action=="master" and len(args)==2:
        vol=int(args[1])
        if not 0<=vol<=150: raise ValueError("Громкость вне диапазона")
        if args[0] != call("pactl","get-default-sink"):
            raise ValueError("Default output changed")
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
def error_message(exc):
    # Helpers print JSON on stdout on a nonzero exit; expose the human message.
    for candidate in (getattr(exc, "output", None), getattr(exc, "stderr", None)):
        if not candidate:
            continue
        if isinstance(candidate, bytes):
            candidate = candidate.decode(errors="replace")
        try:
            result = json.loads(candidate)
            if isinstance(result, dict) and isinstance(result.get("error"), str) and result["error"]:
                return result["error"].strip()[:250]
        except (ValueError, TypeError):
            pass
    raw = getattr(exc,"stderr",None) or getattr(exc,"output",None) or str(exc)
    if isinstance(raw,bytes):
        raw=raw.decode(errors="replace")
    return str(raw).strip()[:250]

if __name__=="__main__":
    try:
        print(json.dumps(run(sys.argv[1:]), ensure_ascii=False))
    except (OSError, ValueError, subprocess.SubprocessError) as e:
        print(json.dumps({"error":error_message(e)},ensure_ascii=False)); sys.exit(1)
