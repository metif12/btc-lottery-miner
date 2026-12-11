module main

// OpenCL GPU backend. The runtime is loaded dynamically through c/cl_dyn.h,
// so no OpenCL SDK or import library is needed at build time.

#include "c/cl_dyn.h"

const gpu_kernel_src = $embed_file('kernels/sha256d.cl').to_string()

fn C.clx_load() int
fn C.clx_platform_count() int
fn C.clx_platform_name(idx int, out &u8, outlen int) int
fn C.clx_device_count(platform int) int
fn C.clx_device_name(platform int, device int, out &u8, outlen int) int
fn C.clx_device_cus(platform int, device int) int
fn C.clx_device_max_wg(platform int, device int) int
fn C.clx_context(platform int, device int, err &int) voidptr
fn C.clx_queue(ctx voidptr, platform int, device int, err &int) voidptr
fn C.clx_program(ctx voidptr, platform int, device int, src &u8, err &int, log &u8, loglen int) voidptr
fn C.clx_kernel(prog voidptr, name &u8, err &int) voidptr
fn C.clx_buffer(ctx voidptr, size u64, flags int, err &int) voidptr
fn C.clx_arg_buffer(kernel voidptr, idx int, buf voidptr) int
fn C.clx_arg_u32(kernel voidptr, idx int, val u32) int
fn C.clx_write(queue voidptr, buf voidptr, data voidptr, size u64) int
fn C.clx_read(queue voidptr, buf voidptr, data voidptr, size u64) int
fn C.clx_ndrange(queue voidptr, kernel voidptr, global u64, local u64) int
fn C.clx_finish(queue voidptr) int
fn C.clx_release(obj voidptr)
fn C.clx_release_kernel(obj voidptr)
fn C.clx_release_program(obj voidptr)
fn C.clx_release_queue(obj voidptr)
fn C.clx_release_context(obj voidptr)

const clx_mem_read_only = 4
const clx_mem_read_write = 1

pub struct GpuDevice {
pub:
	platform      int
	device        int
	platform_name string
	device_name   string
	cus           int
}

pub struct GpuMiner {
mut:
	ctx         voidptr
	queue       voidptr
	program     voidptr
	kernel      voidptr
	buf_mid     voidptr
	buf_target  voidptr
	buf_found   voidptr
	buf_debug   voidptr
	kernel2     voidptr
	wide        bool
	max_found   u32 = 256
	max_debug   u32 = 4096
	local_size  u32 = 256
	platform    int
	device      int
	device_name string
	initialized bool
}

fn cstr_trim(buf []u8) string {
	mut n := 0
	for n < buf.len && buf[n] != 0 {
		n++
	}
	return buf[..n].bytestr()
}

fn fa8_to_arr(a [8]u32) []u32 {
	mut r := []u32{cap: 8}
	for x in a {
		r << x
	}
	return r
}

pub fn gpu_available() bool {
	return C.clx_load() == 0
}

pub fn gpu_list_devices() []GpuDevice {
	mut out := []GpuDevice{}
	if C.clx_load() != 0 {
		return out
	}
	np := C.clx_platform_count()
	for p in 0 .. np {
		mut pb := []u8{len: 256}
		C.clx_platform_name(p, pb.data, pb.len)
		pname := cstr_trim(pb)
		nd := C.clx_device_count(p)
		for d in 0 .. nd {
			mut db := []u8{len: 256}
			C.clx_device_name(p, d, db.data, db.len)
			out << GpuDevice{
				platform:      p
				device:        d
				platform_name: pname
				device_name:   cstr_trim(db)
				cus:           C.clx_device_cus(p, d)
			}
		}
	}
	return out
}

// gpu_default_device picks the GPU with the most compute units (the discrete
// card on this machine).
pub fn gpu_default_device() int {
	devs := gpu_list_devices()
	mut best := -1
	mut best_cus := -1
	for i, d in devs {
		if d.cus > best_cus {
			best_cus = d.cus
			best = i
		}
	}
	return best
}

