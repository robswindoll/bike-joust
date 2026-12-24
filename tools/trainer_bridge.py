#!/usr/bin/env python3
"""Bike Joust trainer bridge.

Reads power and cadence from a smart trainer over Bluetooth LE (standard GATT
Cycling Power Service, no vendor driver) and forwards them to the game as JSON
datagrams on UDP 127.0.0.1:47800:

    {"power_w": 212, "cadence_rpm": 87.4, "connected": true}

Usage:
    python trainer_bridge.py                 scan, connect to the KICKR, run
    python trainer_bridge.py --list          scan and list trainers, then exit
    python trainer_bridge.py --name TICKR    pick a device by part of its name
    python trainer_bridge.py --address XX:.. pick a device by address
    python trainer_bridge.py --simulate      no Bluetooth: send made-up data

Needs the "bleak" package (pip install bleak), except with --simulate.
Stop with Ctrl+C.

Layouts below were checked against the Bluetooth SIG assigned-numbers and GATT
Specification Supplement files (service_uuids.yaml, characteristic_uuids.yaml,
org.bluetooth.characteristic.cycling_power_measurement.yaml). GATT sends
multi-byte fields least significant byte first.
"""

import argparse
import asyncio
import json
import math
import socket
import struct
import sys
import time
from datetime import datetime
from pathlib import Path

# ---------------- tunables ----------------
UDP_ADDR = ("127.0.0.1", 47800)   # where the game listens
SCAN_SECONDS = 6.0                # length of one scan
RETRY_SECONDS = 3.0               # pause before scanning or connecting again
RESEND_SECONDS = 0.25             # repeat the latest values this often, so a late
                                  # notification does not look like a lost link
SILENT_SECONDS = 3.0              # trainer connected but silent this long: power 0
CADENCE_TIMEOUT = 3.0             # no new crank event for this long: cadence 0
DEFAULT_NAME = "KICKR"

# ---------------- Bluetooth SIG assigned numbers ----------------
BASE_UUID = "0000%04x-0000-1000-8000-00805f9b34fb"
CYCLING_POWER_SERVICE = BASE_UUID % 0x1818
FITNESS_MACHINE_SERVICE = BASE_UUID % 0x1826
CYCLING_POWER_MEASUREMENT = BASE_UUID % 0x2A63

# Cycling Power Measurement flag bits that put a field ahead of the crank data
FLAG_PEDAL_POWER_BALANCE = 1 << 0   # uint8
FLAG_ACCUMULATED_TORQUE = 1 << 2    # uint16
FLAG_WHEEL_REV_DATA = 1 << 4        # uint32 revolutions + uint16 time (1/2048 s)
FLAG_CRANK_REV_DATA = 1 << 5        # uint16 revolutions + uint16 time (1/1024 s)

SERVICES_FILE = Path(__file__).resolve().parent / "trainer_services.txt"


def parse_cycling_power_measurement(data: bytes) -> dict:
    """Decode one Cycling Power Measurement (0x2A63) value.

    Returns flags, power_w, and crank = (cumulative revolutions, last event
    time in 1/1024 s) or None when the trainer does not send crank data.
    """
    if len(data) < 4:
        raise ValueError("measurement shorter than 4 bytes: %s" % data.hex())
    flags, power = struct.unpack_from("<Hh", data, 0)   # uint16 flags, sint16 watts
    offset = 4
    if flags & FLAG_PEDAL_POWER_BALANCE:
        offset += 1
    if flags & FLAG_ACCUMULATED_TORQUE:
        offset += 2
    if flags & FLAG_WHEEL_REV_DATA:
        offset += 6
    crank = None
    if flags & FLAG_CRANK_REV_DATA:
        if len(data) < offset + 4:
            raise ValueError("crank data flagged but missing: %s" % data.hex())
        crank = struct.unpack_from("<HH", data, offset)
    return {"flags": flags, "power_w": power, "crank": crank}


class CadenceTracker:
    """Cadence from successive crank events; both counters wrap at 65536."""

    def __init__(self) -> None:
        self.rpm = 0.0
        self._last = None          # (revolutions, event time) of the last new event
        self._last_change = 0.0    # clock time of that event's arrival

    def update(self, crank, now: float) -> float:
        if self._last is None:
            self._last = crank
            self._last_change = now
            return self.rpm
        revs = (crank[0] - self._last[0]) & 0xFFFF
        ticks = (crank[1] - self._last[1]) & 0xFFFF
        if revs > 0 and ticks > 0:
            if revs <= 20:   # ignore a jump from a counter reset on the trainer
                self.rpm = revs * 60.0 * 1024.0 / ticks
            self._last = crank
            self._last_change = now
        elif now - self._last_change > CADENCE_TIMEOUT:
            self.rpm = 0.0   # same event repeated: the cranks have stopped
        return self.rpm


