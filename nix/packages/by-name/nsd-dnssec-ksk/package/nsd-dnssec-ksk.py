"""
Offline KSK Tool to accompany [nsd-dnssec](/nix/modules/nixos/services/networking/nsd-dnssec.nix).

The key-signing key (KSK) never touches the name server. In an offline
session it signs the zone's DNSKEY RRset for a series of time windows.

The result (a signed keyset file) is public data that nsd-dnssec splices
into the zone it signs with the online zone-signing key (ZSK).

Commands:
    generate    Create a KSK (run air-gapped), write it as PEM for the backup
                and print its DNSKEY and DS.

    verify      Check a signed keyset file against the trusted KSKs.

    sign        Sign a keyset for consecutive windows with one or more KSKs
                from PEM files, or with one KSK through PKCS#11.

                ! Only secure hardware without any known vulnerabilities
                ! must be used.
                !
                ! YubiKey 5 with Firmware version below 5.7.0 IS VULNERABLE to
                ! private key extraction (CVE-2024-45678) and MUST NOT BE USED.

    current     Print the bundle valid now (used by the signer at runtime).
"""

import argparse
import datetime
import getpass
import hashlib
import os
import sys

import dns.dnssec
import dns.exception
import dns.name
import dns.rdataclass
import dns.rdatatype
import dns.rrset
import dns.zone
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec, ed25519
from dns.dnssecalgs.base import GenericPrivateKey
from dns.dnssectypes import Algorithm

# name: (DNSSEC algorithm, key generator, digest for PKCS#11 or None)
ALGORITHMS = {
    "ECDSAP256SHA256": (Algorithm.ECDSAP256SHA256, lambda: ec.generate_private_key(ec.SECP256R1()), "sha256"),
    "ECDSAP384SHA384": (Algorithm.ECDSAP384SHA384, lambda: ec.generate_private_key(ec.SECP384R1()), "sha384"),
    "ED25519": (Algorithm.ED25519, ed25519.Ed25519PrivateKey.generate, None),
}
TIME = "%Y%m%d%H%M%S"
HEADER = ";; bundle"


def die(message):
    print(f"nsd-dnssec-ksk: {message}", file=sys.stderr)
    sys.exit(1)


def utc(text):
    return datetime.datetime.strptime(text, TIME).replace(tzinfo=datetime.timezone.utc)


def stamp(when):
    return when.strftime(TIME)


def zone_name(text):
    return dns.name.from_text(text.rstrip(".") + ".")


def to_text(rrset):
    # One record per line, base64 not split, so line-based tools can read it.
    return rrset.to_text(chunksize=0)


def parse_records(text, origin):
    """Parse zone-file records (no SOA needed) into {rdtype: rrset}."""
    try:
        # The default TTL only applies to records without one, e.g. the
        # lines of ldns .key files; keys are compared by their data.
        zone = dns.zone.from_text("$TTL 3600\n" + text, origin=origin, relativize=False, check_origin=False)
    except dns.exception.DNSException as e:
        die(f"cannot parse records: {e}")
    result = {}
    for name, node in zone.nodes.items():
        if name != origin:
            die(f"record for {name} is not at the zone apex {origin}")
        for rdataset in node.rdatasets:
            rrset = dns.rrset.RRset(name, rdataset.rdclass, rdataset.rdtype, rdataset.covers)
            rrset.update(rdataset)
            result[(rdataset.rdtype, rdataset.covers)] = rrset
    return result


def read_keyset(path, origin):
    with open(path) as f:
        records = parse_records(f.read(), origin)
    dnskeys = records.get((dns.rdatatype.DNSKEY, dns.rdatatype.NONE))
    if dnskeys is None or len(records) != 1:
        die(f"{path} must contain only DNSKEY records of {origin}")
    return dnskeys


def read_bundles(path, origin):
    """Return [(inception, expiration, dnskey rrset, rrsig rrset)]."""
    with open(path) as f:
        lines = f.read().splitlines()
    chunks = []
    for line in lines:
        if line.startswith(HEADER):
            parts = line.split()
            chunks.append((utc(parts[2]), utc(parts[3]), []))
        elif chunks:
            chunks[-1][2].append(line)
    bundles = []
    for inception, expiration, body in chunks:
        records = parse_records("\n".join(body) + "\n", origin)
        dnskeys = records.get((dns.rdatatype.DNSKEY, dns.rdatatype.NONE))
        rrsigs = records.get((dns.rdatatype.RRSIG, dns.rdatatype.DNSKEY))
        if dnskeys is None or rrsigs is None:
            die(f"bundle {stamp(inception)} in {path} lacks DNSKEY records or their RRSIG")
        bundles.append((inception, expiration, dnskeys, rrsigs))
    if not bundles:
        die(f"{path} contains no bundles")
    return bundles