pub fn gpu_init(mut g GpuMiner, dev GpuDevice) ! {
	if C.clx_load() != 0 {
		return error('OpenCL runtime (OpenCL.dll) not found')
	}
	mut err := 0
	g.platform = dev.platform
	g.device = dev.device
	g.device_name = dev.device_name
	g.ctx = C.clx_context(dev.platform, dev.device, &err)
	if isnil(g.ctx) {
		return error('clCreateContext failed: ${err}')
	}
	g.queue = C.clx_queue(g.ctx, dev.platform, dev.device, &err)
	if isnil(g.queue) {
		return error('clCreateCommandQueue failed: ${err}')
	}
	mut log := []u8{len: 16384}
	g.program = C.clx_program(g.ctx, dev.platform, dev.device, gpu_kernel_src.str, &err, log.data,
		log.len)
	if isnil(g.program) {
		return error('OpenCL kernel build failed (${err}):\n${cstr_trim(log)}')
	}
	g.kernel = C.clx_kernel(g.program, c'sha256d_scan', &err)
	if isnil(g.kernel) {
		return error('clCreateKernel failed: ${err}')
	}
	g.kernel2 = C.clx_kernel(g.program, c'sha256d_scan2', &err)
	if isnil(g.kernel2) {
		return error('clCreateKernel (2-way) failed: ${err}')
	}
	g.buf_mid = C.clx_buffer(g.ctx, 32, clx_mem_read_only, &err)
	g.buf_target = C.clx_buffer(g.ctx, 32, clx_mem_read_only, &err)
	g.buf_found = C.clx_buffer(g.ctx, u64(g.max_found + 1) * 4, clx_mem_read_write, &err)
	g.buf_debug = C.clx_buffer(g.ctx, u64(g.max_debug) * 16 * 4, clx_mem_read_write, &err)
	if isnil(g.buf_mid) || isnil(g.buf_target) || isnil(g.buf_found) || isnil(g.buf_debug) {
		return error('clCreateBuffer failed: ${err}')
	}
	max_wg := C.clx_device_max_wg(dev.platform, dev.device)
	if max_wg > 0 && u32(max_wg) < g.local_size {
		g.local_size = u32(max_wg)
	}
	g.initialized = true
}

fn (mut g GpuMiner) set_common_args(mid [8]u32, w0 u32, ntime u32, nbits u32, base_nonce u32, target [8]u32) {
	mid_a := fa8_to_arr(mid)
	tgt_a := fa8_to_arr(target)
	C.clx_write(g.queue, g.buf_mid, mid_a.data, 32)
	C.clx_write(g.queue, g.buf_target, tgt_a.data, 32)
	C.clx_arg_buffer(g.kernel, 0, g.buf_mid)
	C.clx_arg_u32(g.kernel, 1, w0)
	C.clx_arg_u32(g.kernel, 2, ntime)
	C.clx_arg_u32(g.kernel, 3, nbits)
	C.clx_arg_u32(g.kernel, 4, base_nonce)
	C.clx_arg_buffer(g.kernel, 5, g.buf_target)
	C.clx_arg_buffer(g.kernel, 6, g.buf_found)
	C.clx_arg_u32(g.kernel, 7, g.max_found)
	C.clx_arg_buffer(g.kernel, 9, g.buf_debug)
}

// gpu_scan hashes `count` nonces starting at base_nonce and returns the nonces
// whose block hash meets `target`.
pub fn gpu_scan(mut g GpuMiner, mid [8]u32, w0 u32, ntime u32, nbits u32, base_nonce u32, count u32, target [8]u32) []u32 {
	if !g.initialized || count == 0 {
		return []
	}
	// round down to a multiple of the local work size
	n := count - (count % g.local_size)
	if n == 0 {
		return []
	}
	mut found_buf := []u32{len: int(g.max_found) + 1}
	found_buf[0] = 0
	C.clx_write(g.queue, g.buf_found, found_buf.data, u64(found_buf.len * 4))
	g.set_common_args(mid, w0, ntime, nbits, base_nonce, target)
	C.clx_arg_u32(g.kernel, 8, 0)
	C.clx_ndrange(g.queue, g.kernel, u64(n), u64(g.local_size))
	C.clx_finish(g.queue)
	C.clx_read(g.queue, g.buf_found, found_buf.data, u64(found_buf.len * 4))
	mut out := []u32{}
	got := found_buf[0]
	mut i := 0
	for i < int(got) && i < int(g.max_found) {
		out << found_buf[1 + i]
		i++
	}
	return out
}

// gpu_scan_wide is the 2-way kernel: each work item hashes two consecutive
// nonces. `count` must be even; the effective range is rounded to the local
// work size.
pub fn gpu_scan_wide(mut g GpuMiner, mid [8]u32, w0 u32, ntime u32, nbits u32, base_nonce u32, count u32, target [8]u32) []u32 {
	if !g.initialized || count < 2 {
		return []
	}
	n := count - (count % (g.local_size * 2))
	if n == 0 {
		return []
	}
	mut found_buf := []u32{len: int(g.max_found) + 1}
	found_buf[0] = 0
	C.clx_write(g.queue, g.buf_found, found_buf.data, u64(found_buf.len * 4))
	mid_a := fa8_to_arr(mid)
	tgt_a := fa8_to_arr(target)
	C.clx_write(g.queue, g.buf_mid, mid_a.data, 32)
	C.clx_write(g.queue, g.buf_target, tgt_a.data, 32)
	C.clx_arg_buffer(g.kernel2, 0, g.buf_mid)
	C.clx_arg_u32(g.kernel2, 1, w0)
	C.clx_arg_u32(g.kernel2, 2, ntime)
	C.clx_arg_u32(g.kernel2, 3, nbits)
	C.clx_arg_u32(g.kernel2, 4, base_nonce)
	C.clx_arg_buffer(g.kernel2, 5, g.buf_target)
	C.clx_arg_buffer(g.kernel2, 6, g.buf_found)
	C.clx_arg_u32(g.kernel2, 7, g.max_found)
	C.clx_arg_u32(g.kernel2, 8, 0)
	C.clx_arg_buffer(g.kernel2, 9, g.buf_debug)
	C.clx_ndrange(g.queue, g.kernel2, u64(n / 2), u64(g.local_size))
	C.clx_finish(g.queue)
	C.clx_read(g.queue, g.buf_found, found_buf.data, u64(found_buf.len * 4))
	mut out := []u32{}
	got := found_buf[0]
	mut i := 0
	for i < int(got) && i < int(g.max_found) {
		out << found_buf[1 + i]
		i++
	}
	return out
}

