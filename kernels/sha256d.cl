// SHA-256d mining kernel.
//
// The host has already hashed the first 64 bytes of the 80-byte Bitcoin header
// (the "midstate"), so each work item only does:
//   - one SHA-256 block for header bytes 64..79 (time, bits, nonce + padding)
//   - one SHA-256 block for the second hash (32-byte digest + padding)
//
// `target` is in display order (most significant word first), matching the
// block hash as shown by explorers.

__constant uint SHA256_K[64] = {
	0x428a2f98u, 0x71374491u, 0xb5c0fbcfu, 0xe9b5dba5u, 0x3956c25bu, 0x59f111f1u, 0x923f82a4u, 0xab1c5ed5u,
	0xd807aa98u, 0x12835b01u, 0x243185beu, 0x550c7dc3u, 0x72be5d74u, 0x80deb1feu, 0x9bdc06a7u, 0xc19bf174u,
	0xe49b69c1u, 0xefbe4786u, 0x0fc19dc6u, 0x240ca1ccu, 0x2de92c6fu, 0x4a7484aau, 0x5cb0a9dcu, 0x76f988dau,
	0x983e5152u, 0xa831c66du, 0xb00327c8u, 0xbf597fc7u, 0xc6e00bf3u, 0xd5a79147u, 0x06ca6351u, 0x14292967u,
	0x27b70a85u, 0x2e1b2138u, 0x4d2c6dfcu, 0x53380d13u, 0x650a7354u, 0x766a0abbu, 0x81c2c92eu, 0x92722c85u,
	0xa2bfe8a1u, 0xa81a664bu, 0xc24b8b70u, 0xc76c51a3u, 0xd192e819u, 0xd6990624u, 0xf40e3585u, 0x106aa070u,
	0x19a4c116u, 0x1e376c08u, 0x2748774cu, 0x34b0bcb5u, 0x391c0cb3u, 0x4ed8aa4au, 0x5b9cca4fu, 0x682e6ff3u,
	0x748f82eeu, 0x78a5636fu, 0x84c87814u, 0x8cc70208u, 0x90befffau, 0xa4506cebu, 0xbef9a3f7u, 0xc67178f2u
};

#define ROTR(x, n) (((x) >> (n)) | ((x) << (32 - (n))))
#define CH(x, y, z) (((x) & (y)) ^ (~(x) & (z)))
#define MAJ(x, y, z) (((x) & (y)) ^ ((x) & (z)) ^ ((y) & (z)))
#define BSIG0(x) (ROTR(x, 2) ^ ROTR(x, 13) ^ ROTR(x, 22))
#define BSIG1(x) (ROTR(x, 6) ^ ROTR(x, 11) ^ ROTR(x, 25))
#define SSIG0(x) (ROTR(x, 7) ^ ROTR(x, 18) ^ ((x) >> 3))
#define SSIG1(x) (ROTR(x, 17) ^ ROTR(x, 19) ^ ((x) >> 10))
#define BSWAP(x) (((x) << 24) | (((x) & 0x0000ff00u) << 8) | (((x) & 0x00ff0000u) >> 8) | ((x) >> 24))

// Processes one 64-byte block. `w` holds the 16 message words and is used as a
// rolling schedule buffer.
static void sha256_block(uint h[8], uint w[16]) {
	uint a = h[0], b = h[1], c = h[2], d = h[3];
	uint e = h[4], f = h[5], g = h[6], hh = h[7];

#pragma unroll
	for (int i = 0; i < 64; ++i) {
		uint wi = w[i & 15];
		if (i >= 16) {
			wi += SSIG1(w[(i + 14) & 15]) + w[(i + 9) & 15] + SSIG0(w[(i + 1) & 15]);
			w[i & 15] = wi;
		}
		uint t1 = hh + BSIG1(e) + CH(e, f, g) + SHA256_K[i] + wi;
		uint t2 = BSIG0(a) + MAJ(a, b, c);
		hh = g;
		g = f;
		f = e;
		e = d + t1;
		d = c;
		c = b;
		b = a;
		a = t1 + t2;
	}
	h[0] += a; h[1] += b; h[2] += c; h[3] += d;
	h[4] += e; h[5] += f; h[6] += g; h[7] += hh;
}

__kernel void sha256d_scan(
	__global const uint *midstate,
	const uint w0,
	const uint ntime,
	const uint nbits,
	const uint base_nonce,
	__global const uint *target,
	__global uint *found,
	const uint max_found,
	const uint debug_mode,
	__global uint *debug)
{
	uint gid = get_global_id(0);
	uint nonce = base_nonce + gid;

	uint h[8];
#pragma unroll
	for (int i = 0; i < 8; ++i)
		h[i] = midstate[i];

	uint w[16];
	w[0] = w0;
	w[1] = BSWAP(ntime);
	w[2] = BSWAP(nbits);
	w[3] = BSWAP(nonce);
	w[4] = 0x80000000u;
#pragma unroll
	for (int i = 5; i < 15; ++i)
		w[i] = 0u;
	w[15] = 640u;
	sha256_block(h, w);

	uint h2[8] = { 0x6a09e667u, 0xbb67ae85u, 0x3c6ef372u, 0xa54ff53au,
		0x510e527fu, 0x9b05688cu, 0x1f83d9abu, 0x5be0cd19u };
	uint w2[16];
#pragma unroll
	for (int i = 0; i < 8; ++i)
		w2[i] = h[i];
	w2[8] = 0x80000000u;
#pragma unroll
	for (int i = 9; i < 15; ++i)
		w2[i] = 0u;
	w2[15] = 256u;
	sha256_block(h2, w2);

	if (debug_mode) {
#pragma unroll
		for (int i = 0; i < 8; ++i)
			debug[gid * 16 + i] = h[i];
#pragma unroll
		for (int i = 0; i < 8; ++i)
			debug[gid * 16 + 8 + i] = h2[i];
		return;
	}

	bool ok = true;
#pragma unroll
	for (int i = 0; i < 8; ++i) {
		uint x = BSWAP(h2[7 - i]);
		uint t = target[i];
		if (x < t) {
			ok = true;
			break;
		}
		if (x > t) {
			ok = false;
			break;
		}
	}
	if (ok) {
		uint idx = atomic_inc(&found[0]);
		if (idx < max_found)
			found[1 + idx] = nonce;
	}
}