class Pkcs11Key(GenericPrivateKey):
    """A KSK held on a PKCS#11 token, e.g. a YubiKey PIV slot."""

    def __init__(self, session, handle, hash_name):
        self.session = session
        self.handle = handle
        self.hash_name = hash_name

    def sign(self, data, verify=False, deterministic=True):
        import PyKCS11

        digest = hashlib.new(self.hash_name, data).digest()
        # PKCS#11 returns ECDSA signatures as r || s, the DNSSEC format.
        return bytes(self.session.sign(self.handle, digest, PyKCS11.Mechanism(PyKCS11.CKM_ECDSA)))

    def public_key(self):
        raise NotImplementedError

    @classmethod
    def from_pem(cls, private_pem, password=None):
        raise NotImplementedError

    def to_pem(self, password=None):
        raise NotImplementedError


def open_pkcs11_key(module, key_id, token_label, hash_name):
    import PyKCS11

    lib = PyKCS11.PyKCS11Lib()
    lib.load(module)
    slots = lib.getSlotList(tokenPresent=True)
    if token_label is not None:
        slots = [s for s in slots if lib.getTokenInfo(s).label.strip() == token_label]
    if not slots:
        die("no PKCS#11 token found" + (f" with label {token_label}" if token_label else ""))
    session = lib.openSession(slots[0], PyKCS11.CKF_SERIAL_SESSION | PyKCS11.CKF_RW_SESSION)
    pin = os.environ.get("PKCS11_PIN") or getpass.getpass("PIN: ")
    session.login(pin)
    handles = session.findObjects([
        (PyKCS11.CKA_CLASS, PyKCS11.CKO_PRIVATE_KEY),
        (PyKCS11.CKA_ID, bytes.fromhex(key_id)),
    ])
    if len(handles) != 1:
        die(f"expected one private key with id {key_id}, found {len(handles)}")
    return session, Pkcs11Key(session, handles[0], hash_name)


