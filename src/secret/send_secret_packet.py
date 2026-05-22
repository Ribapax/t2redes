#!/usr/bin/env python3
import argparse
import binascii

from scapy.all import Ether, Raw, sendp


ETHERTYPE_SECRET_SET = 0x88B5
ETHERTYPE_SECRET_MSG = 0x88B6
DEFAULT_SRC = "00:00:00:00:00:01"
DEFAULT_DST = "00:00:00:00:00:02"


def parse_token(value):
    normalized = value.removeprefix("0x").replace(":", "").replace("-", "")
    if len(normalized) == 32:
        try:
            return binascii.unhexlify(normalized)
        except binascii.Error:
            pass

    token = value.encode("utf-8")
    if len(token) != 16:
        raise argparse.ArgumentTypeError(
            "token must be 16 UTF-8 bytes or 32 hexadecimal digits"
        )
    return token


def build_packet(args):
    ether_type = ETHERTYPE_SECRET_SET if args.mode == "set" else ETHERTYPE_SECRET_MSG
    payload = args.token
    if args.mode == "send":
        payload += args.payload.encode("utf-8")

    return Ether(src=args.src, dst=args.dst, type=ether_type) / Raw(payload)


def main():
    parser = argparse.ArgumentParser(
        description="Send secret tunnel packets to the Tofino simulator."
    )
    parser.add_argument("mode", choices=["set", "send"], help="set token or send message")
    parser.add_argument("--iface", default="veth0", help="source veth interface")
    parser.add_argument("--src", default=DEFAULT_SRC, help="source MAC address")
    parser.add_argument("--dst", default=DEFAULT_DST, help="destination MAC address")
    parser.add_argument("--token", required=True, type=parse_token, help="16-byte token")
    parser.add_argument("--payload", default="hello", help="message payload for send mode")
    parser.add_argument("--count", type=int, default=1, help="number of packets to send")
    args = parser.parse_args()

    packet = build_packet(args)
    sendp(packet, iface=args.iface, count=args.count, verbose=False)


if __name__ == "__main__":
    main()
