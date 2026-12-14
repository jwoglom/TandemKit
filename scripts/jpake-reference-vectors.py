#!/usr/bin/env python3
"""Print Tests/TandemCoreTests/Builders/NativeP256Vectors.swift, the known answers NativeP256 is held to.

Everything here is Python integers and textbook affine formulas, sharing no code and no method with
NativeP256's Montgomery limbs and Jacobian points. EcJpake follows the SwiftECC and BigInt build of
Sources/TandemCore/Builders/EcJpake.swift step by step, unreduced integers and blinding included,
so its transcripts are what that build writes for the same random bytes.

Usage: jpake-reference-vectors.py > Tests/TandemCoreTests/Builders/NativeP256Vectors.swift
"""
import hashlib

P = 0xFFFFFFFF00000001000000000000000000000000FFFFFFFFFFFFFFFFFFFFFFFF
N = 0xFFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551
B = 0x5AC635D8AA3A93E7B3EBBD55769886BC651D06B0CC53B0F63BCE3C3E27D2604B
G = (
    0x6B17D1F2E12C4247F8BCE6E563A440F277037D812DEB33A0F4A13945D898C296,
    0x4FE342E2FE1A7F9B8EE7EB4A7C0F9E162BCE33576B315ECECBB6406837BF51F5,
)
INFINITY = None


def on_curve(point):
    if point is INFINITY:
        return True
    x, y = point
    return (y * y - (x * x * x - 3 * x + B)) % P == 0


def add(p, q):
    if p is INFINITY:
        return q
    if q is INFINITY:
        return p
    if p[0] == q[0]:
        if (p[1] + q[1]) % P == 0:
            return INFINITY
        slope = (3 * p[0] * p[0] - 3) * pow(2 * p[1], -1, P) % P
    else:
        slope = (q[1] - p[1]) * pow(q[0] - p[0], -1, P) % P
    x = (slope * slope - p[0] - q[0]) % P
    return (x, (slope * (p[0] - x) - p[1]) % P)


def multiply(point, scalar):
    scalar %= N
    result = INFINITY
    while scalar:
        if scalar & 1:
            result = add(result, point)
        point = add(point, point)
        scalar >>= 1
    return result


def encode(point):
    if point is INFINITY:
        return b"\x00"
    return b"\x04" + point[0].to_bytes(32, "big") + point[1].to_bytes(32, "big")


def decode(data):
    assert len(data) == 65 and data[0] == 4
    point = (int.from_bytes(data[1:33], "big"), int.from_bytes(data[33:], "big"))
    assert point[0] < P and point[1] < P and on_curve(point)
    return point


