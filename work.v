module main

// work.v: turns a Stratum job into the 80-byte Bitcoin header and the
// midstate/target values consumed by the CPU and GPU scanners.

struct StratumJob {
mut:
	id              string
	prevhash        string
	coinb1          string
	coinb2          string
	merkle_branches []string
	version         string
	nbits           string
	ntime           string
	clean_jobs      bool
}

struct Work {
mut:
	job_id       string
	extranonce2  string
	ntime_hex    string
	prefix       [64]u8
	tail_prefix  [12]u8
	midstate     [8]u32
	w0           u32
	ntime        u32
	nbits        u32
	target       [8]u32
	share_target [8]u32
}

fn build_work(job StratumJob, extranonce1 string, extranonce2 string, share_target [8]u32) !Work {
	if job.id == '' || job.coinb1 == '' || job.coinb2 == '' {
		return error('incomplete job')
	}
	vb := hex_to_bytes(job.version)
	ph := hex_to_bytes(job.prevhash)
	nt := hex_to_bytes(job.ntime)
	nb := hex_to_bytes(job.nbits)
	if vb.len != 4 || ph.len != 32 || nt.len != 4 || nb.len != 4 {
		return error('malformed job fields')
	}
	coinbase_hex := job.coinb1 + extranonce1 + extranonce2 + job.coinb2
	coinbase := hex_to_bytes(coinbase_hex)
	mut merkle := sha256d(coinbase)
	for branch_hex in job.merkle_branches {
		branch := hex_to_bytes(branch_hex)
		if branch.len != 32 {
			return error('malformed merkle branch')
		}
		mut pair := []u8{cap: 64}
		pair << state_to_bytes(merkle)[..]
		pair << branch
		merkle = sha256d(pair)
	}
	merkle_bytes := state_to_bytes(merkle)

	mut header := [80]u8{}
	// version: stratum sends the numeric value in hex (big endian); the
	// header stores it little endian.
	for i in 0 .. 4 {
		header[i] = vb[3 - i]
	}
	// prevhash: stratum sends the displayed hash as 8 little-endian words;
	// the header wants the internal order, i.e. each word byte-reversed.
	for i in 0 .. 8 {
		for j in 0 .. 4 {
			header[4 + i * 4 + j] = ph[i * 4 + (3 - j)]
		}
	}
	// merkle root: the raw double-SHA256 digest in internal order.
	for i in 0 .. 32 {
		header[36 + i] = merkle_bytes[i]
	}
	// ntime / nbits: numeric big-endian hex -> little endian in the header.
	for i in 0 .. 4 {
		header[68 + i] = nt[3 - i]
		header[72 + i] = nb[3 - i]
	}

	mut w := Work{
		job_id:       job.id
		extranonce2:  extranonce2
		ntime_hex:    job.ntime
		share_target: share_target
	}
	for i in 0 .. 64 {
		w.prefix[i] = header[i]
	}
	for i in 0 .. 12 {
		w.tail_prefix[i] = header[64 + i]
	}
	w.midstate = header_midstate(header[0..64])
	w.w0 = be_u32(header[..], 64)
	w.ntime = be_u32(nt, 0)
	w.nbits = be_u32(nb, 0)
	w.target = target_from_nbits(w.nbits)
	return w
}

fn (w Work) nonce_tail(nonce u32) [16]u8 {
	mut tail := [16]u8{}
	for i in 0 .. 12 {
		tail[i] = w.tail_prefix[i]
	}
	tail[12] = u8(nonce)
	tail[13] = u8(nonce >> 8)
	tail[14] = u8(nonce >> 16)
	tail[15] = u8(nonce >> 24)
	return tail
}

fn (w Work) hash_for_nonce(nonce u32) [8]u32 {
	tail := w.nonce_tail(nonce)
	return sha256d_from_midstate(w.midstate, tail[..])
}
