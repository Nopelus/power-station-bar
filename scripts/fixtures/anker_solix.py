"""Writes Fixtures.swift for the Anker SOLIX driver tests with the code of SolixBLE.

Usage: python scripts/fixtures/anker_solix.py <SolixBLE checkout> <output file>

Telemetry comes from the captures in SolixBLE's own tests and is decoded with its own device classes.
Handshakes come from its device classes talking to a fake Bluetooth client that replays recorded replies.
Serial numbers, addresses and clock digits are replaced with zeros. Needs the packages from the checkout's
pyproject.toml and requirements_dev.txt. Output is the same on every run.
"""
import asyncio
import logging
import re
import sys
from pathlib import Path
from unittest import mock

from cryptography.hazmat.primitives.asymmetric.ec import SECP256R1, derive_private_key

ROOT, OUTPUT = Path(sys.argv[1]), Path(sys.argv[2])
sys.path.insert(0, str(ROOT))

from SolixBLE import C300, C300DC, C800, C1000, C1000G2, F3800, ChargingStatus, ChargingStatusF3800, PortStatus
from SolixBLE.const import FALLBACK_TZ
from SolixBLE.constructs import Parameters
from SolixBLE.protocols import EncryptedOuter, PlainOuter
from SolixBLE.protocols.outer import AAD, STATIC_KEYS
from SolixBLE.utilities import cbc_encrypt, gcm_encrypt
from tests import const, test_devices, test_pairing
from tests.helpers import build_frame

logging.disable(logging.CRITICAL)

MODELS = {C300: "C300", C300DC: "C300 DC", C800: "C800", C1000: "C1000", C1000G2: "C1000 Gen 2", F3800: "F3800"}
USB_SOCKETS = ("c1", "c2", "c3", "c4", "a1", "a2")
ACTIVITIES = {
    ChargingStatus.IDLE: "idle",
    ChargingStatus.DISCHARGING: "discharging",
    ChargingStatus.CHARGING: "charging",
}
UNKNOWN_WATTS = 0xFFFF  # SolixBLE passes these two on as numbers; the driver has to report nothing.
UNKNOWN_HOURS = 6553.5


# Telemetry

def without_identifiers(payload):
    """Zeroes the serial numbers, and the digits of the clock that some models report as text."""
    data = bytes.fromhex(payload)
    data = re.sub(rb"A(PC|ZV)[0-9A-Z]{13,14}", lambda match: b"0" * len(match[0]), data)
    data = re.sub(rb"(\xfd\x0e\x00)[0-9]{13}", lambda match: match[1] + b"0" * 13, data)
    return data.hex()


def captures():
    """SolixBLE's telemetry captures of our models: name to device class and payload."""
    parameters = next(mark for mark in test_devices.test_values.pytestmark if mark.name == "parametrize").args[1]
    return {
        case.id: (case.values[0], without_identifiers(case.values[1]))
        for case in parameters if case.values[0] in MODELS
    }


def watts(device, name):
    value = getattr(device, name, None)
    return None if value == UNKNOWN_WATTS else value


def total(values):
    """The sum of what is known. Zero for no values, None when all of them are unknown."""
    known = [value for value in values if value is not None]
    return sum(known) if known or not values else None


def ports(device):
    sockets = [socket for socket in USB_SOCKETS if hasattr(device, f"usb_{socket}_power")]
    charging = [s for s in sockets if getattr(device, f"usb_port_{s}", None) == PortStatus.INPUT]
    usb = {socket: watts(device, f"usb_{socket}_power") for socket in sockets}
    values = {
        "acIn": watts(device, "ac_power_in"),
        "solarIn": watts(device, "solar_power_in"),
        "acOut": watts(device, "ac_power_out"),
        "usbOut": total([usb[socket] for socket in sockets if socket not in charging]),
        "usbIn": total([usb[socket] for socket in charging]) if hasattr(device, "usb_port_c1") else None,
        "dcOut": watts(device, "dc_power_out"),
    }
    return {port: value for port, value in values.items() if value is not None}