// gpu_debug_hashes returns the intermediate and final SHA-256d state of
// `count` consecutive nonces (8 words after the first hash, 8 after the
// second). Used to cross-check the kernel against the V implementation.
pub fn gpu_debug_hashes(mut g GpuMiner, mid [8]u32, w0 u32, ntime u32, nbits u32, base_nonce u32, count u32) [][16]u32 {
	mut out := [][16]u32{}
	if !g.initialized || count == 0 || count > g.max_debug {
		return out
	}
	n := count - (count % g.local_size)
	if n == 0 {
		return out
	}
	g.set_common_args(mid, w0, ntime, nbits, base_nonce, [8]u32{})
	C.clx_arg_u32(g.kernel, 8, 1)
	C.clx_ndrange(g.queue, g.kernel, u64(n), u64(g.local_size))
	C.clx_finish(g.queue)
	mut dbg := []u32{len: int(n) * 16}
	C.clx_read(g.queue, g.buf_debug, dbg.data, u64(dbg.len * 4))
	for i in 0 .. int(n) {
		mut h := [16]u32{}
		for j in 0 .. 16 {
			h[j] = dbg[i * 16 + j]
		}
		out << h
	}
	return out
}

// gpu_selftest compares 256 kernel hashes against the V implementation and
// checks the nonce filter over a range. Returns the number of mismatches.
pub fn gpu_selftest(mut g GpuMiner) !int {
	header := hex_to_bytes(genesis_header_hex)
	mid := header_midstate(header[0..64])
	ntime := le_u32(header, 68)
	nbits := le_u32(header, 72)
	count := u32(256)
	base := u32(1000)
	hashes := gpu_debug_hashes(mut g, mid, 0, ntime, nbits, base, count)
	if hashes.len != int(count) {
		return error('debug run returned ${hashes.len} hashes')
	}
	mut mismatches := 0
	mut tail := [16]u8{}
	for i in 0 .. 4 {
		tail[4 + i] = u8(ntime >> (u32(i) * 8))
		tail[8 + i] = u8(nbits >> (u32(i) * 8))
	}
	for i in 0 .. int(count) {
		nonce := base + u32(i)
		tail[12] = u8(nonce)
		tail[13] = u8(nonce >> 8)
		tail[14] = u8(nonce >> 16)
		tail[15] = u8(nonce >> 24)
		e1 := sha256_from_midstate(mid, tail[..])
		e2 := sha256d_from_midstate(mid, tail[..])
		mut got1 := [8]u32{}
		mut got2 := [8]u32{}
		for j in 0 .. 8 {
			got1[j] = hashes[i][j]
			got2[j] = hashes[i][8 + j]
		}
		if got1 != e1 || got2 != e2 {
			mismatches++
		}
	}
	mut tail_prefix := [12]u8{}
	for i in 0 .. 12 {
		tail_prefix[i] = header[64 + i]
	}
	w0 := be_u32(header, 64)
	target := target_from_nbits(0x207fffff)
	gf := gpu_scan(mut g, mid, w0, ntime, nbits, u32(5000), count, target)
	mut cf := scan_cpu(mid, tail_prefix, u32(5000), count, target)
	cf.sort()
	mut gfs := gf.clone()
	gfs.sort()
	if gfs != cf {
		mismatches++
	}
	// 2-way kernel: same check with a target that yields a handful of hits
	wide_count := u32(512)
	wide_target := [u32(0x0fffffff), 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff,
		0xffffffff, 0xffffffff]!
	gwf := gpu_scan_wide(mut g, mid, w0, ntime, nbits, u32(9000), wide_count, wide_target)
	mut cwf := scan_cpu(mid, tail_prefix, u32(9000), wide_count, wide_target)
	cwf.sort()
	mut gwfs := gwf.clone()
	gwfs.sort()
	if gwfs != cwf {
		mismatches++
	}
	return mismatches
}

pub fn (mut g GpuMiner) release() {
	if !g.initialized {
		return
	}
	C.clx_release(g.buf_debug)
	C.clx_release(g.buf_found)
	C.clx_release(g.buf_target)
	C.clx_release(g.buf_mid)
	C.clx_release_kernel(g.kernel2)
	C.clx_release_kernel(g.kernel)
	C.clx_release_program(g.program)
	C.clx_release_queue(g.queue)
	C.clx_release_context(g.ctx)
	g.initialized = false
}
