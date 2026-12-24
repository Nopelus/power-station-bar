"""Writes Fixtures.swift for the EcoFlow driver tests with the code of ha-ef-ble.

Usage: python scripts/fixtures/ecoflow.py <ha-ef-ble checkout> Tests/EcoFlowTests/Fixtures.swift

Reports are filled with made-up values, encoded with the original's own message classes and decoded with its
own device classes, so the expected readings do not depend on our understanding of the protocol. Transcripts
come from the original Connection talking to a fake Bluetooth client. Needs Python 3.13 and the dependencies in
the checkout's pyproject.toml. The output is the same on every run.
"""
import asyncio
import hashlib
import importlib
import logging
import random
import struct
import sys
import types
from dataclasses import fields
from pathlib import Path
from typing import get_type_hints
from unittest.mock import AsyncMock, MagicMock

import ecdsa

ROOT, OUTPUT = Path(sys.argv[1]), Path(sys.argv[2])
# The integration's own __init__ needs Home Assistant; the protocol library below it does not.
for name, path in (("custom_components", []), ("custom_components.ef_ble", [str(ROOT / "custom_components/ef_ble")])):
    module = types.ModuleType(name)
    module.__path__ = path
    sys.modules[name] = module

lib = "custom_components.ef_ble.eflib"
eflib = importlib.import_module(lib)
heartbeats = importlib.import_module(f"{lib}.model")
connection = importlib.import_module(f"{lib}.connection")
keydata = importlib.import_module(f"{lib}.keydata")
encryption = importlib.import_module(f"{lib}.encryption")
assemblers = importlib.import_module(f"{lib}.frame_assembler")
packets = importlib.import_module(f"{lib}.packet")
Packet, PacketV4 = packets.Packet, packets.PacketV4
pd335, pr705, mr521, pd100, yj751 = (
    importlib.import_module(f"{lib}.pb.{n}_pb2") for n in ("pd335_sys", "pr705", "mr521", "pd100", "yj751_sys"))
logging.disable(logging.CRITICAL)
rng = random.Random(20)
ACCOUNT = "1234567890"


def make_device(serial):
    ble = MagicMock()
    ble.address = "AA:BB:CC:DD:EE:FF"
    device = eflib.device_class_from_sn(serial)(ble, MagicMock(), serial)
    device._conn = AsyncMock()
    device._conn._add_task = lambda task: task.close()
    device._conn.call_later = MagicMock()
    return device


# Telemetry: what the original reports, in the terms of StationKit.Reading

OUTPUTS = {
    "acOut": ["ac_output_power", "ac_lv_output_power", "ac_hv_output_power", "ac_lv_tt30_output_power",
              "ac_5p8_out_power", "ac_nema_5_20_1_power", "ac_nema_5_20_2_power", "ac_nema_l14_30_power",
              "ac_nema_14_50_power", "ac_l1_1_out_power", "ac_l1_2_out_power", "ac_l2_1_out_power",
              "ac_l2_2_out_power", "ac_tt_out_power", "ac_l14_out_power"],
    "usbOut": ["usba_output_power", "usba2_output_power", "usbc_output_power", "usbc2_output_power",
               "usbc3_output_power", "qc_usb1_output_power", "qc_usb2_output_power",
               "usb1_out_power", "usb2_out_power", "typec1_out_power", "typec2_out_power"],
    "dcOut": ["dc12v_output_power", "dc_output_power", "anderson_out_power"],
}
INPUTS = {
    "acIn": ["ac_input_power", "ac_5p8_in_power", "ac_c20_in_power"],
    "solarIn": ["lv_solar_power", "hv_solar_power", "pv_power_1", "pv_power_2"],
    "dcIn": ["xt60_input_power", "xt60_1_input_power", "xt60_2_input_power", "dc_input_power"],
}
SHARED = [("dc_port_input_power", "dc_port_state"), ("dc_port_2_input_power", "dc_port_2_state"),
          ("dc_port_input_power", "dc_mode"),
          ("dc_lv_input_power", "dc_lv_input_state"), ("dc_hv_input_power", "dc_hv_input_state")]


