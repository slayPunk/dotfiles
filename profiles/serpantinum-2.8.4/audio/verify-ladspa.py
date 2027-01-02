#!/usr/bin/env python3
"""Exercise installed DSP plugins on synthetic numbers only, no audio devices."""
import ctypes as c
import math
import random


class Hint(c.Structure):
    _fields_ = [('descriptor', c.c_int), ('lower', c.c_float), ('upper', c.c_float)]


class Plugin(c.Structure):
    _fields_ = [('id', c.c_ulong), ('label', c.c_char_p), ('props', c.c_int),
                ('name', c.c_char_p), ('maker', c.c_char_p), ('copyright', c.c_char_p),
                ('count', c.c_ulong), ('types', c.POINTER(c.c_int)),
                ('names', c.POINTER(c.c_char_p)), ('hints', c.POINTER(Hint)),
                ('data', c.c_void_p), ('instantiate', c.c_void_p), ('connect', c.c_void_p),
                ('activate', c.c_void_p), ('run', c.c_void_p), ('run_adding', c.c_void_p),
                ('set_run_adding_gain', c.c_void_p), ('deactivate', c.c_void_p), ('cleanup', c.c_void_p)]


def process(filename, label, params, samples):
    so = c.CDLL('/usr/lib/ladspa/' + filename + '.so')
    desc = so.ladspa_descriptor
    desc.argtypes = [c.c_ulong]
    desc.restype = c.POINTER(Plugin)
    i = 0
    while desc(i) and desc(i).contents.label.decode() != label:
        i += 1
    p = desc(i)
    assert p, label
    d = p.contents
    inst = c.CFUNCTYPE(c.c_void_p, c.POINTER(Plugin), c.c_ulong)(d.instantiate)(p, 48000)
    assert inst
    connect = c.CFUNCTYPE(None, c.c_void_p, c.c_ulong, c.POINTER(c.c_float))(d.connect)
    run = c.CFUNCTYPE(None, c.c_void_p, c.c_ulong)(d.run)
    ports = []
    try:
        for n in range(d.count):
            name = d.names[n].decode()
            kind = d.types[n]
            if kind == 9:
                x = (c.c_float * len(samples))(*samples)
            elif kind == 10:
                output = x = (c.c_float * len(samples))()
            elif kind == 5:
                x = (c.c_float * 1)(params[name])
            else:
                x = (c.c_float * 1)()
            ports.append(x)
            connect(inst, n, x)
        if d.activate:
            c.CFUNCTYPE(None, c.c_void_p)(d.activate)(inst)
        run(inst, len(samples))
        result = list(output)
        assert all(math.isfinite(x) for x in result)
        if d.deactivate:
            c.CFUNCTYPE(None, c.c_void_p)(d.deactivate)(inst)
        return result
    finally:
        c.CFUNCTYPE(None, c.c_void_p)(d.cleanup)(inst)


def rms(x):
    return math.sqrt(sum(v*v for v in x)/len(x))


def attenuation(before, after):
    return 20*math.log10(max(rms(after[24000:]), 1e-12)/max(rms(before[24000:]), 1e-12))


rn = {'VAD Threshold (%)':25, 'VAD Grace Period (ms)':180, 'Retroactive VAD Grace (ms)':60, 'Placeholder':0, 'Dry Mix':0}
gate = {'LF key filter (Hz)':80, 'HF key filter (Hz)':8000, 'Threshold (dB)':-58, 'Attack (ms)':5, 'Hold (ms)':120, 'Decay (ms)':180, 'Range (dB)':-15, 'Output select (-1 = key listen, 0 = gate, 1 = bypass)':0}
comp = {'RMS/peak':.35,'Attack time (ms)':8,'Release time (ms)':150,'Threshold level (dB)':-24,'Ratio (1:n)':2.5,'Knee radius (dB)':3,'Makeup gain (dB)':0}
random.seed(0)
noise = [random.uniform(-.02,.02) for _ in range(48000)]
quiet = [.0001*math.sin(2*math.pi*400*i/48000) for i in range(48000)]
loud = [.5*math.sin(2*math.pi*400*i/48000) for i in range(48000)]
a = process('librnnoise_ladspa','noise_suppressor_mono',rn,noise)
b = process('gate_1410','gate',gate,quiet)
d = process('sc4m_1916','sc4m',comp,loud)
for name, src, dst in [('RNNoise',noise,a),('Gate',quiet,b),('Compressor',loud,d)]:
    delta = attenuation(src,dst)
    print(f'{name}: synthetic RMS attenuation {delta:.2f} dB')
    assert delta < -3, name
# Check that a full graph can process synthetic data through all three plugins.
chain = process('sc4m_1916','sc4m',comp,process('gate_1410','gate',gate,a))
assert len(chain)==len(noise)
print('PASS: all three DSP plugins exercised using synthetic input only')