class Sender:
    """Sends the current state to the game."""

    def __init__(self) -> None:
        self._sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.power_w = 0
        self.cadence_rpm = 0.0
        self.connected = False

    def send(self) -> None:
        msg = {
            "power_w": self.power_w,
            "cadence_rpm": round(self.cadence_rpm, 1),
            "connected": self.connected,
        }
        try:
            self._sock.sendto(json.dumps(msg).encode("utf-8"), UDP_ADDR)
        except OSError:
            pass   # nothing listening yet is fine

    def lost(self) -> None:
        self.power_w = 0
        self.cadence_rpm = 0.0
        self.connected = False
        self.send()


def describe_services(client, name: str) -> str:
    """Every service and characteristic the device offers, as text."""
    lines = [
        "Bluetooth LE services offered by %s" % name,
        "Recorded %s by trainer_bridge.py" % datetime.now().strftime("%Y-%m-%d %H:%M"),
        "",
    ]
    for service in client.services:
        lines.append("SERVICE %s  %s" % (service.uuid, service.description))
        for ch in service.characteristics:
            lines.append("    CHARACTERISTIC %s  %-40s [%s]" % (
                ch.uuid, ch.description, ", ".join(ch.properties)))
    return "\n".join(lines) + "\n"


def is_trainer(device, adv) -> bool:
    uuids = [u.lower() for u in (adv.service_uuids or [])]
    return CYCLING_POWER_SERVICE in uuids or FITNESS_MACHINE_SERVICE in uuids


async def scan(args):
    """One scan. Returns the device to connect to, or None."""
    from bleak import BleakScanner

    print("Scanning for %.0f s ..." % SCAN_SECONDS)
    found = await BleakScanner.discover(timeout=SCAN_SECONDS, return_adv=True)
    trainers = []
    for device, adv in found.values():
        name = device.name or adv.local_name or ""
        wanted_name = args.name.lower() in name.lower() if name else False
        if is_trainer(device, adv) or wanted_name:
            trainers.append((device, adv, name))
    if not trainers:
        print("  No device advertising Cycling Power (0x1818) or Fitness Machine (0x1826).")
        print("  Is the trainer plugged in and awake (turn the pedals), and are Zwift")
        print("  and the Wahoo app closed?")
        return None
    for device, adv, name in trainers:
        uuids = [u.lower() for u in (adv.service_uuids or [])]
        offers = []
        if CYCLING_POWER_SERVICE in uuids:
            offers.append("Cycling Power")
        if FITNESS_MACHINE_SERVICE in uuids:
            offers.append("Fitness Machine")
        print("  found %-24s %s  rssi %s  advertises: %s" % (
            name or "(no name)", device.address, adv.rssi, ", ".join(offers) or "-"))
    if args.list:
        return None
    if args.address:
        picks = [t for t in trainers if t[0].address.lower() == args.address.lower()]
    else:
        picks = [t for t in trainers if args.name.lower() in t[2].lower()]
        if not picks and len(trainers) == 1:
            picks = trainers
    if not picks:
        print("  None of these matches. Choose one with --name or --address.")
        return None
    if len(picks) > 1:
        picks.sort(key=lambda t: t[1].rssi or -999, reverse=True)
        print("  Several match; taking the strongest signal.")
    return picks[0][0]


