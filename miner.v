module main

import os
import time

// miner.v: configuration, GPU selection and the Stratum mining loop.

struct MineConfig {
	address   string
	host      string
	port      int
	worker    string
	gpu_index int
	chunk     u32
	seconds   f64
}

fn load_mine_config(args []string) MineConfig {
	conf := read_config('miner.conf')
	return MineConfig{
		address:   cfg_str(args, conf, '--address', 'address', default_address)
		host:      cfg_str(args, conf, '--pool', 'pool', 'solo.ckpool.org')
		port:      cfg_int(args, conf, '--port', 'port', 3333)
		worker:    cfg_str(args, conf, '--worker', 'worker', 'vminer')
		gpu_index: cfg_int(args, conf, '--gpu', 'gpu', -1)
		chunk:     u32(cfg_int(args, conf, '--chunk', 'chunk', 1 << 26))
		seconds:   arg_f64(args, '--seconds', 0.0)
	}
}

// read_config reads a simple key = value file (miner.conf). The address and
// pool settings are configurable there; command line flags win over it.
fn read_config(path string) map[string]string {
	mut m := map[string]string{}
	if !os.exists(path) {
		return m
	}
	lines := os.read_lines(path) or { return m }
	for line in lines {
		l := line.trim_space()
		if l == '' || l.starts_with('#') {
			continue
		}
		if eq := l.index('=') {
			m[l[..eq].trim_space()] = l[eq + 1..].trim_space()
		}
	}
	return m
}

fn cfg_str(args []string, conf map[string]string, cli_name string, key string, def string) string {
	v := arg_value(args, cli_name, '')
	if v != '' {
		return v
	}
	if key in conf && conf[key] != '' {
		return conf[key]
	}
	return def
}

fn cfg_int(args []string, conf map[string]string, cli_name string, key string, def int) int {
	s := cfg_str(args, conf, cli_name, key, '')
	if s == '' {
		return def
	}
	return int(s.int())
}

fn open_gpu(index int) !GpuMiner {
	if !gpu_available() {
		return error('OpenCL runtime not available')
	}
	devs := gpu_list_devices()
	if devs.len == 0 {
		return error('no OpenCL GPU devices found')
	}
	idx := if index >= 0 && index < devs.len { index } else { gpu_default_device() }
	println('[gpu] using ${devs[idx].device_name} (${devs[idx].cus} compute units, ${devs[idx].platform_name})')
	mut g := GpuMiner{}
	gpu_init(mut g, devs[idx])!
	return g
}

fn extranonce2_hex(counter u64, size int) string {
	if size <= 0 {
		return ''
	}
	mut b := []u8{len: size}
	mut v := counter
	for i := size - 1; i >= 0; i-- {
		b[i] = u8(v)
		v >>= 8
	}
	return bytes_to_hex(b)
}

fn cmd_mine(args []string) {
	cfg := load_mine_config(args)
	println('=== Bitcoin solo lottery miner ===')
	println('[cfg] address: ${cfg.address}')
	if !cfg.address.starts_with('bc1') && !cfg.address.starts_with('1')
		&& !cfg.address.starts_with('3') {
		println('[cfg] warning: this does not look like a mainnet Bitcoin address')
	}
	println('[cfg] pool: ${cfg.host}:${cfg.port}  worker: ${cfg.worker}')
	println('[cfg] the odds do not change: this is a lottery ticket, not an income.')
	mut g := open_gpu(cfg.gpu_index) or {
		println('[gpu] ${err}')
		return
	}
	defer {
		g.release()
	}
	for {
		mining_session(mut g, cfg) or { println('[miner] session ended: ${err}') }
		if cfg.seconds > 0 {
			break
		}
		println('[miner] reconnecting in 5s...')
		time.sleep(5 * time.second)
	}
}

fn mining_session(mut g GpuMiner, cfg MineConfig) ! {
	mut client := StratumClient{
		address: cfg.address
		worker:  cfg.worker
	}
	client.connect(cfg.host, cfg.port)!
	println('[stratum] connected to ${cfg.host}:${cfg.port}')
	client.subscribe()!
	client.authorize()!
	run_loop(mut g, mut client, cfg)!
}

fn run_loop(mut g GpuMiner, mut client StratumClient, cfg MineConfig) ! {
	mut en2 := u64(0)
	mut seen_job := u64(0)
	mut total_hashes := u64(0)
	mut shares := u64(0)
	mut block_candidates := u64(0)
	mut best_diff := 0.0
	start := time.now()
	mut last_stats := time.now()
	mut last_network_diff := 0.0
	for {
		for line in client.poll(5) {
			client.handle_line(line) or { println('[stratum] bad message: ${err}') }
		}
		if cfg.seconds > 0 && time.since(start).seconds() >= cfg.seconds {
			return
		}
		if !client.has_job {
			continue
		}
		if client.job_seq != seen_job {
			seen_job = client.job_seq
			en2 = 0
			println('[job] ${client.job.id}  share difficulty ${client.difficulty:.4f}  clean=${client.job.clean_jobs}')
		}
		share_target := target_from_difficulty('${client.difficulty}')
		en2_hex := extranonce2_hex(en2, client.extranonce2_size)
		mut work := build_work(client.job, client.extranonce1, en2_hex, share_target) or {
			time.sleep(20 * time.millisecond)
			continue
		}
		last_network_diff = target_difficulty(work.target)
		found := gpu_scan(mut g, work.midstate, work.w0, work.ntime, work.nbits, 0, cfg.chunk,
			work.share_target)
		total_hashes += cfg.chunk
		for nonce in found {
			h := work.hash_for_nonce(nonce)
			d := hash_difficulty(h)
			if d > best_diff {
				best_diff = d
			}
			shares++
			if hash_meets_target(h, work.target) {
				block_candidates++
				println('')
				println('************************************************************')
				println('*** BLOCK CANDIDATE: ${hash_to_display_hex(h)}')
				println('************************************************************')
			}
			client.submit(work.job_id, en2_hex, work.ntime_hex, nonce) or {
				println('[stratum] submit failed: ${err}')
			}
		}
		en2++
		now := time.now()
		if time.since(last_stats).seconds() >= 10.0 {
			elapsed := time.since(start).seconds()
			hashrate := f64(total_hashes) / elapsed
			chance := probability_of_block(f64(total_hashes), last_network_diff)
			println('[stat] ${human_hashrate(hashrate)}  shares=${shares}  best=${best_diff:.4g}  block chance so far=${chance:.3e}  shares accepted ${client.accepted}/${client.submits}')
			if block_candidates > 0 {
				println('[stat] block candidates: ${block_candidates}')
			}
			last_stats = now
		}
	}
}