// ---------------------------------------------------------------------------
// 2-way variant: each work item hashes two nonces side by side with uint2
// vectors. SHA-256 is latency bound, so independent lanes let the GPU overlap
// dependent instructions. Same maths, same target comparison.
// ---------------------------------------------------------------------------

static void sha256_block2(uint2 h[8], uint2 w[16]) {
	uint2 a = h[0], b = h[1], c = h[2], d = h[3];
	uint2 e = h[4], f = h[5], g = h[6], hh = h[7];

#pragma unroll
	for (int i = 0; i < 64; ++i) {
		uint2 wi = w[i & 15];
		if (i >= 16) {
			wi += SSIG1(w[(i + 14) & 15]) + w[(i + 9) & 15] + SSIG0(w[(i + 1) & 15]);
			w[i & 15] = wi;
		}
		uint2 t1 = hh + BSIG1(e) + CH(e, f, g) + (uint2)(SHA256_K[i], SHA256_K[i]) + wi;
		uint2 t2 = BSIG0(a) + MAJ(a, b, c);
		hh = g;
		g = f;
		f = e;
		e = d + t1;
		d = c;
		c = b;
		b = a;
		a = t1 + t2;
	}
	h[0] += a; h[1] += b; h[2] += c; h[3] += d;
	h[4] += e; h[5] += f; h[6] += g; h[7] += hh;
}

static bool meets_target_lane(const uint2 h[8], __global const uint *target, int lane) {
#pragma unroll
	for (int i = 0; i < 8; ++i) {
		uint raw = (lane == 0) ? h[7 - i].x : h[7 - i].y;
		uint x = BSWAP(raw);
		uint t = target[i];
		if (x < t)
			return true;
		if (x > t)
			return false;
	}
	return true;
}

__kernel void sha256d_scan2(
	__global const uint *midstate,
	const uint w0,
	const uint ntime,
	const uint nbits,
	const uint base_nonce,
	__global const uint *target,
	__global uint *found,
	const uint max_found,
	const uint debug_mode,
	__global uint *debug)
{
	uint gid = get_global_id(0);
	uint nonce0 = base_nonce + gid * 2;
	uint nonce1 = nonce0 + 1;

	uint2 h[8];
#pragma unroll
	for (int i = 0; i < 8; ++i)
		h[i] = (uint2)(midstate[i], midstate[i]);

	uint2 w[16];
	w[0] = (uint2)(w0, w0);
	w[1] = (uint2)(BSWAP(ntime), BSWAP(ntime));
	w[2] = (uint2)(BSWAP(nbits), BSWAP(nbits));
	w[3] = (uint2)(BSWAP(nonce0), BSWAP(nonce1));
	w[4] = (uint2)(0x80000000u, 0x80000000u);
#pragma unroll
	for (int i = 5; i < 15; ++i)
		w[i] = (uint2)(0u, 0u);
	w[15] = (uint2)(640u, 640u);
	sha256_block2(h, w);

	uint2 h2[8] = {
		(uint2)(0x6a09e667u, 0x6a09e667u), (uint2)(0xbb67ae85u, 0xbb67ae85u),
		(uint2)(0x3c6ef372u, 0x3c6ef372u), (uint2)(0xa54ff53au, 0xa54ff53au),
		(uint2)(0x510e527fu, 0x510e527fu), (uint2)(0x9b05688cu, 0x9b05688cu),
		(uint2)(0x1f83d9abu, 0x1f83d9abu), (uint2)(0x5be0cd19u, 0x5be0cd19u)
	};
	uint2 w2[16];
#pragma unroll
	for (int i = 0; i < 8; ++i)
		w2[i] = h[i];
	w2[8] = (uint2)(0x80000000u, 0x80000000u);
#pragma unroll
	for (int i = 9; i < 15; ++i)
		w2[i] = (uint2)(0u, 0u);
	w2[15] = (uint2)(256u, 256u);
	sha256_block2(h2, w2);

	if (debug_mode) {
#pragma unroll
		for (int i = 0; i < 8; ++i) {
			debug[gid * 16 + i] = h2[i].x;
			debug[gid * 16 + 8 + i] = h2[i].y;
		}
		return;
	}

	if (meets_target_lane(h2, target, 0)) {
		uint idx = atomic_inc(&found[0]);
		if (idx < max_found)
			found[1 + idx] = nonce0;
	}
	if (meets_target_lane(h2, target, 1)) {
		uint idx = atomic_inc(&found[0]);
		if (idx < max_found)
			found[1 + idx] = nonce1;
	}
}
