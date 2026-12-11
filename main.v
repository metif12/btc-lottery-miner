module main

import os
import time

// The receiving address is only a default; override with --address.
const default_address = 'bc1qxd7dspmg4lpp89yfs3m3nwj2w7r6pl0vlntjtk'

fn main() {
	args := os.args
	cmd := if args.len > 1 { args[1] } else { '' }
	rest := if args.len > 2 { args[2..] } else { []string{} }
	match cmd {
		'devices' { cmd_devices() }
		'selftest' { cmd_selftest() }
		'bench' { cmd_bench(rest) }
		'odds' { cmd_odds(rest) }
		'stats' { cmd_stats(rest) }
		'mine' { cmd_mine(rest) }
		else { print_help() }
	}
}

fn print_help() {
	println('btc-lottery-miner - Bitcoin solo lottery miner (OpenCL GPU + V)')
	println('')
	println('usage:')
	println('  v run . devices                     list OpenCL GPUs')
	println('  v run . selftest                    cross-check the GPU kernel against V')
	println('  v run . bench [--seconds N] [--gpu N]')
	println('  v run . odds [--hashrate H] [--difficulty D]')
	println('  v run . stats [--samples N]         bit-balance and avalanche checks')
	println('  v run . mine [--address ADDR] [--pool HOST] [--port P] [--worker W]')
	println('                [--gpu N] [--chunk N] [--seconds N]')
	println('')
	println('default address: ${default_address}')
}

fn arg_value(args []string, name string, def string) string {
	for i, a in args {
		if a == name && i + 1 < args.len {
			return args[i + 1]
		}
		if a.starts_with(name + '=') {
			return a[name.len + 1..]
		}
	}
	return def
}

fn arg_int(args []string, name string, def int) int {
	s := arg_value(args, name, '')
	if s == '' {
		return def
	}
	return int(s.int())
}

fn arg_f64(args []string, name string, def f64) f64 {
	s := arg_value(args, name, '')
	if s == '' {
		return def
	}
	return s.f64()
}

fn cmd_devices() {
	if !gpu_available() {
		println('OpenCL runtime not found')
		return
	}
	devs := gpu_list_devices()
	if devs.len == 0 {
		println('no GPU devices found')
		return
	}
	for i, d in devs {
		println('[${i}] ${d.platform_name} / ${d.device_name} (${d.cus} compute units)')
	}
}

fn cmd_selftest() {
	mut g := open_gpu(-1) or {
		println('[gpu] ${err}')
		return
	}
	defer {
		g.release()
	}
	n := gpu_selftest(mut g) or {
		println('[gpu] selftest error: ${err}')
		return
	}
	if n == 0 {
		println('[gpu] selftest OK: kernel matches the CPU SHA-256d implementation')
	} else {
		println('[gpu] selftest FAILED: ${n} mismatches')
	}
}

fn cmd_bench(args []string) {
	secs := arg_f64(args, '--seconds', 10.0)
	chunk := u32(arg_int(args, '--chunk', 1 << 24))
	gpu_idx := arg_int(args, '--gpu', -1)
	wide := arg_int(args, '--wide', 0) == 1
	mut g := open_gpu(gpu_idx) or {
		println('[gpu] ${err}')
		return
	}
	defer {
		g.release()
	}
	local := arg_int(args, '--local', int(g.local_size))
	if local > 0 && local <= 1024 {
		g.local_size = u32(local)
	}
	println('[bench] local work size ${g.local_size}  mode ${if wide { '2-way' } else { '1-way' }}')
	header := hex_to_bytes(genesis_header_hex)
	mid := header_midstate(header[0..64])
	ntime := le_u32(header, 68)
	nbits := le_u32(header, 72)
	w0 := be_u32(header, 64)
	target := target_from_nbits(nbits)
	mut total := u64(0)
	mut nonce := u32(0)
	start := time.now()
	for time.since(start).seconds() < secs {
		if wide {
			gpu_scan_wide(mut g, mid, w0, ntime, nbits, nonce, chunk, target)
		} else {
			gpu_scan(mut g, mid, w0, ntime, nbits, nonce, chunk, target)
		}
		nonce += chunk
		total += chunk
	}
	elapsed := time.since(start).seconds()
	println('[bench] ${total} hashes in ${elapsed:.2f}s = ${human_hashrate(f64(total) / elapsed)}')
}

fn odds_line(hashrate f64, difficulty f64, label string, window_sec f64) {
	p := probability_of_block(hashrate * window_sec, difficulty)
	inv := if p > 0.0 { 1.0 / p } else { 0.0 }
	println('  ${label:8}: probability ${p:.3e}   (1 in ${inv:.3e})')
}

fn cmd_odds(args []string) {
	hashrate := arg_f64(args, '--hashrate', 300e6)
	difficulty := arg_f64(args, '--difficulty', 1.45e14)
	secs := expected_seconds_for_block(hashrate, difficulty)
	println('[odds] hashrate ${human_hashrate(hashrate)}, network difficulty ${difficulty:.3e}')
	println('  mean time to a block: ${human_duration(secs)}')
	odds_line(hashrate, difficulty, '1 hour', 3600.0)
	odds_line(hashrate, difficulty, '1 day', 86400.0)
	odds_line(hashrate, difficulty, '1 year', 31557600.0)
}
