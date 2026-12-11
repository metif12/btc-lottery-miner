module main

// SHA-256 / SHA-256d core, plus the Bitcoin header specialisation used for mining.
//
// The mining path never hashes a whole 80-byte header from scratch: the first
// 64 bytes (version, prevhash, most of the merkle root) are fixed for a job, so
// their SHA-256 state ("midstate") is computed once. Only the last 16 bytes
// (time, bits, nonce) change while scanning.

// A function instead of a const: mutating a copy of a const triggers a
// "mutable reference to immutable value" notice in V.
@[inline]
fn sha256_iv_state() [8]u32 {
	return [u32(0x6a09e667), 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab,
		0x5be0cd19]!
}

const sha256_k = [u32(0x428a2f98), 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
	0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe,
	0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa,
	0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
	0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb,
	0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624,
	0xf40e3585, 0x106aa070, 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
	0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb,
	0xbef9a3f7, 0xc67178f2]

@[inline]
fn rotr32(x u32, n u32) u32 {
	return (x >> n) | (x << (32 - n))
}

@[inline]
fn bswap32(x u32) u32 {
	return ((x & 0x000000ff) << 24) | ((x & 0x0000ff00) << 8) | ((x & 0x00ff0000) >> 8) | ((x & 0xff000000) >> 24)
}

// sha256_compress applies one 64-byte block to the state h.
fn sha256_compress(mut h [8]u32, block []u8) {
	mut w := [64]u32{}
	for i in 0 .. 16 {
		j := i * 4
		w[i] = (u32(block[j]) << 24) | (u32(block[j + 1]) << 16) | (u32(block[j + 2]) << 8) | u32(block[j + 3])
	}
	for i := 16; i < 64; i++ {
		s0 := rotr32(w[i - 15], 7) ^ rotr32(w[i - 15], 18) ^ (w[i - 15] >> 3)
		s1 := rotr32(w[i - 2], 17) ^ rotr32(w[i - 2], 19) ^ (w[i - 2] >> 10)
		w[i] = w[i - 16] + s0 + w[i - 7] + s1
	}
	mut a := h[0]
	mut b := h[1]
	mut c := h[2]
	mut d := h[3]
	mut e := h[4]
	mut f := h[5]
	mut g := h[6]
	mut hh := h[7]
	for i in 0 .. 64 {
		s1 := rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25)
		ch := (e & f) ^ (~e & g)
		t1 := hh + s1 + ch + sha256_k[i] + w[i]
		s0 := rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22)
		maj := (a & b) ^ (a & c) ^ (b & c)
		t2 := s0 + maj
		hh = g
		g = f
		f = e
		e = d + t1
		d = c
		c = b
		b = a
		a = t1 + t2
	}
	h[0] += a
	h[1] += b
	h[2] += c
	h[3] += d
	h[4] += e
	h[5] += f
	h[6] += g
	h[7] += hh
}

fn sha256(data []u8) [8]u32 {
	mut h := sha256_iv_state()
	mut msg := data.clone()
	bitlen := u64(data.len) * 8
	msg << u8(0x80)
	for msg.len % 64 != 56 {
		msg << u8(0)
	}
	for i := 7; i >= 0; i-- {
		msg << u8(bitlen >> u64(i * 8))
	}
	for off := 0; off < msg.len; off += 64 {
		sha256_compress(mut h, msg[off..off + 64])
	}
	return h
}

fn sha256d(data []u8) [8]u32 {
	return sha256(state_to_bytes(sha256(data)))
}

fn state_to_bytes(h [8]u32) [32]u8 {
	mut out := [32]u8{}
	for i in 0 .. 8 {
		out[i * 4] = u8(h[i] >> 24)
		out[i * 4 + 1] = u8(h[i] >> 16)
		out[i * 4 + 2] = u8(h[i] >> 8)
		out[i * 4 + 3] = u8(h[i])
	}
	return out
}

// header_midstate returns the SHA-256 state after the first 64 bytes of an
// 80-byte Bitcoin header. `prefix` must be exactly 64 bytes.
fn header_midstate(prefix []u8) [8]u32 {
	assert prefix.len == 64
	mut h := sha256_iv_state()
	sha256_compress(mut h, prefix)
	return h
}

fn sha256_from_midstate(mid [8]u32, tail []u8) [8]u32 {
	assert tail.len == 16
	mut blk := [64]u8{}
	copy(mut blk[0..16], tail)
	blk[16] = u8(0x80)
	// message length 640 bits = 0x280, big-endian at the end of the block
	blk[62] = u8(0x02)
	blk[63] = u8(0x80)
	mut h := [8]u32{}
	for i in 0 .. 8 {
		h[i] = mid[i]
	}
	sha256_compress(mut h, blk[..])
	return h
}

// sha256d_from_midstate hashes the last 16 header bytes (time, bits, nonce)
// starting from a precomputed midstate, then applies the second SHA-256.
fn sha256d_from_midstate(mid [8]u32, tail []u8) [8]u32 {
	h := sha256_from_midstate(mid, tail)
	// second SHA-256 over the 32-byte digest
	mut blk2 := [64]u8{}
	digest := state_to_bytes(h)
	copy(mut blk2[0..32], digest)
	blk2[32] = u8(0x80)
	blk2[62] = u8(0x01) // 256 bits
	mut h2 := sha256_iv_state()
	sha256_compress(mut h2, blk2[..])
	return h2
}