def reading(device):
    get = lambda name: getattr(device, name, None)
    ports = {}
    for port, names in {**INPUTS, **OUTPUTS}.items():
        values = [get(n) for n in names if get(n) is not None]
        if values:
            ports[port] = sum(values)
    for power, state in SHARED:
        if hasattr(type(device), state) and get(power) is not None:
            kind = get(state).name if get(state) is not None else None
            port = {"SOLAR": "solarIn", "CAR": "carIn"}.get(kind, "dcIn")
            ports[port] = ports.get(port, 0) + get(power)
    activity = None
    if get("battery_input_power") is not None and not isinstance(device, HAS_STATE_FIELD):
        activity = "charging" if device.battery_input_power > 0 else (
            "discharging" if device.battery_output_power > 0 else "idle")
    elif get("is_charging"):
        activity = "charging"
    temperature = get("cell_temperature")
    parts = {"battery": get("battery_level"), "input": get("input_power"), "output": get("output_power")}
    text = [f"{k}: {round(v, 3)}" for k, v in parts.items() if v is not None]
    if ports:
        text.append("ports: [" + ", ".join(f".{k}: {round(v, 3)}" for k, v in sorted(ports.items())) + "]")
    if activity:
        text.append(f"activity: .{activity}")
    for key, name in (("minutesToFull", "remaining_time_charging"), ("minutesToEmpty", "remaining_time_discharging")):
        if get(name) is not None:
            text.append(f"{key}: {get(name)}")
    if temperature is not None:
        text.append(f"temperature: {temperature}")
    return "reading(" + ", ".join(text) + ")"


# The DELTA 3 has a field of its own for the state. The original does not read it, so fixtures leave it out.
HAS_STATE_FIELD = importlib.import_module(f"{lib}.devices._delta3_base").Delta3Base


# Telemetry: made-up reports

def watts(limit=1800):
    return round(rng.uniform(1, limit), 2)


def display_reports(message, serial):
    """Three DisplayPropertyUpload reports. The later ones carry only a part of the fields."""
    def report(**values):
        known = message.DESCRIPTOR.fields_by_name
        return 0x02, 0xFE, 0x15, message(**{k: v for k, v in values.items() if k in known}).SerializeToString()
    solar, car = 2, 1
    yield [report(
        cms_batt_soc=watts(100), pow_in_sum_w=watts(), pow_out_sum_w=watts(), cms_dsg_rem_time=480,
        cms_chg_rem_time=5999, bms_max_cell_temp=rng.randint(-15, 45), cms_batt_temp=rng.randint(-15, 45),
        pow_get_ac_in=watts(), pow_get_acp=watts(), pow_get_ac_out=-watts(), pow_get_ac_lv_out=-watts(),
        pow_get_ac_hv_out=-watts(), pow_get_ac_lv_tt30_out=-watts(), pow_get_5p8=-watts(), pow_get_bms=-watts(),
        pow_get_12v=-watts(120), pow_get_typec1=-watts(100), pow_get_typec2=-watts(100), pow_get_typec3=-watts(100),
        pow_get_qcusb1=-watts(18), pow_get_qcusb2=-watts(18), pow_get_pv=watts(500), pow_get_pv2=watts(500),
        pow_get_pv_l=watts(500), pow_get_pv_h=watts(500), plug_in_info_pv_type=solar, plug_in_info_pv2_type=car,
        plug_in_info_pv_l_type=car, plug_in_info_pv_h_type=solar,
        **({"pow_get_ac_out_list": {"pow_get_ac_out_item": [watts() for _ in range(6)]}} if message is pd100.DisplayPropertyUpload else {}))]
    yield [report(pow_in_sum_w=watts(), pow_get_pv=watts(), pow_get_pv_h=watts(), pow_get_bms=watts(),
                  pow_get_5p8=watts(), pow_get_ac_out=0, cms_chg_rem_time=61)]
    yield [report(plug_in_info_pv_type=0, plug_in_info_pv2_type=solar, plug_in_info_pv_l_type=3,
                  plug_in_info_pv_h_type=car, pow_get_bms=0)]


