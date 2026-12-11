module main

// stats.v: empirical sanity checks on SHA-256d output.
//
// These are "gross flaw" detectors, not a security proof: a real preimage
// shortcut would not show up as bit bias, but a badly broken implementation
// or a trivially structured output would.

fn popcount32(x u32) int {
	mut v := x
	mut c := 0
	for v != 0 {
		c += int(v & 1)
		v >>= 1
	}
	return c
}

fn header_with_nonce(base []u8, nonce u32) []u8 {
	mut h := base.clone()
	h[76] = u8(nonce)
	h[77] = u8(nonce >> 8)
	h[78] = u8(nonce >> 16)
	h[79] = u8(nonce >> 24)
	return h
}

fn cmd_stats(args []string) {
	mut samples := arg_int(args, '--samples', 20000)
	if samples < 1000 {
		samples = 1000
	}
	header := hex_to_bytes(genesis_header_hex)

	// bit balance: every one of the 256 output bits should be ~50/50
	mut ones := []u64{len: 256}
	for n in 0 .. samples {
		h := sha256d(header_with_nonce(header, u32(n)))
		b := state_to_bytes(h)
		for i in 0 .. 32 {
			for j in 0 .. 8 {
				if (b[i] >> u8(j)) & 1 == 1 {
					ones[i * 8 + j]++
				}
			}
		}
	}
	mut min_p := 1.0
	mut max_p := 0.0
	for c in ones {
		p := f64(c) / f64(samples)
		if p < min_p {
			min_p = p
		}
		if p > max_p {
			max_p = p
		}
	}
	println('[stats] bit balance over ${samples} hashes: min ${min_p:.4f}  max ${max_p:.4f}  (expected 0.5)')

	// avalanche: flipping one input bit should change ~half the output bits
	mut dist_total := u64(0)
	mut dist_n := u64(0)
	av_samples := samples / 8
	for n in 0 .. av_samples {
		base_nonce := u32(n)
		h0 := sha256d(header_with_nonce(header, base_nonce))
		for bit in 0 .. 32 {
			h1 := sha256d(header_with_nonce(header, base_nonce ^ (u32(1) << u32(bit))))
			mut dist := 0
			for i in 0 .. 8 {
				dist += popcount32(h0[i] ^ h1[i])
			}
			dist_total += u64(dist)
			dist_n++
		}
	}
	mean := f64(dist_total) / f64(dist_n)
	println('[stats] avalanche over ${dist_n} one-bit flips: mean ${mean:.2f} changed bits  (expected 128)')

	// nonce coverage sanity: a 32-bit counter visits each value once
	println('[stats] search space note: nonce is 32 bits and extranonce2 ' +
		'changes the coinbase, so every launch hashes a fresh header.')
}
