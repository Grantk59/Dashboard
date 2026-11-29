#!/usr/bin/env python3
"""Mock Shure ULX-D receiver speaking the TCP 2202 command-string protocol.

Run it on a Mac/PC on the same Wi-Fi as your iPhone and the app will discover it:

    python3 tools/mock_ulxd.py --channels 4 --name "Mock Rack"

Supports: GET [ch] ALL | GET [ch] <KEY> | SET <ch> METER_RATE <ms> | SET <ch> CHAN_NAME {..}
and pushes `< SAMPLE ch ALL <ant> <rf> <af> >` at the requested meter rate.
"""
import argparse
import asyncio
import random
import re

DEVICE_KEYS = ["DEVICE_ID", "FW_VER"]
CHANNEL_KEYS = [
    "CHAN_NAME", "TX_TYPE", "BATT_BARS", "BATT_CHARGE", "BATT_RUN_TIME", "BATT_TYPE",
    "RX_RF_LVL", "AUDIO_LVL", "RF_ANTENNA", "FREQUENCY", "GROUP_CHAN", "AUDIO_GAIN",
    "INTERFERENCE_STATUS", "ENCRYPTION_WARNING",
]
NAMES = ["Lead Vox", "BGV 1", "Pastor", "Host", "Guitar", "Podium"]
TX_TYPES = ["ULXD2", "ULXD1", "ULXD2", "ULXD1"]


class Client:
    def __init__(self, writer):
        self.writer = writer
        self.rates = {}