async def run_connection(device, sender: Sender, state: dict) -> None:
    """Connect, forward measurements, return when the link drops."""
    from bleak import BleakClient

    loop = asyncio.get_running_loop()
    dropped = asyncio.Event()
    name = device.name or device.address
    cadence = CadenceTracker()
    last_data = [time.monotonic()]
    told = {"crank": False, "error": False}

    def on_measurement(_sender, data: bytearray) -> None:
        now = time.monotonic()
        try:
            m = parse_cycling_power_measurement(bytes(data))
        except ValueError as err:
            if not told["error"]:
                print("  Skipping a measurement I cannot decode: %s" % err)
                told["error"] = True
            return
        last_data[0] = now
        sender.power_w = m["power_w"]
        if m["crank"] is not None:
            sender.cadence_rpm = cadence.update(m["crank"], now)
        elif not told["crank"]:
            print("  This trainer sends no crank data in Cycling Power Measurement")
            print("  (flags 0x%04x), so cadence will read 0." % m["flags"])
            told["crank"] = True
        sender.connected = True
        sender.send()

    print("Connecting to %s ..." % name)
    async with BleakClient(
        device, disconnected_callback=lambda _c: loop.call_soon_threadsafe(dropped.set)
    ) as client:
        if not state["services_saved"]:
            text = describe_services(client, name)
            print(text)
            SERVICES_FILE.write_text(text, encoding="utf-8")
            print("Saved that list to %s" % SERVICES_FILE)
            has_ftms = client.services.get_service(FITNESS_MACHINE_SERVICE) is not None
            print("Fitness Machine service (0x1826): %s" % (
                "PRESENT - resistance control is possible" if has_ftms else "NOT offered"))
            state["services_saved"] = True
        if client.services.get_characteristic(CYCLING_POWER_MEASUREMENT) is None:
            # Seen on a KICKR CORE going to sleep: Windows connects but lists
            # only part of the services. Treat it as a failed connection and
            # retry; the trainer answers properly once it is awake again.
            raise RuntimeError(
                "connected, but Cycling Power Measurement (0x2A63) was not listed "
                "(trainer asleep or still waking?)")
        await client.start_notify(CYCLING_POWER_MEASUREMENT, on_measurement)
        print("Connected. Sending power and cadence to the game on UDP %s:%d. Ctrl+C stops." % UDP_ADDR)
        last_print = 0.0
        while not dropped.is_set():
            try:
                await asyncio.wait_for(dropped.wait(), timeout=RESEND_SECONDS)
            except asyncio.TimeoutError:
                pass
            now = time.monotonic()
            if now - last_data[0] > SILENT_SECONDS:
                sender.power_w = 0
                sender.cadence_rpm = 0.0
            sender.connected = True
            sender.send()
            if now - last_print >= 1.0:
                last_print = now
                print("  %4d W   %5.1f rpm   " % (sender.power_w, sender.cadence_rpm), end="\r", flush=True)
    print("\nLink to %s dropped." % name)


async def run_bluetooth(args, sender: Sender) -> None:
    try:
        import bleak  # noqa: F401
    except ImportError:
        print('The "bleak" package is not installed. Install it with:  python -m pip install bleak')
        sys.exit(1)
    state = {"services_saved": False, "give_up": False}
    while not state["give_up"]:
        sender.lost()
        try:
            device = await scan(args)
            if args.list:
                return
            if device is not None:
                await run_connection(device, sender, state)
        except asyncio.CancelledError:
            raise
        except Exception as err:   # Bluetooth errors vary by adapter; report and retry
            print("\nBluetooth error: %s: %s" % (type(err).__name__, err))
        sender.lost()
        if not state["give_up"]:
            print("Trying again in %.0f s ..." % RETRY_SECONDS)
            await asyncio.sleep(RETRY_SECONDS)


async def run_simulation(sender: Sender) -> None:
    print("Simulating a trainer (no Bluetooth). Sending to UDP %s:%d. Ctrl+C stops." % UDP_ADDR)
    start = time.monotonic()
    while True:
        t = time.monotonic() - start
        sender.power_w = int(200 + 60 * math.sin(t * 0.5))
        sender.cadence_rpm = 85.0 + 10.0 * math.sin(t * 0.3)
        sender.connected = True
        sender.send()
        await asyncio.sleep(RESEND_SECONDS)


def main() -> None:
    ap = argparse.ArgumentParser(description="Bike Joust smart-trainer bridge")
    ap.add_argument("--name", default=DEFAULT_NAME, help="part of the trainer's name (default %(default)s)")
    ap.add_argument("--address", help="Bluetooth address of the trainer, instead of a name")
    ap.add_argument("--list", action="store_true", help="scan, list trainers, and exit")
    ap.add_argument("--simulate", action="store_true", help="send made-up data without Bluetooth")
    args = ap.parse_args()
    sender = Sender()
    try:
        asyncio.run(run_simulation(sender) if args.simulate else run_bluetooth(args, sender))
    except KeyboardInterrupt:
        print("\nStopped.")
    finally:
        sender.lost()   # tell the game the trainer is gone


if __name__ == "__main__":
    main()