def activity(device, power_in, power_out):
    """SolixBLE has a status for some models only. The rest follows the rules of the driver."""
    if isinstance(device, F3800):
        sources = (ChargingStatusF3800.SOLAR, ChargingStatusF3800.AC, ChargingStatusF3800.BOTH)
        if device.charging_status in sources:
            return "charging"
        return "discharging" if power_out > 0 else "idle"
    if hasattr(device, "charging_status"):
        return ACTIVITIES[device.charging_status]
    if power_in == power_out:
        return "idle"
    return "charging" if power_in > power_out else "discharging"


def swift(value):
    return "nil" if value is None else str(value)


def telemetry(name, cls, payload):
    device = cls(const.MOCK_BLE_DEVICE)
    device._data = Parameters.parse(bytes.fromhex(payload))
    values = ports(device)
    if hasattr(device, "power_in"):
        power_in = watts(device, "power_in")
    else:
        power_in = values["acIn"] + values["solarIn"] + values["usbIn"]
    power_out = watts(device, "power_out")
    state = activity(device, power_in, power_out)
    hours = getattr(device, "time_remaining", UNKNOWN_HOURS)
    minutes = None if hours == UNKNOWN_HOURS else round(hours * 60)
    battery = device.battery_percentage if 0 <= device.battery_percentage <= 100 else None
    return [
        "        TelemetryFixture(",
        f'            "{name}", model: "{MODELS[cls]}",',
        f'            payload: "{payload}",',
        f"            battery: {swift(battery)}, input: {swift(power_in)}, output: {swift(power_out)},",
        "            ports: [" + ", ".join(f".{port}: {value}" for port, value in values.items()) + "],",
        f"            activity: .{state}, minutesToFull: {swift(minutes if state == 'charging' else None)}, "
        f"minutesToEmpty: {swift(minutes if state == 'discharging' else None)},",
        f"            temperature: {device.temperature}",
        "        ),",
    ]


# Handshakes

SERIAL = b"0" * 16
DEVICE_INFO = "00a10103a2054553503332a307302e302e302e33a410" + SERIAL.hex() + "a506" + "00" * 6
AES_CAPABILITY = "00a10102a202fd00a30104a40101"
AES_KEY_REPLY = "00a11000112233445566778899aabbccddeeff"
FRAGMENT_SIZE = 242


class FakeClient:
    is_connected = True

    def __init__(self):
        self.written = []

    async def write_gatt_char(self, _characteristic, data):
        self.written.append(bytes(data).hex())


def reply(command, payload):
    return build_frame("030001", command, payload).hex()


def sealed_reply(command, payload):
    """A reply under the key that every station knows."""
    return reply(command, gcm_encrypt(STATIC_KEYS.key, STATIC_KEYS.nonce, AAD, bytes.fromhex(payload)))


def fragments(message, sealed):
    parts = [sealed[start:start + FRAGMENT_SIZE] for start in range(0, len(sealed), FRAGMENT_SIZE)]
    return [
        build_frame("03010f", f"c{message}", bytes([number << 4 | len(parts)]) + part).hex()
        for number, part in enumerate(parts, start=1)
    ]


async def handshake(name, cls, outer, private_key, timestamp, received, request, update):
    """Replays `received`, asks for the status with `request`, then delivers `update`: a message and its payload."""
    device = cls(const.MOCK_BLE_DEVICE)
    device._outer_class = outer
    client = device._client = FakeClient()
    message, payload = update

    async def receive(frame):
        await device._process_notification(client, 0, bytearray.fromhex(frame))

    with mock.patch.multiple(
        cls,
        _timestamp=mock.Mock(return_value=bytes.fromhex(timestamp)),
        _timezone_offset=mock.Mock(return_value=bytes(4)),
        _posix_timezone=mock.Mock(return_value=FALLBACK_TZ),
        _generate_private_key=mock.Mock(return_value=derive_private_key(int(private_key, 16), SECP256R1())),
    ):
        await device._initiate_negotiations()
        for frame in received:
            await receive(frame)
        assert device.negotiated, name
        await device._send_command(cmd=request, parameters={"a1": {"value": "21"}})
        frames = fragments(message, device._session.encrypt(bytes.fromhex(payload)))
        for frame in frames:
            await receive(frame)
        assert device._data == Parameters.parse(bytes.fromhex(payload)), name

    def array(values):
        return "[\n" + "".join(f'            "{value}",\n' for value in values) + "        ]"

    return [
        f"    static let {name} = HandshakeFixture(",
        f'        model: "{MODELS[cls]}", opening: .{outer.name},',
        f"        time: {int.from_bytes(bytes.fromhex(timestamp), 'little')},",
        f'        privateKey: "{private_key}",',
        f"        sent: {array(client.written)},",
        f"        received: {array(received)},",
        f"        telemetry: {array(frames)}",
        "    )",
        "",
    ]