class MockReceiver:
    def __init__(self, name, channels):
        self.dev = {"DEVICE_ID": name, "FW_VER": "2.7.6.0"}
        self.ch = {}
        for i in range(1, channels + 1):
            self.ch[i] = {
                "CHAN_NAME": NAMES[(i - 1) % len(NAMES)],
                "TX_TYPE": TX_TYPES[(i - 1) % len(TX_TYPES)],
                "BATT_BARS": 5, "BATT_CHARGE": random.randint(15, 100),
                "BATT_RUN_TIME": 0, "BATT_TYPE": "LION",
                "RX_RF_LVL": 90, "AUDIO_LVL": 20, "RF_ANTENNA": "AX",
                "FREQUENCY": 470125 + i * 1375, "GROUP_CHAN": f"01,{i:02d}",
                "AUDIO_GAIN": 18, "INTERFERENCE_STATUS": "NONE", "ENCRYPTION_WARNING": "OFF",
            }
            self.recompute_battery(i)
        # Channel 4 (if present) starts with its transmitter off.
        if channels >= 4:
            self.tx_off(4)
        self.clients = set()

    def recompute_battery(self, i):
        c = self.ch[i]
        pct = c["BATT_CHARGE"]
        c["BATT_RUN_TIME"] = int(pct * 6)  # ~10 h full
        c["BATT_BARS"] = min(5, max(0, (pct + 19) // 20))

    def tx_off(self, i):
        c = self.ch[i]
        c.update(TX_TYPE="UNKNOWN", BATT_BARS=255, BATT_CHARGE=255, BATT_RUN_TIME=65535,
                 BATT_TYPE="UNKN", RX_RF_LVL=0, AUDIO_LVL=0, RF_ANTENNA="XX")

    @staticmethod
    def fmt(key, val):
        if key in ("DEVICE_ID", "CHAN_NAME"):
            width = 31 if key == "CHAN_NAME" else 8
            return "{" + str(val).ljust(width) + "}"
        if key == "FW_VER":
            return "{" + val + "}"
        if key == "BATT_RUN_TIME":
            return f"{val:05d}"
        if key == "FREQUENCY":
            return f"{val:07d}"
        if isinstance(val, int):
            return f"{val:03d}"
        return str(val)

    def rep(self, ch, key):
        if ch == 0:
            return f"< REP {key} {self.fmt(key, self.dev[key])} >"
        return f"< REP {ch} {key} {self.fmt(key, self.ch[ch][key])} >"

    def handle(self, client, cmd):
        tokens = re.findall(r"\{[^}]*\}|\S+", cmd)
        if not tokens:
            return []
        verb, args = tokens[0], tokens[1:]
        ch = 0
        if args and args[0].isdigit():
            ch = int(args.pop(0))
        if not args:
            return ["< REP ERR >"]
        key = args[0]
        chans = list(self.ch) if ch == 0 else [ch]
        if ch and ch not in self.ch:
            return ["< REP ERR >"]
        if verb == "GET":
            if key == "ALL":
                out = [self.rep(0, k) for k in DEVICE_KEYS] if ch == 0 else []
                out += [self.rep(c, k) for c in chans for k in CHANNEL_KEYS]
                return out
            if key in self.dev and ch == 0:
                return [self.rep(0, key)]
            if key in CHANNEL_KEYS:
                return [self.rep(c, key) for c in chans]
            return ["< REP ERR >"]
        if verb == "SET" and len(args) >= 2:
            val = args[1]
            if key == "METER_RATE":
                for c in chans:
                    client.rates[c] = int(val)
                return [f"< REP {c} METER_RATE {int(val):05d} >" for c in chans]
            if key == "CHAN_NAME":
                for c in chans:
                    self.ch[c]["CHAN_NAME"] = val.strip("{}").strip()
                return [self.rep(c, key) for c in chans]
        return ["< REP ERR >"]

    async def broadcast(self, line):
        for cl in list(self.clients):
            try:
                cl.writer.write(line.encode())
                await cl.writer.drain()
            except Exception:
                self.clients.discard(cl)

    async def simulate(self):
        """Slow changes (battery drain, TX on/off) pushed as REPs, like the real unit."""
        while True:
            await asyncio.sleep(5)
            for i, c in self.ch.items():
                if c["TX_TYPE"] == "UNKNOWN":
                    continue
                if random.random() < 0.3 and c["BATT_CHARGE"] > 0:
                    c["BATT_CHARGE"] -= 1
                    self.recompute_battery(i)
                    for k in ("BATT_CHARGE", "BATT_RUN_TIME", "BATT_BARS"):
                        await self.broadcast(self.rep(i, k))

    async def meter(self, client):
        ticks = {}
        while True:
            await asyncio.sleep(0.1)
            for c, rate in list(client.rates.items()):
                if rate <= 0:
                    continue
                ticks[c] = ticks.get(c, 0) + 100
                if ticks[c] < rate:
                    continue
                ticks[c] = 0
                s = self.ch[c]
                if s["TX_TYPE"] == "UNKNOWN":
                    ant, rf, af = "XX", random.randint(0, 8), 0
                else:
                    ant = random.choice(["AX", "XB", "AX", "XB", "AB"])
                    rf = max(0, min(115, 85 + random.randint(-12, 12)))
                    af = max(0, min(50, int(random.gauss(26, 8))))
                    s["RF_ANTENNA"] = ant
                line = f"< SAMPLE {c} ALL {ant} {rf:03d} {af:03d} >"
                client.writer.write(line.encode())
            try:
                await client.writer.drain()
            except Exception:
                return

    async def serve_client(self, reader, writer):
        peer = writer.get_extra_info("peername")
        print(f"client connected: {peer}")
        client = Client(writer)
        self.clients.add(client)
        meter_task = asyncio.create_task(self.meter(client))
        buf = ""
        try:
            while True:
                data = await reader.read(4096)
                if not data:
                    break
                buf += data.decode(errors="replace")
                while ">" in buf:
                    frame, buf = buf.split(">", 1)
                    if "<" not in frame:
                        continue
                    cmd = frame[frame.rindex("<") + 1:].strip()
                    for line in self.handle(client, cmd):
                        writer.write(line.encode())
                    await writer.drain()
        except (ConnectionError, asyncio.IncompleteReadError):
            pass
        finally:
            meter_task.cancel()
            self.clients.discard(client)
            writer.close()
            print(f"client disconnected: {peer}")


async def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=2202)
    ap.add_argument("--channels", type=int, choices=[1, 2, 4], default=4)
    ap.add_argument("--name", default="Mock ULXD")
    a = ap.parse_args()
    rx = MockReceiver(a.name, a.channels)
    server = await asyncio.start_server(rx.serve_client, a.host, a.port)
    suffix = {1: "", 2: "D", 4: "Q"}[a.channels]
    print(f"Mock ULXD4{suffix} '{a.name}' listening on {a.host}:{a.port}")
    asyncio.create_task(rx.simulate())
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
