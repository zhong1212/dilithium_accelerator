import hashlib
import sys

Q = 8380417
N = 256
K = 4
L = 4
ETA = 2
D = 13
ROOT_OF_UNITY = 1753


def bit_rev8(x):
    return int(f"{x:08b}"[::-1], 2)


ZETAS = [pow(ROOT_OF_UNITY, bit_rev8(i), Q) for i in range(256)]


def ntt(a):
    r = list(a)
    k = 0
    length = 128
    while length >= 1:
        start = 0
        while start < N:
            k += 1
            zeta = ZETAS[k]
            for j in range(start, start + length):
                t = (zeta * r[j + length]) % Q
                r[j + length] = (r[j] - t) % Q
                r[j] = (r[j] + t) % Q
            start += 2 * length
        length >>= 1
    return r


def intt(a):
    r = list(a)
    k = 256
    length = 1
    while length < N:
        start = 0
        while start < N:
            k -= 1
            zeta = (-ZETAS[k]) % Q
            for j in range(start, start + length):
                t = r[j]
                r[j] = (t + r[j + length]) % Q
                r[j + length] = (zeta * (t - r[j + length])) % Q
            start += 2 * length
        length <<= 1
    inv_n = pow(N, -1, Q)
    return [(x * inv_n) % Q for x in r]


def rej_ntt_poly(seed_34):
    stream = hashlib.shake_128(seed_34).digest(1344)
    pos, a = 0, []
    while len(a) < N:
        b0, b1, b2 = stream[pos], stream[pos + 1], stream[pos + 2] & 0x7F
        pos += 3
        val = b0 | (b1 << 8) | (b2 << 16)
        if val < Q:
            a.append(val)
    return a


def rej_bounded_poly(seed_66):
    stream = hashlib.shake_256(seed_66).digest(512)
    pos, a = 0, []
    while len(a) < N:
        z = stream[pos]
        pos += 1
        z0, z1 = z & 0x0F, z >> 4
        if z0 < 15:
            a.append(2 - (z0 % 5))
        if z1 < 15 and len(a) < N:
            a.append(2 - (z1 % 5))
    return a


def power2round(r):
    r = r % Q
    half = 1 << (D - 1)
    r0 = r & ((1 << D) - 1)
    if r0 > half:
        r0 -= (1 << D)
    return (r - r0) >> D, r0


def pack_bits(coeffs, bits_per_coeff):
    val, total_bits, out = 0, 0, bytearray()
    mask = (1 << bits_per_coeff) - 1
    for c in coeffs:
        val |= (c & mask) << total_bits
        total_bits += bits_per_coeff
        while total_bits >= 8:
            out.append(val & 0xFF)
            val >>= 8
            total_bits -= 8
    if total_bits > 0:
        out.append(val & 0xFF)
    return bytes(out)


def mldsa44_keygen(zeta_bytes: bytes):
    seed_exp = hashlib.shake_256(zeta_bytes + bytes([K, L])).digest(128)
    rho, rho_prime, k_seed = seed_exp[0:32], seed_exp[32:96], seed_exp[96:128]

    A_hat = [[rej_ntt_poly(rho + bytes([s, r])) for s in range(L)] for r in range(K)]
    s1 = [rej_bounded_poly(rho_prime + i.to_bytes(2, 'little')) for i in range(L)]
    s2 = [rej_bounded_poly(rho_prime + (L + i).to_bytes(2, 'little')) for i in range(K)]

    s1_hat = [ntt(p) for p in s1]
    t = []
    for r in range(K):
        acc_hat = [0] * N
        for s in range(L):
            for idx in range(N):
                acc_hat[idx] = (acc_hat[idx] + A_hat[r][s][idx] * s1_hat[s][idx]) % Q
        t_r = intt(acc_hat)
        t.append([(t_r[idx] + s2[r][idx]) % Q for idx in range(N)])

    t1_all, t0_all = [], []
    for r in range(K):
        pairs = [power2round(c) for c in t[r]]
        t1_all.append([p[0] for p in pairs])
        t0_all.append([p[1] for p in pairs])

    pk = bytearray(rho)
    for r in range(K):
        pk.extend(pack_bits(t1_all[r], 10))
    pk = bytes(pk)

    tr = hashlib.shake_256(pk).digest(64)
    sk = bytearray(rho + k_seed + tr)
    for r in range(L):
        sk.extend(pack_bits([ETA - c for c in s1[r]], 3))
    for r in range(K):
        sk.extend(pack_bits([ETA - c for c in s2[r]], 3))
    for r in range(K):
        sk.extend(pack_bits([(1 << (D - 1)) - c for c in t0_all[r]], 13))
    return pk, bytes(sk)


def hex_words_to_bytes(word_lines):
    out = bytearray()
    for w in word_lines:
        out.extend(int(w.strip(), 16).to_bytes(8, 'little'))
    return bytes(out)


def locate_sk_mismatch(got_sk, exp_sk):
    regions = [
        ("rho", 0, 32),
        ("K", 32, 64),
        ("tr", 64, 128),
        ("s1", 128, 512),
        ("s2", 512, 896),
        ("t0", 896, 2560),
    ]
    bad = []
    for name, s, e in regions:
        if got_sk[s:e] != exp_sk[s:e]:
            bad.append(name)
    return ", ".join(bad)


def check_pair(idx, seed_hex, pk_lines, sk_lines):
    zeta_bytes = int(seed_hex.strip(), 16).to_bytes(32, 'little')
    exp_pk, exp_sk = mldsa44_keygen(zeta_bytes)
    got_pk = hex_words_to_bytes(pk_lines)
    got_sk = hex_words_to_bytes(sk_lines)

    pk_ok = (got_pk == exp_pk)
    sk_ok = (got_sk == exp_sk)
    if pk_ok and sk_ok:
        print(f"[PASS] Test #{idx:02d} (seed={seed_hex[:12]}...): PK & SK bit-exact 100% FIPS 204!")
        return True
    else:
        if not pk_ok:
            rho_ok = (got_pk[:32] == exp_pk[:32])
            t1_ok = (got_pk[32:] == exp_pk[32:])
            print(f"[FAIL] Test #{idx:02d} PK mismatch! (rho_ok={rho_ok}, t1_ok={t1_ok})")
        if not sk_ok:
            print(f"[FAIL] Test #{idx:02d} SK mismatch in: [{locate_sk_mismatch(got_sk, exp_sk)}]")
        return False


if __name__ == "__main__":
    if "--single" in sys.argv:
        seed = "7c9935a0b07694aa0c6d10e4db6b1add2fd81a25ccb148032dcd739936737f2d"
        with open("pk_out.hex") as fp, open("sk_out.hex") as fs:
            ok = check_pair(1, seed, fp.readlines(), fs.readlines())
        sys.exit(0 if ok else 1)

    with open("used_seeds.hex") as f_seed, open("pk_all.hex") as f_pk, open("sk_all.hex") as f_sk:
        seeds = [line.strip() for line in f_seed if line.strip()]
        pk_lines = [line.strip() for line in f_pk if line.strip()]
        sk_lines = [line.strip() for line in f_sk if line.strip()]

    passed = 0
    for i, s in enumerate(seeds):
        pk_chunk = pk_lines[i * 164 : (i + 1) * 164]
        sk_chunk = sk_lines[i * 320 : (i + 1) * 320]
        if check_pair(i + 1, s, pk_chunk, sk_chunk):
            passed += 1

    print(f"\n==> TONG KET FIPS 204: {passed}/{len(seeds)} testcases khop bit-exact!")