def ultra_reports(message, serial):
    def report(**values):
        return 0x02, 0x02, 0x01, message(**values).SerializeToString()
    names = [f.name for f in message.DESCRIPTOR.fields if f.name.startswith(("out_", "in_")) and f.name.endswith("_pwr")]
    yield [report(show_flag=0b110, soc=64, watts_in_sum=1200, watts_out_sum=3400, **{n: watts() for n in names})]
    yield [report(show_flag=0b111, in_hv_mppt_pwr=watts(4000), out_ac_l14_pwr=0)]


def heartbeat(cls, **values):
    """A packed structure with noise in every field we do not set."""
    hints = get_type_hints(cls, include_extras=True)
    data = b""
    for field in fields(cls):
        code = hints[field.name].__metadata__[0]
        size = struct.calcsize("<" + code)
        data += struct.pack("<" + code, values[field.name]) if field.name in values else rng.randbytes(size)
    assert values.keys() <= {f.name for f in fields(cls)}, values
    return data


def heartbeat_reports(pd, mppt, serial):
    ems, bms, inv = (getattr(heartbeats, n) for n in (
        "DirectEmsDeltaHeartbeatPack", "DirectBmsMDeltaHeartbeatPack", "DirectInvDeltaHeartbeatPack"))
    solar_module = 0x07 if serial.startswith("R511") else 0x05
    minus = lambda milliamps: (1 << 32) - milliamps
    system = lambda: heartbeat(pd)
    yield [(0x02, 0x20, 0x02, system())]
    yield [(0x03, 0x20, 0x02, heartbeat(ems, f32_lcd_show_soc=watts(100), chg_remain_time=5999, dsg_remain_time=312)),
           (0x03, 0x20, 0x32, heartbeat(bms, num=0, f32_show_soc=watts(100), temp=27, max_cell_temp=31, vol=51200, amp=minus(4200)))]
    if not serial.startswith("R6"):  # The RIVER 2 has no extra batteries.
        yield [(0x06, 0x20, 0x32, heartbeat(bms, num=1, f32_show_soc=watts(100), temp=1, max_cell_temp=2, vol=51200, amp=9))]
    yield "settle"
    for kind in (1, 2, 0):
        extra = {"cfg_chg_type": kind} if "cfg_chg_type" in {f.name for f in fields(mppt)} else {}
        yield [(solar_module, 0x20, 0x02, heartbeat(mppt, in_watts=rng.randint(1, 500), **extra))]
    yield [(0x04, 0x20, 0x02, heartbeat(inv, input_watts=rng.randint(0, 1800), output_watts=rng.randint(0, 1800)))]
    yield [(0x03, 0x20, 0x32, heartbeat(bms, num=0, f32_show_soc=watts(100), temp=28, max_cell_temp=32, vol=52100, amp=8100))]
    if pd is not heartbeats.Mr330PdHeartDelta2:  # There the original raises an error half-way.
        yield [(0x02, 0x20, 0x02, system()[:40])]  # Older firmware sends shorter heartbeats.


delta3 = (display_reports, pd335.DisplayPropertyUpload)
river3 = (display_reports, pr705.DisplayPropertyUpload)
h = heartbeats
delta2 = (heartbeat_reports, h.Mr330PdHeartDelta2, h.Mr330MpptHeart)
river2 = (heartbeat_reports, h.DirectPdHeartbeatPack, h.Mr330MpptHeart)
delta_pro = (heartbeat_reports, h.DirectPdHeartbeatPack, h.DirectMpptHeartbeatPack)
MODELS = [
    *((p, delta3) for p in ("P231", "P321", "P322", "PR11", "PR12", "PR21", "P351", "D3N1", "D3M1", "D751", "D511")),
    *((p, delta2) for p in ("R331", "R335", "R701", "D361", "D365")),
    *((p, (heartbeat_reports, h.Mr350PdHeartbeatDelta2Max, h.Mr350MpptHeart)) for p in ("R351", "R354")),
    *((p, delta_pro) for p in ("DCA", "DCK", "DCE", "DCC", "DCU", "DCT", "DCG", "DCS", "DCF", "DCJ", "Z1", "R511")),
    *((p, (display_reports, mr521.DisplayPropertyUpload)) for p in ("MR51", "MR54")),
    ("Y711", (ultra_reports, yj751.AppShowHeartbeatReport)),
    ("P101", (display_reports, pd100.DisplayPropertyUpload)),
    *((p, river2) for p in ("R601", "R603", "R611", "R613", "R621", "R623")),
    *((p, river3) for p in ("R651", "R653", "R654", "R655", "R631", "R634", "R635")),
]


