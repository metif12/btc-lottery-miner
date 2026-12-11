module main

const genesis_display_hash = '000000000019d6689c085ae165831e934ff763ae46a2a6c172b3f1b60a8ce26f'

fn reverse_bytes(b []u8) []u8 {
	mut r := []u8{len: b.len}
	for i in 0 .. b.len {
		r[i] = b[b.len - 1 - i]
	}
	return r
}

// A pool sends prevhash as the displayed hash with the 8 words in reverse
// order (least significant word first).
fn pool_prevhash_from_display(display_hex string) string {
	d := hex_to_bytes(display_hex)
	mut p := []u8{cap: 32}
	for i := 7; i >= 0; i-- {
		p << d[i * 4..i * 4 + 4]
	}
	return bytes_to_hex(p)
}

fn test_target_from_difficulty() {
	assert target_to_hex(target_from_difficulty('1')) == diff1_target_hex
	assert target_to_hex(target_from_difficulty('2')) == '000000007fff8000000000000000000000000000000000000000000000000000'
	assert target_to_hex(target_from_difficulty('0.5')) == '00000001fffe0000000000000000000000000000000000000000000000000000'
}

fn test_build_work_header_layout() {
	job := StratumJob{
		id:         'job1'
		prevhash:   pool_prevhash_from_display(genesis_display_hash)
		coinb1:     '0100000001000000000000000000000000000000000000000000000000000000000000000000000000ffffffff'
		coinb2:     'ffffffff0100f2052a0100000000000000'
		version:    '00000002'
		nbits:      '1d00ffff'
		ntime:      '29ab5f49'
		clean_jobs: true
	}
	w := build_work(job, 'aabbccdd', '00000000', target_from_nbits(0x1d00ffff))!
	// version is numeric hex in the job and little endian in the header
	assert w.prefix[0..4] == [u8(2), 0, 0, 0]
	// prevhash: header stores the internal order, i.e. reverse(displayed)
	expected_prev := reverse_bytes(hex_to_bytes(genesis_display_hash))
	for i in 0 .. 32 {
		assert w.prefix[4 + i] == expected_prev[i], 'prevhash byte ${i}'
	}
	// merkle root is the raw double-SHA256 digest of the coinbase
	cb := hex_to_bytes(job.coinb1 + 'aabbccdd' + '00000000' + job.coinb2)
	md := state_to_bytes(sha256d(cb))
	for i in 0 .. 28 {
		assert w.prefix[36 + i] == md[i], 'merkle byte ${i}'
	}
	for i in 0 .. 4 {
		assert w.tail_prefix[i] == md[28 + i], 'merkle tail byte ${i}'
	}
	// ntime / nbits: numeric hex -> little endian in the tail
	assert w.tail_prefix[4..8] == [u8(0x49), 0x5f, 0xab, 0x29]
	assert w.tail_prefix[8..12] == [u8(0xff), 0xff, 0x00, 0x1d]
	assert w.ntime == u32(0x29ab5f49)
	assert w.nbits == u32(0x1d00ffff)
	assert w.w0 == be_u32(w.nonce_tail(0), 0)
	// the midstate + tail path must reproduce a plain full-header hash
	tail := w.nonce_tail(12345)
	h_mid := sha256d_from_midstate(w.midstate, tail[..])
	mut full := []u8{cap: 80}
	full << w.prefix[..]
	full << tail[..]
	assert sha256d(full) == h_mid
}

fn test_stratum_message_parsing() {
	mut c := StratumClient{}
	sub := '{"id":1,"result":[[["mining.set_difficulty","a"],["mining.notify","b"]],"ab12cd34",4],"error":null}'
	c.sub_id = 1
	c.handle_line(sub)!
	assert c.extranonce1 == 'ab12cd34'
	assert c.extranonce2_size == 4
	diff := '{"id":null,"method":"mining.set_difficulty","params":[512]}'
	c.handle_line(diff)!
	assert c.difficulty == 512.0
	notify := '{"id":null,"method":"mining.notify","params":["job7","000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f","0100","ffff","[]","00000002","1d00ffff","29ab5f49",true]}'
	c.handle_line(notify)!
	assert c.has_job
	assert c.job.id == 'job7'
	assert c.job.version == '00000002'
	assert c.job.nbits == '1d00ffff'
	assert c.job.ntime == '29ab5f49'
	assert c.job.clean_jobs
	assert c.job.merkle_branches.len == 0
}
