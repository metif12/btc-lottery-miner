module main

import math
import math.big

// target.v: Bitcoin target / difficulty arithmetic.
//
// A hash meets a target when the displayed block hash (byte-reversed digest)
// is numerically <= target. Difficulty is relative to the "diff 1" target.

const diff1_target_hex = '00000000ffff0000000000000000000000000000000000000000000000000000'

const max_target = [u32(0xffffffff), 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff,
	0xffffffff, 0xffffffff]!

fn target_from_hex(s string) [8]u32 {
	mut hexstr := s.trim_space().to_lower()
	if hexstr.starts_with('0x') {
		hexstr = hexstr[2..]
	}
	for hexstr.len < 64 {
		hexstr = '0' + hexstr
	}
	b := hex_to_bytes(hexstr)
	mut t := [8]u32{}
	for i in 0 .. 8 {
		t[i] = be_u32(b, i * 4)
	}
	return t
}

@[markused]
fn target_to_hex(t [8]u32) string {
	mut b := []u8{cap: 32}
	for w in t {
		b << u8(w >> 24)
		b << u8(w >> 16)
		b << u8(w >> 8)
		b << u8(w)
	}
	return bytes_to_hex(b)
}

// target_from_difficulty computes diff1 / difficulty exactly, using big ints.
// The difficulty may be fractional (e.g. "0.5").
fn target_from_difficulty(ds string) [8]u32 {
	mut s := ds.trim_space()
	if s == '' {
		s = '1'
	}
	mut num_s := s
	mut den_s := '1'
	if dot := s.index('.') {
		frac := s[dot + 1..]
		num_s = s[..dot] + frac
		den_s = '1' + '0'.repeat(frac.len)
	}
	num := big.integer_from_string(num_s) or { big.integer_from_int(1) }
	den := big.integer_from_string(den_s) or { big.integer_from_int(1) }
	if num.signum == 0 {
		return max_target
	}
	d1 := big.integer_from_bytes(hex_to_bytes(diff1_target_hex))
	t := (d1 * den) / num
	th := t.hex()
	if th.len > 64 {
		return max_target
	}
	mut padded := th
	for padded.len < 64 {
		padded = '0' + padded
	}
	return target_from_hex(padded)
}

// difficulty_from_words approximates diff1 / value from the four most
// significant 32-bit words of a 256-bit number (enough for mainnet targets,
// which are around 2^178).
fn difficulty_from_words(w []u32) f64 {
	mut top := 0.0
	for i in 0 .. 4 {
		top = top * 4294967296.0 + f64(w[i])
	}
	if top <= 0.0 {
		return 1e30
	}
	// 0xffff * 2^80: diff1 expressed in units of 2^128
	return 79228162514264337593543950336.0 / top
}

// hash_difficulty approximates the difficulty of a block hash. Only used for
// the "best share" display.
fn hash_difficulty(h [8]u32) f64 {
	return difficulty_from_words([bswap32(h[7]), bswap32(h[6]), bswap32(h[5]), bswap32(h[4])])
}

// target_difficulty approximates the difficulty encoded by a target.
fn target_difficulty(t [8]u32) f64 {
	return difficulty_from_words([t[0], t[1], t[2], t[3]])
}

// expected_hashes returns the mean number of hashes needed for one block.
fn expected_hashes(difficulty f64) f64 {
	return difficulty * 4294967296.0
}

// probability_of_block is the chance of finding at least one block after
// `hashes` hashes (the waiting time is exponentially distributed).
fn probability_of_block(hashes f64, difficulty f64) f64 {
	if difficulty <= 0.0 {
		return 1.0
	}
	return 1.0 - math.exp(-hashes / expected_hashes(difficulty))
}

// expected_seconds_for_block returns the mean wait at a given hash rate.
fn expected_seconds_for_block(hashrate f64, difficulty f64) f64 {
	if hashrate <= 0.0 {
		return math.inf(1)
	}
	return expected_hashes(difficulty) / hashrate
}

fn human_duration(seconds f64) string {
	if seconds < 60.0 {
		return '${seconds:.1f} seconds'
	}
	minutes := seconds / 60.0
	if minutes < 60.0 {
		return '${minutes:.1f} minutes'
	}
	hours := minutes / 60.0
	if hours < 24.0 {
		return '${hours:.1f} hours'
	}
	days := hours / 24.0
	if days < 365.25 {
		return '${days:.1f} days'
	}
	years := days / 365.25
	if years < 1e6 {
		return '${years:.1f} years'
	}
	return '${years:.3e} years'
}

fn human_hashrate(h f64) string {
	if h >= 1e12 {
		return '${h / 1e12:.2f} TH/s'
	}
	if h >= 1e9 {
		return '${h / 1e9:.2f} GH/s'
	}
	if h >= 1e6 {
		return '${h / 1e6:.2f} MH/s'
	}
	if h >= 1e3 {
		return '${h / 1e3:.2f} kH/s'
	}
	return '${h:.1f} H/s'
}