def magnitude(value):
    return value.to_bytes(max(1, (value.bit_length() + 7) // 8), "big")


class SplitMix64:
    """The tests' SeededRandom: each call draws whole 64-bit words, big-endian, and drops what it does not use."""

    def __init__(self, seed):
        self.state = seed

    def word(self):
        self.state = (self.state + 0x9E3779B97F4A7C15) & 0xFFFFFFFFFFFFFFFF
        z = self.state
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & 0xFFFFFFFFFFFFFFFF
        return z ^ (z >> 31)

    def __call__(self, count):
        return b"".join(self.word().to_bytes(8, "big") for _ in range((count + 7) // 8))[:count]

    def integer(self, count):
        return int.from_bytes(self(count), "big")


class Reader:
    def __init__(self, data):
        self.data = data
        self.index = 0

    def read(self, count):
        self.index += count
        assert self.index <= len(self.data)
        return self.data[self.index - count:self.index]

    def byte(self):
        return self.read(1)[0]


class EcJpake:
    def __init__(self, role, password, rand):
        self.role = role
        self.rand = rand
        self.s = int.from_bytes(password, "big")
        self.my_id, self.peer_id = (b"client", b"server") if role == "client" else (b"server", b"client")
        self.short_scalars = 0

    def key_pair(self, base):
        private = int.from_bytes(self.rand(32), "big") % (N - 1) + 1
        return private, multiply(base, private)

    def mul_secret(self, x, negate):
        b = int.from_bytes(self.rand(16), "big") * N + self.s
        r = x * b
        return (-r if negate else r) % N

    def zkp_hash(self, base, v, x, identity):
        out = b""
        for point in (base, v, x):
            out += len(encode(point)).to_bytes(4, "big") + encode(point)
        out += len(identity).to_bytes(4, "big") + identity
        return int.from_bytes(hashlib.sha256(out).digest(), "big") % N

    def write_point(self, point):
        return bytes([len(encode(point))]) + encode(point)

    def write_zkp(self, base, x, big_x):
        v, big_v = self.key_pair(base)
        r = (v - x * self.zkp_hash(base, big_v, big_x, self.my_id)) % N
        self.short_scalars += len(magnitude(r)) < 32
        return self.write_point(big_v) + bytes([len(magnitude(r))]) + magnitude(r)

    def read_point(self, reader):
        return decode(reader.read(reader.byte()))

    def read_zkp(self, reader, base, big_x):
        big_v = self.read_point(reader)
        r = int.from_bytes(reader.read(reader.byte()), "big")
        h = self.zkp_hash(base, big_v, big_x, self.peer_id)
        assert add(multiply(base, r), multiply(big_x, h)) == big_v, "Validation failed"

    def round1(self):
        self.xm1, self.Xm1 = self.key_pair(G)
        out = self.write_point(self.Xm1) + self.write_zkp(G, self.xm1, self.Xm1)
        self.xm2, self.Xm2 = self.key_pair(G)
        return out + self.write_point(self.Xm2) + self.write_zkp(G, self.xm2, self.Xm2)

    def read_round1(self, data):
        reader = Reader(data)
        self.Xp1 = self.read_point(reader)
        self.read_zkp(reader, G, self.Xp1)
        self.Xp2 = self.read_point(reader)
        self.read_zkp(reader, G, self.Xp2)

    def round2(self):
        base = add(add(self.Xp1, self.Xp2), self.Xm1)
        xm = self.mul_secret(self.xm2, negate=False)
        big_xm = multiply(base, xm)
        prefix = b"\x03\x00\x17" if self.role == "server" else b""
        return prefix + self.write_point(big_xm) + self.write_zkp(base, xm, big_xm)

    def read_round2(self, data):
        reader = Reader(data)
        if self.role == "client":
            assert reader.read(3) == b"\x03\x00\x17"
        base = add(add(self.Xm1, self.Xm2), self.Xp1)
        self.Xp = self.read_point(reader)
        self.read_zkp(reader, base, self.Xp)

    def secret(self):
        xm2s = self.mul_secret(self.xm2, negate=True)
        k = multiply(add(self.Xp, multiply(self.Xp2, xm2s)), self.xm2)
        return hashlib.sha256(encode(k)[1:33]).digest()


def handshake(client_password, server_password, client_seed, server_seed):
    client = EcJpake("client", client_password, SplitMix64(client_seed))
    server = EcJpake("server", server_password, SplitMix64(server_seed))
    client_round1, server_round1 = client.round1(), server.round1()
    client.read_round1(server_round1)
    server.read_round1(client_round1)
    client_round2, server_round2 = client.round2(), server.round2()
    client.read_round2(server_round2)
    server.read_round2(client_round2)
    return {
        "clientPassword": client_password,
        "serverPassword": server_password,
        "clientSeed": client_seed,
        "serverSeed": server_seed,
        "clientRound1": client_round1,
        "serverRound1": server_round1,
        "clientRound2": client_round2,
        "serverRound2": server_round2,
        "clientSecret": client.secret(),
        "serverSecret": server.secret(),
        "shortScalars": client.short_scalars + server.short_scalars,
    }


def handshake_with_a_short_scalar():
    """The first seed after 1 whose transcript holds a ZKP scalar with a leading zero byte, about 1 in 43."""
    seed = 2
    while True:
        result = handshake(b"123456", b"123456", seed, seed + 1000)
        if result["shortScalars"]:
            return result
        seed += 1


def hexadecimal(value, length=32):
    if isinstance(value, bytes):
        return value.hex()
    return value.to_bytes(length, "big").hex()


def swift_string(value, length=32):
    return f'"{hexadecimal(value, length)}"'


R = 1 << 256


def before_last_subtraction(a, b, modulus):
    """What NativeP256's Montgomery multiplication holds before its conditional subtraction."""
    quotient = -a * b * pow(modulus, -1, R) % R
    return (a * b + quotient * modulus) // R


def needs_rare_subtraction(a, b, modulus):
    """At or above the modulus without overflowing 256 bits: about one product in 2^32."""
    return modulus <= before_last_subtraction(a, b, modulus) < R


def limb_edges(modulus):
    """Pairs, as the limbs hold them, that carry or borrow into a limb the addition has just filled or emptied."""
    high, low = 0x7FFFFFFFFFFFFFFF, 0x8000000000000000
    pairs = [
        ((high << 64 * i) + (low << 64 * (i - 1)), (low << 64 * i) + (low << 64 * (i - 1))) for i in (1, 2, 3)
    ]
    pairs += [(0, modulus - 1), (modulus - 1, 1), (1, modulus - 1), (0, 1), (1 << 128, 1), (1 << 192, 1)]
    assert all(a < modulus and b < modulus for a, b in pairs)
    return pairs


def modular_cases(modulus, seed, montgomery):
    """`montgomery` says the limbs hold a value times R, as a field element's do and a scalar's do not."""
    random = SplitMix64(seed)
    edges = [0, 1, 2, modulus - 1, modulus - 2, 1 << 255, R % modulus, (1 << 64) - 1, 1 << 64, 1 << 128]
    values = edges + [random.integer(32) % modulus for _ in range(6)]
    pairs = [(a, values[(index * 7 + 3) % len(values)]) for index, a in enumerate(values)]
    pairs += [(modulus - 1, modulus - 1), (0, 0), (1 << 255, 1 << 255)]

    from_limbs = pow(R, -1, modulus) if montgomery else 1
    to_limbs = R if montgomery else 1
    pairs += [(a * from_limbs % modulus, b * from_limbs % modulus) for a, b in limb_edges(modulus)]

    def in_limbs(value):
        return value * to_limbs % modulus

    # A product under 2^192 takes the rare subtraction whenever its factors are not themselves tiny. First
    # the multiplication a field element or a scalar makes first, then the conversion each makes around it:
    # a field element's into Montgomery form, a scalar's product back out of it.
    r_squared = R * R % modulus
    for _ in range(3):
        a, small = random.integer(32) % modulus, random.integer(24)
        if montgomery:
            b = small * pow(in_limbs(a), -1, modulus) % modulus
            assert needs_rare_subtraction(in_limbs(a), in_limbs(b), modulus)
            converted = small * from_limbs % modulus
            assert needs_rare_subtraction(converted, r_squared, modulus)
            pairs += [(a, b), (converted, a)]
        else:
            b = small * R * pow(a, -1, modulus) % modulus
            assert needs_rare_subtraction(a, b, modulus)
            converted = small * pow(a, -1, modulus) % modulus
            assert needs_rare_subtraction(before_last_subtraction(a, converted, modulus) % modulus, r_squared, modulus)
            pairs += [(a, b), (a, converted)]

    return [
        (a, b, (a + b) % modulus, (a - b) % modulus, a * b % modulus, pow(a, modulus - 2, modulus))
        for a, b in pairs
    ]


def main():
    assert on_curve(G) and multiply(G, N) is INFINITY and add(multiply(G, N - 1), G) is INFINITY

    random = SplitMix64(0x7A6E64656D)
    lines = [
        "// Printed by scripts/jpake-reference-vectors.py, from Python integers and affine formulas. Do not edit.",
        "",
        "enum NativeP256Vectors {",
        "    /// a, b, a + b, a - b, a * b and the inverse of a (0 for 0), mod p.",
        "    static let field: [[String]] = [",
    ]
    for case in modular_cases(P, 1, montgomery=True):
        lines.append("        [" + ", ".join(swift_string(value) for value in case) + "],")
    lines += [
        "    ]",
        "",
        "    /// a, b, a + b, a - b, a * b and the inverse of a (0 for 0), mod the group order.",
        "    static let scalars: [[String]] = [",
    ]
    for case in modular_cases(N, 2, montgomery=False):
        lines.append("        [" + ", ".join(swift_string(value) for value in case) + "],")

    reductions = [
        b"", b"\x00", b"\x01", b"\xff" * 31, (N - 1).to_bytes(32, "big"), N.to_bytes(32, "big"),
        (N + 1).to_bytes(32, "big"), b"\xff" * 32, b"\x01" + b"\x00" * 32,
        b"\x00" * 8 + (N - 1).to_bytes(32, "big"), (2 * N).to_bytes(33, "big"), (N * N - 1).to_bytes(64, "big"),
        b"\xff" * 48, random(64), random(33), random(100), b"123456",
    ]
    lines += [
        "    ]",
        "",
        "    /// Big-endian bytes, then their value mod the group order.",
        "    static let reductions: [[String]] = [",
    ]
    for case in reductions:
        lines.append(f'        ["{case.hex()}", {swift_string(int.from_bytes(case, "big") % N)}],')

    private_keys = [
        b"", b"\x00", b"\x01", (N - 3).to_bytes(32, "big"), (N - 2).to_bytes(32, "big"),
        (N - 1).to_bytes(32, "big"), N.to_bytes(32, "big"), b"\xff" * 32, random(16), random(32), random(48),
    ]
    lines += [
        "    ]",
        "",
        "    /// Big-endian bytes, then 1 + (their value mod (the group order - 1)).",
        "    static let privateKeys: [[String]] = [",
    ]
    for case in private_keys:
        lines.append(f'        ["{case.hex()}", {swift_string(int.from_bytes(case, "big") % (N - 1) + 1)}],')

    multipliers = list(range(1, 21)) + [
        112233445566778899,
        112233445566778899112233445566778899,
        0x00000000FFFFFFFF00000000FFFFFFFF00000000FFFFFFFF00000000FFFFFFFF,
        0x8000000000000000000000000000000000000000000000000000000000000000,
        (N + 1) // 2,
        N - 20, N - 3, N - 2, N - 1,
    ] + [random.integer(32) % N for _ in range(6)]
    lines += [
        "    ]",
        "",
        "    /// k, then k times the generator, SEC 1 uncompressed.",
        "    static let generatorMultiples: [[String]] = [",
    ]
    for k in multipliers:
        lines.append(f"        [{swift_string(k)}, {swift_string(encode(multiply(G, k)))}],")

    products = []
    for _ in range(6):
        k, j = random.integer(32) % N, random.integer(32) % N
        point = multiply(G, j)
        products.append((k, encode(point), encode(multiply(point, k))))
    lines += [
        "    ]",
        "",
        "    /// k, a point, then k times the point.",
        "    static let pointMultiples: [[String]] = [",
    ]
    for case in products:
        lines.append("        [" + ", ".join(swift_string(value) for value in case) + "],")

    sums = []
    for _ in range(4):
        p, q = multiply(G, random.integer(32)), multiply(G, random.integer(32))
        sums.append((encode(p), encode(q), encode(add(p, q))))
    doubled = multiply(G, random.integer(32))
    sums.append((encode(doubled), encode(doubled), encode(add(doubled, doubled))))
    sums.append((encode(doubled), encode((doubled[0], P - doubled[1])), encode(INFINITY)))
    lines += [
        "    ]",
        "",
        "    /// Two points, then their sum; the last two rows add a point to itself and to its negative.",
        "    static let pointSums: [[String]] = [",
    ]
    for case in sums:
        lines.append("        [" + ", ".join(swift_string(value) for value in case) + "],")

    # p = 3 mod 4, so a square's root is its (p + 1) / 4 th power.
    small_x = next(x for x in range(1 << 16) if pow(x**3 - 3 * x + B, (P - 1) // 2, P) == 1)
    small = (small_x, pow(small_x**3 - 3 * small_x + B, (P + 1) // 4, P))
    assert on_curve(small) and small_x + P < 1 << 256
    gx, gy = G
    refused = [
        ("the point at infinity", b"\x00"),
        ("nothing", b""),
        ("a compressed point", b"\x02" + gx.to_bytes(32, "big")),
        ("a compressed point with the other sign", b"\x03" + gx.to_bytes(32, "big")),
        ("a hybrid prefix", b"\x06" + encode(G)[1:]),
        ("a compressed prefix on 65 bytes", b"\x02" + encode(G)[1:]),
        ("a zero prefix on 65 bytes", b"\x00" + encode(G)[1:]),
        ("a byte short", encode(G)[:-1]),
        ("a byte long", encode(G) + b"\x00"),
        ("y off by one", encode((gx, gy + 1))),
        ("x off by one", encode((gx + 1, gy))),
        ("x and y swapped", encode((gy, gx))),
        ("the origin", b"\x04" + b"\x00" * 64),
        ("x not reduced mod p", b"\x04" + (small[0] + P).to_bytes(32, "big") + small[1].to_bytes(32, "big")),
        ("y equal to p", b"\x04" + gx.to_bytes(32, "big") + P.to_bytes(32, "big")),
        ("every byte 0xff", b"\x04" + b"\xff" * 64),
    ]
    lines += [
        "    ]",
        "",
        "    /// A point with a small x, which is still a field element with p added to it.",
        f"    static let smallPoint = {swift_string(encode(small))}",
        "",
        "    /// What it is, then the encoding a decoder must refuse.",
        "    static let refusedPoints: [[String]] = [",
    ]
    for name, data in refused:
        if len(data) == 65 and data[0] == 4:
            x, y = int.from_bytes(data[1:33], "big"), int.from_bytes(data[33:], "big")
            assert x >= P or y >= P or not on_curve((x, y)), name
        lines.append(f'        ["{name}", "{data.hex()}"],')

    handshakes = [
        handshake(b"123456", b"123456", 1, 1001),
        handshake_with_a_short_scalar(),
        handshake(b"000000", b"000000", 0xFFFFFFFFFFFFFFFF, 0),
        handshake(b"123456", b"654321", 7, 8),
    ]
    assert all((h["clientSecret"] == h["serverSecret"]) == (h["clientPassword"] == h["serverPassword"]) for h in handshakes)
    lines += [
        "    ]",
        "",
        "    struct Handshake {",
        "        let clientPassword: String",
        "        let serverPassword: String",
        "        let clientSeed: UInt64",
        "        let serverSeed: UInt64",
        "        let clientRound1: String",
        "        let serverRound1: String",
        "        let clientRound2: String",
        "        let serverRound2: String",
        "        let clientSecret: String",
        "        let serverSecret: String",
        "    }",
        "",
        "    /// What the SwiftECC build writes for SeededRandom's bytes. The second holds a ZKP scalar a byte",
        "    /// short, and the last has a different password on each side.",
        "    static let handshakes: [Handshake] = [",
    ]
    for h in handshakes:
        lines.append("        Handshake(")
        fields = [
            f'clientPassword: "{h["clientPassword"].decode()}"',
            f'serverPassword: "{h["serverPassword"].decode()}"',
            f'clientSeed: 0x{h["clientSeed"]:016X}',
            f'serverSeed: 0x{h["serverSeed"]:016X}',
        ] + [
            f'{name}: "{h[name].hex()}"'
            for name in ("clientRound1", "serverRound1", "clientRound2", "serverRound2", "clientSecret", "serverSecret")
        ]
        lines += [f"            {field}," for field in fields[:-1]] + [f"            {fields[-1]}", "        ),"]
    lines += ["    ]", "}"]
    print("\n".join(lines))


if __name__ == "__main__":
    main()