async def telemetry(prefix, family):
    serial = (prefix + "TEST00000000001")[:16]
    device = make_device(serial)
    make_reports, *messages = family
    version = getattr(device, "packet_version", 3)
    steps = []
    for reports in make_reports(*messages, serial):
        if reports == "settle":
            device._apply_missing_field_defaults() if device.fields_with_missing_default() else None
            steps.append(f"        .settle({reading(device)}),")
            continue
        encoded = []
        for source, command_set, command, payload in reports:
            sequence = bytes([rng.randint(1, 255), 1, 2, 3])
            wire = Packet(source, 0x21, command_set, command, payload, version=version, seq=sequence)
            # Models that unmask payloads get them masked, the others get them as they are.
            if (await device.packet_parse(wire.to_bytes())).payload != payload:
                wire.payload = bytes(b ^ sequence[0] for b in payload)
            parsed = await device.packet_parse(wire.to_bytes())
            assert parsed.payload == payload and await device.data_parse(parsed)
            encoded.append(f'"{wire.to_bytes().hex()}"')
        steps.append(f"        .receive([{', '.join(encoded)}],\n                 {reading(device)}),")
    return f'    TelemetryFixture(serial: "{serial}", steps: [\n' + "\n".join(steps) + "\n    ]),"


# Handshakes

class FakeClient:
    """Records what the original writes and answers like a station."""
    is_connected = True

    def __init__(self, conn, station):
        self.conn, self.station, self.log = conn, station, []
        self.services = MagicMock()

    async def write_gatt_char(self, characteristic, data, response=True):
        self.log.append(("send", bytes(data)))
        for reply in await self.station(bytes(data)):
            self.log.append(("receive", reply))
            await self.conn._on_notification(None, bytearray(reply))

    async def disconnect(self):
        pass


