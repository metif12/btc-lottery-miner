module main

import crypto.sha256

fn test_sha256_known_vectors() {
	// FIPS 180-2 vectors
	assert bytes_to_hex(state_to_bytes(sha256('abc'.bytes()))) == 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
	assert bytes_to_hex(state_to_bytes(sha256([]u8{}))) == 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855'
	// 56-byte input exercises the padding edge case
	long := 'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'
	assert bytes_to_hex(state_to_bytes(sha256(long.bytes()))) == '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1'
}

fn test_sha256_matches_stdlib() {
	// crypto.sha256 is the V standard library implementation (the one RamzAra
	// uses too); our mining core must agree with it on every input shape.
	inputs := [''.bytes(), 'abc'.bytes(),
		'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'.bytes(),
		hex_to_bytes(genesis_header_hex)]
	for data in inputs {
		assert state_to_bytes(sha256(data)) == sha256.sum256(data)
	}
}

// The genesis block is an end-to-end vector for hashing, byte order and target
// comparison at once.
fn test_genesis_block_hash() {
	header := hex_to_bytes(genesis_header_hex)
	assert header.len == 80
	h := sha256d(header)
	assert hash_to_display_hex(h) == '000000000019d6689c085ae165831e934ff763ae46a2a6c172b3f1b60a8ce26f'
}

fn test_midstate_matches_full_hash() {
	header := hex_to_bytes(genesis_header_hex)
	mid := header_midstate(header[0..64])
	h := sha256d_from_midstate(mid, header[64..80])
	assert h == sha256d(header)
}

fn test_nbits_decoding() {
	assert target_to_hex(target_from_nbits(0x1d00ffff)) == '00000000ffff0000000000000000000000000000000000000000000000000000'
	assert target_to_hex(target_from_nbits(0x207fffff)) == '7fffff0000000000000000000000000000000000000000000000000000000000'
}

fn test_target_comparison() {
	header := hex_to_bytes(genesis_header_hex)
	h := sha256d(header)
	assert hash_meets_target(h, target_from_nbits(0x1d00ffff))
	// easier target than the hash: must pass
	assert hash_meets_target(h, target_from_nbits(0x207fffff))
	// impossible target: must fail
	assert !hash_meets_target(h, [u32(0), 0, 0, 0, 0, 0, 0, 1]!)
	// all-zero hash always passes a non-zero target
	assert hash_meets_target([u32(0), 0, 0, 0, 0, 0, 0, 0]!, target_from_nbits(0x1d00ffff))
}

fn test_hex_roundtrip() {
	b := hex_to_bytes('00ff10ab')
	assert b == [u8(0), 0xff, 0x10, 0xab]
	assert bytes_to_hex(b) == '00ff10ab'
}