def cmd_generate(args):
    algorithm, generate, _ = ALGORITHMS[args.algorithm]
    origin = zone_name(args.zone)
    key = generate()
    dnskey = dns.dnssec.make_dnskey(key.public_key(), algorithm, flags=257)
    tag = dns.dnssec.key_id(dnskey)
    base = os.path.join(args.out, f"K{origin.to_text()}+{int(algorithm):03d}+{tag:05d}")

    old_umask = os.umask(0o077)
    try:
        with open(base + ".pem", "xb") as f:
            f.write(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
    finally:
        os.umask(old_umask)
    rrset = dns.rrset.from_rdata(origin, args.ttl, dnskey)
    with open(base + ".dnskey", "x") as f:
        f.write(to_text(rrset) + "\n")
    ds = dns.rrset.from_rdata(origin, args.ttl, dns.dnssec.make_ds(origin, dnskey, "SHA256"))

    print(f"private key: {base}.pem  (keep it only in the encrypted backup)")
    print(to_text(rrset))
    print(to_text(ds))


def pem_algorithm(key):
    if isinstance(key, ed25519.Ed25519PrivateKey):
        return Algorithm.ED25519
    if isinstance(key, ec.EllipticCurvePrivateKey):
        found = {"secp256r1": Algorithm.ECDSAP256SHA256, "secp384r1": Algorithm.ECDSAP384SHA384}.get(key.curve.name)
        if found is not None:
            return found
    die(f"unsupported key type {type(key).__name__}")


def cmd_sign(args):
    origin = zone_name(args.zone)
    keyset = read_keyset(args.keyset, origin)
    ttl = keyset.ttl

    # (signing key, its DNSKEY in the keyset or None until found)
    signers = []
    session = None
    if args.key_pem:
        for path in args.key_pem:
            with open(path, "rb") as f:
                private = serialization.load_pem_private_key(f.read(), password=None)
            dnskey = dns.dnssec.make_dnskey(private.public_key(), pem_algorithm(private), flags=257)
            if dnskey not in keyset:
                die(f"the KSK in {path} (tag {dns.dnssec.key_id(dnskey)}) is not in the keyset")
            signers.append((private, dnskey))
    else:
        ksk_algorithms = {k.algorithm for k in keyset if k.flags & 0x0001}
        if len(ksk_algorithms) != 1:
            die("with PKCS#11 the keyset must contain KSKs of a single algorithm")
        algorithm = ksk_algorithms.pop()
        digest = ALGORITHMS.get(algorithm.name, (None, None, None))[2]
        if digest is None:
            die(f"algorithm {algorithm.name} is not supported through PKCS#11")
        session, key = open_pkcs11_key(args.pkcs11_module, args.key_id, args.token_label, digest)
        signers.append((key, None))

    start = datetime.datetime.strptime(args.start, "%Y-%m-%d").replace(tzinfo=datetime.timezone.utc)
    period = datetime.timedelta(days=args.period)
    overlap = datetime.timedelta(days=args.overlap)

    def verifies(rrsig, dnskey, when):
        fixed = rrsig.replace(key_tag=dns.dnssec.key_id(dnskey))
        try:
            dns.dnssec.validate_rrsig(keyset, fixed, {origin: [dnskey]}, now=when.timestamp() + 1)
            return True
        except dns.dnssec.ValidationFailure:
            return False

    out = [f";; nsd-dnssec signed keyset for {origin.to_text()}"]
    for i in range(args.windows):
        inception = start + i * period
        if i == 0:
            inception -= datetime.timedelta(hours=1)  # clock skew
        expiration = start + (i + 1) * period + overlap
        rrsigs = []
        for n, (key, dnskey) in enumerate(signers):
            if dnskey is None:
                # PKCS#11: find out which KSK of the keyset the token holds.
                candidates = [k for k in keyset if k.flags & 0x0001]
                rrsig = dns.dnssec.sign(keyset, key, origin, candidates[0], inception=inception, expiration=expiration)
                dnskey = next((k for k in candidates if verifies(rrsig, k, inception)), None)
                if dnskey is None:
                    die("the PKCS#11 key does not match any KSK in the keyset")
                signers[n] = (key, dnskey)
                rrsig = rrsig.replace(key_tag=dns.dnssec.key_id(dnskey))
            else:
                rrsig = dns.dnssec.sign(keyset, key, origin, dnskey, inception=inception, expiration=expiration)
            if not verifies(rrsig, dnskey, inception):
                die(f"signature by KSK {dns.dnssec.key_id(dnskey)} for window {i + 1} does not verify")
            rrsigs.append(rrsig)

        out.append(f"{HEADER} {stamp(inception)} {stamp(expiration)}")
        out.append(to_text(keyset))
        out.append(to_text(dns.rrset.from_rdata_list(origin, ttl, rrsigs)))
        tags = ", ".join(str(dns.dnssec.key_id(d)) for _, d in signers)
        print(f"window {i + 1}/{args.windows}: {stamp(inception)} .. {stamp(expiration)} signed by KSK {tags}", file=sys.stderr)

    if session is not None:
        session.logout()
    text = "\n".join(out) + "\n"
    if args.output:
        with open(args.output, "x") as f:
            f.write(text)
    else:
        sys.stdout.write(text)


def cmd_verify(args):
    origin = zone_name(args.zone)
    trusted = [k for t in args.ksk for k in read_keyset_text(t, origin)]
    zsks = [k for t in args.zsk for k in read_keyset_text(t, origin)]
    bundles = read_bundles(args.skr, origin)
    previous = None
    for inception, expiration, dnskeys, rrsigs in bundles:
        name = stamp(inception)
        present = [k for k in trusted if k in dnskeys]
        if not present:
            die(f"bundle {name}: none of the trusted KSKs is in its DNSKEY set")
        for rrsig in rrsigs:
            if (stamp(datetime.datetime.fromtimestamp(rrsig.inception, datetime.timezone.utc)), stamp(datetime.datetime.fromtimestamp(rrsig.expiration, datetime.timezone.utc))) != (name, stamp(expiration)):
                die(f"bundle {name}: RRSIG validity does not match the bundle header")
        # Every trusted KSK in the set must have signed it, so the chain
        # holds from each DS at the parent (needed during KSK and algorithm
        # rollovers).
        for ksk in present:
            ok = False
            for rrsig in rrsigs:
                try:
                    dns.dnssec.validate_rrsig(dnskeys, rrsig, {origin: [ksk]}, now=inception.timestamp() + 1)
                    ok = True
                    break
                except dns.dnssec.ValidationFailure:
                    pass
            if not ok:
                die(f"bundle {name}: DNSKEY set is not signed by trusted KSK {dns.dnssec.key_id(ksk)}")
        if zsks:
            # Every algorithm published needs a ZSK the signer can use.
            for algorithm in sorted({k.algorithm for k in dnskeys}):
                if not any(k in dnskeys and k.algorithm == algorithm for k in zsks):
                    die(f"bundle {name}: no configured ZSK for algorithm {algorithm.name}, which the DNSKEY set publishes")
        if previous is not None and not (previous[0] < inception <= previous[1]):
            die(f"bundle {name}: does not follow the previous bundle without a gap")
        previous = (inception, expiration)
    print(f"{len(bundles)} bundles valid, covering {stamp(bundles[0][0])} .. {stamp(bundles[-1][1])}")


def read_keyset_text(text, origin):
    records = parse_records(text + "\n", origin)
    rrset = records.get((dns.rdatatype.DNSKEY, dns.rdatatype.NONE))
    if rrset is None:
        die(f"not a DNSKEY record: {text}")
    return list(rrset)


def cmd_current(args):
    origin = zone_name(args.zone)
    now = utc(args.at) if args.at else datetime.datetime.now(datetime.timezone.utc)
    bundles = read_bundles(args.skr, origin)
    started = [b for b in bundles if b[0] <= now < b[1]]
    if not started:
        die(f"no signed keyset is valid at {stamp(now)}; a new KSK session is overdue")
    inception, expiration, dnskeys, rrsigs = max(started, key=lambda b: b[0])
    end = max(b[1] for b in bundles)
    left = (end - now).days
    level = "<4>" if left < args.warn_days else "<6>"
    print(f"{level}{origin.to_text()}: using keyset bundle {stamp(inception)} .. {stamp(expiration)}; signed keysets run out in {left} days ({stamp(end)})", file=sys.stderr)
    print(to_text(dnskeys))
    print(to_text(rrsigs))


def main():
    parser = argparse.ArgumentParser(prog="nsd-dnssec-ksk", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("generate", help="create a KSK (run air-gapped)")
    p.add_argument("--zone", required=True)
    p.add_argument("--algorithm", choices=sorted(ALGORITHMS), default="ECDSAP256SHA256")
    p.add_argument("--ttl", type=int, default=3600, help="TTL of the DNSKEY record (default 3600)")
    p.add_argument("--out", default=".", help="directory for the key files")
    p.set_defaults(func=cmd_generate)

    p = sub.add_parser("sign", help="sign a keyset for consecutive windows")
    p.add_argument("--zone", required=True)
    p.add_argument("--keyset", required=True, help="file with the DNSKEY records to publish (KSKs and ZSKs)")
    p.add_argument("--start", required=True, help="first day of the first window, YYYY-MM-DD (UTC)")
    p.add_argument("--windows", type=int, default=13)
    p.add_argument("--period", type=int, default=30, help="days between window starts (default 30)")
    p.add_argument("--overlap", type=int, default=14, help="days each signature outlives its window (default 14)")
    key = p.add_mutually_exclusive_group(required=True)
    key.add_argument("--key-pem", action="append", help="KSK as PEM file, restored from backup; repeat to sign with several KSKs (rollovers)")
    key.add_argument("--key-id", help="PKCS#11 CKA_ID of the KSK in hex, on hardware not affected by key-extraction flaws")
    p.add_argument("--pkcs11-module", default=os.environ.get("NSD_DNSSEC_KSK_PKCS11_MODULE"), help="PKCS#11 module (default: ykcs11)")
    p.add_argument("--token-label")
    p.add_argument("--output", "-o", help="write to this new file instead of stdout")
    p.set_defaults(func=cmd_sign)

    p = sub.add_parser("verify", help="check a signed keyset file")
    p.add_argument("--zone", required=True)
    p.add_argument("--ksk", action="append", required=True, help="trusted KSK DNSKEY record (repeatable)")
    p.add_argument("--zsk", action="append", default=[], help="configured ZSK DNSKEY record (repeatable)")
    p.add_argument("skr")
    p.set_defaults(func=cmd_verify)

    p = sub.add_parser("current", help="print the bundle valid now")
    p.add_argument("--zone", required=True)
    p.add_argument("--at", help="time to select for, YYYYMMDDHHMMSS (default: now)")
    p.add_argument("--warn-days", type=int, default=60)
    p.add_argument("skr")
    p.set_defaults(func=cmd_current)

    args = parser.parse_args()
    if getattr(args, "key_id", None) and not args.pkcs11_module:
        die("--pkcs11-module is required with --key-id")
    args.func(args)


if __name__ == "__main__":
    main()