async def handshakes(payloads):
    solix = [replies[0] for replies in list(const.NEGOTIATION_RESPONSES_SOLIX.values())[:5]]
    solix[2] = reply("0829", bytes.fromhex(DEVICE_INFO))
    prime = [replies[0] for replies in list(const.NEGOTIATION_RESPONSES_PRIME.values())[:7]]
    prime[2] = sealed_reply("4829", DEVICE_INFO)

    bootstrap_key = F3800._UUID_STRING.encode()[:16]
    plain_aes = [
        solix[0], reply("0803", bytes.fromhex(AES_CAPABILITY)), solix[2], solix[3],
        reply("4822", cbc_encrypt(bootstrap_key, SERIAL, bytes.fromhex(AES_KEY_REPLY))),
    ]
    encrypted_aes = [
        prime[0], sealed_reply("4803", AES_CAPABILITY), prime[2], prime[3], sealed_reply("4822", AES_KEY_REPLY),
    ]
    solix_key, prime_key = const.SOLIX_TEST_PRIVATE_KEY, const.PRIME_TEST_PRIVATE_KEY
    solix_time, prime_time = "42ad8c69", "ef79b569"
    c1000 = ("402", payloads["c1000_ac_load"])
    gen2 = ("421", payloads["c1000g2_dc_on"])
    f3800 = ("840", payloads["f3800_plus_discharging_ac_dc_usb_a_loads"])
    return [
        "    /// The replies of a real C1000 except for its serial number and address.",
        *await handshake("plainECDH", C1000, PlainOuter, solix_key, solix_time, solix, "4040", c1000),
        "    /// The replies of a real Anker charger, the only recording there is of this handshake.",
        *await handshake("encryptedECDH", C1000G2, EncryptedOuter, prime_key, prime_time, prime, "4100", gen2),
        "    /// Made up from the tests of SolixBLE.",
        *await handshake("plainAES", F3800, PlainOuter, solix_key, solix_time, plain_aes, "4040", f3800),
        "    /// Made up from the tests of SolixBLE.",
        *await handshake("encryptedAES", F3800, EncryptedOuter, solix_key, solix_time, encrypted_aes, "4040", f3800),
        "    /// Answers to the last request of `encryptedECDH`: press the button, and the grant that follows.",
        f'    static let confirmationNeeded = "{test_pairing.CONFIRM_4827_FRAME}"',
        f'    static let granted = "{test_pairing.GRANT_4827_FRAME}"',
    ]


async def main():
    cases = captures()
    lines = [
        "import StationKit",
        "@testable import AnkerSolix",
        "",
        "// Written by a script that ran SolixBLE 4.0.0b5 on these bytes. Serial numbers and addresses are zeroed.",
        "",
        "extension TelemetryFixture {",
        "    static let all: [TelemetryFixture] = [",
    ]
    for name, (cls, payload) in cases.items():
        lines += telemetry(name, cls, payload)
    lines += ["    ]", "}", "", "extension HandshakeFixture {"]
    lines += await handshakes({name: payload for name, (_, payload) in cases.items()})
    lines.append("}")
    OUTPUT.write_text("\n".join(lines) + "\n")


asyncio.run(main())
