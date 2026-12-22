#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Summarise the outbound traffic of a guest from a QEMU filter-dump pcap.

Usage: analyze.py CAPTURE.pcap ALLOWLIST GUEST_IP

Lists every connection the guest started: TCP connections (SYN without
ACK), UDP flows and DNS queries, with the names learnt from DNS answers.
Traffic started from outside (for example the SSH connections of the test
harness through a host forward) is not outbound and is not listed. Exits 1
when a connection matches no allow-list line. Uses only the standard
library.

Allow-list lines: "PROTO HOST PORT  # comment", where PROTO is tcp, udp or
dns, HOST an address, "*" or (for dns) a query name, and PORT a number or
"*" (ignored for dns).
"""

import ipaddress
import struct
import sys
from collections import OrderedDict


def read_pcap(path):
    with open(path, "rb") as handle:
        header = handle.read(24)
        if len(header) < 24:
            return
        magic = struct.unpack("<I", header[:4])[0]
        if magic in (0xA1B2C3D4, 0xA1B23C4D):
            endian = "<"
        else:
            endian = ">"
        nano = magic in (0xA1B23C4D, 0x4D3CB2A1)
        linktype = struct.unpack(endian + "I", header[20:24])[0]
        if linktype != 1:
            raise SystemExit(f"unsupported pcap link type {linktype}")
        while True:
            record = handle.read(16)
            if len(record) < 16:
                return
            seconds, fraction, captured, _ = struct.unpack(endian + "IIII", record)
            data = handle.read(captured)
            yield seconds + fraction / (1e9 if nano else 1e6), data


def parse_name(payload, offset):
    labels = []
    jumps = 0
    while offset < len(payload):
        length = payload[offset]
        if length == 0:
            return ".".join(labels), offset + 1
        if length & 0xC0 == 0xC0:
            pointer = struct.unpack("!H", payload[offset:offset + 2])[0] & 0x3FFF
            name, _ = parse_name(payload, pointer) if jumps < 10 else ("", 0)
            labels.append(name)
            return ".".join(label for label in labels if label), offset + 2
        labels.append(payload[offset + 1:offset + 1 + length].decode("ascii", "replace"))
        offset += 1 + length
    return ".".join(labels), offset


def parse_dns(payload):
    """Return (is_response, query names, {address: name}) of a DNS message."""
    if len(payload) < 12:
        return False, [], {}
    flags, questions, answers = struct.unpack("!HHH", payload[2:8])
    offset = 12
    names = []
    for _ in range(questions):
        name, offset = parse_name(payload, offset)
        names.append(name)
        offset += 4
    addresses = {}
    for _ in range(answers):
        if offset >= len(payload):
            break
        _, offset = parse_name(payload, offset)
        rtype, _, _, length = struct.unpack("!HHIH", payload[offset:offset + 10])
        offset += 10
        rdata = payload[offset:offset + length]
        offset += length
        if rtype == 1 and length == 4:
            addresses[str(ipaddress.IPv4Address(rdata))] = names[0] if names else ""
        elif rtype == 28 and length == 16:
            addresses[str(ipaddress.IPv6Address(rdata))] = names[0] if names else ""
    return bool(flags & 0x8000), names, addresses


def packets(path):
    """Yield (time, proto, src, sport, dst, dport, tcp_flags, payload)."""
    for stamp, frame in read_pcap(path):
        if len(frame) < 14:
            continue
        ethertype = struct.unpack("!H", frame[12:14])[0]
        if ethertype == 0x0800 and len(frame) >= 34:
            ihl = (frame[14] & 0x0F) * 4
            proto = frame[23]
            src = str(ipaddress.IPv4Address(frame[26:30]))
            dst = str(ipaddress.IPv4Address(frame[30:34]))
            body = frame[14 + ihl:]
        elif ethertype == 0x86DD and len(frame) >= 54:
            proto = frame[20]
            src = str(ipaddress.IPv6Address(frame[22:38]))
            dst = str(ipaddress.IPv6Address(frame[38:54]))
            body = frame[54:]
        else:
            continue
        if proto == 6 and len(body) >= 20:
            sport, dport = struct.unpack("!HH", body[:4])
            offset = (body[12] >> 4) * 4
            yield stamp, "tcp", src, sport, dst, dport, body[13], body[offset:]
        elif proto == 17 and len(body) >= 8:
            sport, dport = struct.unpack("!HH", body[:4])
            yield stamp, "udp", src, sport, dst, dport, 0, body[8:]


def load_allowlist(path):
    rules = []
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            line = line.split("#", 1)[0].split()
            if len(line) == 3:
                rules.append(tuple(line))
    return rules


def allowed(rules, proto, host, port):
    for rule_proto, rule_host, rule_port in rules:
        if rule_proto != proto:
            continue
        if rule_host not in ("*", host):
            continue
        if proto == "dns" or rule_port in ("*", str(port)):
            return True
    return False


def main(argv):
    if len(argv) != 4:
        sys.stderr.write(__doc__)
        return 2
    capture, allowlist, guest = argv[1:]
    rules = load_allowlist(allowlist)
    names = {}
    flows = OrderedDict()
    start = None
    for stamp, proto, src, sport, dst, dport, flags, payload in packets(capture):
        start = stamp if start is None else start
        if proto == "udp" and 53 in (sport, dport):
            response, queries, addresses = parse_dns(payload)
            names.update(addresses)
            if not response and src == guest:
                for query in queries:
                    key = ("dns", query, 53)
                    flows.setdefault(key, [stamp - start, 0])[1] += 1
            continue
        if src != guest:
            continue
        if proto == "tcp" and not (flags & 0x02 and not flags & 0x10):
            continue
        key = (proto, dst, dport)
        flows.setdefault(key, [stamp - start, 0])[1] += 1

    failures = 0
    print(f"{'status':8}{'proto':6}{'destination':42}{'port':>6}{'first s':>9}{'count':>7}  name")
    for (proto, host, port), (first, count) in flows.items():
        ok = allowed(rules, proto, host, port)
        failures += 0 if ok else 1
        label = "" if proto == "dns" else names.get(host, "")
        print(f"{'allowed' if ok else 'UNKNOWN':8}{proto:6}{host:42}{port:>6}{first:>9.1f}{count:>7}  {label}")
    print(f"\n{len(flows)} outbound flows, {failures} not in the allow-list")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