// target_from_nbits expands Bitcoin's compact "bits" into 8 big-endian words.
fn target_from_nbits(nbits u32) [8]u32 {
	exp := int((nbits >> 24) & 0xff)
	mant := nbits & 0x007fffff
	mut bytes := [32]u8{}
	if exp >= 3 {
		pos := exp - 3
		// mantissa occupies 3 bytes starting pos bytes from the right
		if pos + 2 < 32 {
			bytes[31 - pos] = u8(mant)
			bytes[30 - pos] = u8(mant >> 8)
			bytes[29 - pos] = u8(mant >> 16)
		}
	}
	mut t := [8]u32{}
	for i in 0 .. 8 {
		t[i] = (u32(bytes[i * 4]) << 24) | (u32(bytes[i * 4 + 1]) << 16) | (u32(bytes[i * 4 + 2]) << 8) | u32(bytes[i * 4 + 3])
	}
	return t
}

// hash_meets_target compares a mined digest with a target. Bitcoin compares the
// *displayed* hash (the byte-reversed digest) with the target, so the most
// significant word is the byte-swapped last state word.
@[inline]
fn hash_meets_target(h [8]u32, target [8]u32) bool {
	for i in 0 .. 8 {
		w := bswap32(h[7 - i])
		t := target[i]
		if w < t {
			return true
		}
		if w > t {
			return false
		}
	}
	return true // equal is valid (hash <= target)
}

// the 80-byte header of Bitcoin's genesis block, used as an end-to-end vector
const genesis_header_hex = '0100000000000000000000000000000000000000000000000000000000000000000000003ba3edfd7a7b12b27ac72c3e67768f617fc81bc3888a51323a9fb8aa4b1e5e4a29ab5f49ffff001d1dac2b7c'

// scan_cpu hashes a range of nonces and returns those whose block hash meets
// the target. `tail_prefix` is header bytes 64..75 (merkle tail, time, bits);
// the nonce fills the last four bytes. It is the reference implementation the
// GPU kernel is tested against, and the fallback when no GPU is available.
fn scan_cpu(mid [8]u32, tail_prefix [12]u8, base_nonce u32, count u32, target [8]u32) []u32 {
	mut found := []u32{}
	mut tail := [16]u8{}
	for i in 0 .. 12 {
		tail[i] = tail_prefix[i]
	}
	for k in 0 .. count {
		n := base_nonce + k
		tail[12] = u8(n)
		tail[13] = u8(n >> 8)
		tail[14] = u8(n >> 16)
		tail[15] = u8(n >> 24)
		h := sha256d_from_midstate(mid, tail[..])
		if hash_meets_target(h, target) {
			found << n
		}
	}
	return found
}

// hash_to_display_hex renders the block hash the way block explorers show it.
fn hash_to_display_hex(h [8]u32) string {
	bytes := state_to_bytes(h)
	mut sb := []u8{cap: 64}
	for i := bytes.len - 1; i >= 0; i-- {
		sb << hex_digit(bytes[i] >> 4)
		sb << hex_digit(bytes[i] & 0x0f)
	}
	return sb.bytestr()
}

@[inline]
fn hex_digit(v u8) u8 {
	if v < 10 {
		return v + u8(`0`)
	}
	return v - 10 + u8(`a`)
}

fn hex_to_bytes(s string) []u8 {
	assert s.len % 2 == 0
	mut out := []u8{cap: s.len / 2}
	for i := 0; i < s.len; i += 2 {
		out << (nibble(s[i]) << 4) | nibble(s[i + 1])
	}
	return out
}

@[inline]
fn nibble(c u8) u8 {
	if c >= `0` && c <= `9` {
		return c - `0`
	}
	if c >= `a` && c <= `f` {
		return c - `a` + 10
	}
	if c >= `A` && c <= `F` {
		return c - `A` + 10
	}
	return 0
}

fn bytes_to_hex(b []u8) string {
	mut sb := []u8{cap: b.len * 2}
	for v in b {
		sb << hex_digit(v >> 4)
		sb << hex_digit(v & 0x0f)
	}
	return sb.bytestr()
}

@[inline]
fn be_u32(b []u8, off int) u32 {
	return (u32(b[off]) << 24) | (u32(b[off + 1]) << 16) | (u32(b[off + 2]) << 8) | u32(b[off + 3])
}

@[inline]
fn le_u32(b []u8, off int) u32 {
	return u32(b[off]) | (u32(b[off + 1]) << 8) | (u32(b[off + 2]) << 16) | (u32(b[off + 3]) << 24)
}

fn u32_be_hex(x u32) string {
	mut b := []u8{len: 4}
	b[0] = u8(x >> 24)
	b[1] = u8(x >> 16)
	b[2] = u8(x >> 8)
	b[3] = u8(x)
	return bytes_to_hex(b)
}