async def transcript(name, serial, encryption_type):
    device = make_device(serial)
    ours = ecdsa.SigningKey.from_string(b"\x00" + bytes(range(1, 21)), curve=ecdsa.SECP160r1)
    theirs = ecdsa.SigningKey.from_string(b"\x00" + bytes(range(101, 121)), curve=ecdsa.SECP160r1)
    version = getattr(device, "packet_version", 3)
    access = getattr(device, "auth_header_dst", 0x35)
    report = Packet(0x02, 0x21, 0x20, 0x02, bytes(range(40)), version=version, seq=b"\x07\x01\x02\x03")

    ble = MagicMock()
    ble.address = "AA:BB:CC:DD:EE:FF"
    conn = connection.Connection(ble, serial, ACCOUNT, AsyncMock(return_value=True), device.packet_parse,
                                 version, encryption_type, access)
    state = {"writes": 0}

    async def station(data):
        state["writes"] += 1
        n = state["writes"]
        simple = connection.SimplePacketAssembler.encode
        reply = lambda command: Packet(access, 0x21, 0x35, command, b"\x00", version=version)
        seal = lambda packet: state["sealer"].encode(packet)
        if encryption_type != 7:
            state["sealer"] = conn._create_frame_assembler()
            return [await seal(reply(0x89))] if n == 1 else [await seal(reply(0x86)), await seal(report)]
        if n == 1:
            return [simple(b"\x01\x00\x00" + theirs.get_verifying_key().to_string())]
        if n == 2:
            secret = ecdsa.ECDH(ecdsa.SECP160r1, theirs, ours.get_verifying_key()).generate_sharedsecret_bytes()
            iv, random_part, seed = hashlib.md5(secret).digest(), bytes(range(50, 66)), b"\x03\x05"
            key = await conn._gen_session_key(seed, random_part)
            state["sealer"] = assemblers.EncPacketAssembler(encryption.Type7Encryption(key, iv))
            sealed = await encryption.Type7Encryption(secret[:16], iv).encrypt(random_part + seed)
            return [simple(b"\x02" + sealed)]
        return [await seal(reply(0x89))] if n == 3 else [await seal(reply(0x86)), await seal(report)]

    client = FakeClient(conn, station)
    conn._client = client
    conn._inbox = asyncio.Queue()
    conn._set_state(connection.ConnectionState.CONNECTED)
    generate, ecdsa.SigningKey.generate = ecdsa.SigningKey.generate, lambda curve: ours
    try:
        await asyncio.wait_for(conn._run_auth(), 5)
    finally:
        ecdsa.SigningKey.generate = generate
    assert conn._state.authenticated, (conn._state, repr(conn._state_exception), client.log)
    await asyncio.sleep(0.01)
    lines = "\n".join(f'        .{kind}("{data.hex()}"),' for kind, data in client.log)
    return f'    TranscriptFixture(name: "{name}", serial: "{serial}", encryption: {encryption_type}, steps: [\n{lines}\n    ]),'


async def polling():
    device = make_device("DCATEST000000001")
    sent = []

    async def send(packet, **_):
        sent.append(packet.to_bytes().hex())
    device.send_packet = send
    await device.data_parse(Packet(0x03, 0x21, 0x03, 0x0E, bytes(200), version=2))
    await device.request_heartbeat()  # Sends nothing: the station still sleeps.
    await device.data_parse(Packet(0x03, 0x21, 0x32, 0x05, b"\x01", version=2))
    for _ in range(6):
        await device.request_heartbeat()
    return sent


async def main():
    key_table = b"".join(keydata.get8bytes(position) for position in range(0, 65280, 8))
    prefixes = sorted(p for p, _ in MODELS)
    for prefix in prefixes:
        assert prefix.encode() in eflib.device_class_from_sn(prefix + "TEST").SN_PREFIX
    battery_pack = PacketV4(0x30, 0x21, 0x40, 0x30, b"battery pack", v4_type_b=0x5C).to_bytes()
    out = ['// Generated with the code of ha-ef-ble: reports encoded with its message classes and decoded with its',
           '// device classes, transcripts recorded from its Connection. Every serial number and value is made up.',
           "",
           f'let keyTableMD5 = "{hashlib.md5(key_table).hexdigest()}"',
           "",
           f'let batteryPackPacket = "{battery_pack.hex()}"',
           "",
           "/// The original's names for the models we support.",
           "let originalModels: [String: String] = ["]
    out += [f'    "{p}": "{make_device((p + "TEST00000000001")[:16]).device}",' for p in prefixes]
    out += ["]", "", "/// What the original sends to a DELTA Pro after sign-in.", "let pollingFixture = ["]
    out += [f'    "{line}",' for line in await polling()]
    out += ["]", "", "let transcriptFixtures: [TranscriptFixture] = [",
            await transcript("DELTA 3, session key", "P231TEST00000001", 7),
            await transcript("DELTA Pro, session key", "DCATEST000000001", 7),
            await transcript("RIVER 2, serial key", "R601TEST00000001", 1),
            await transcript("DELTA 3, serial key", "P231TEST00000001", 1),
            await transcript("DELTA 2, no encryption", "R331TEST00000001", 0),
            "]", "", "let telemetryFixtures: [TelemetryFixture] = ["]
    for prefix, family in MODELS:
        out.append(await telemetry(prefix, family))
    out.append("]")
    OUTPUT.write_text("\n".join(out) + "\n")


asyncio.run(main())
