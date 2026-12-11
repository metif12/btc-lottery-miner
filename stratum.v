module main

import json2
import net
import time

// stratum.v: a minimal Stratum V1 client (plain TCP, JSON-RPC lines).

struct StratumIn {
	id     int
	method string
	params []json2.Any
	result json2.Any
	error  json2.Any
}

struct StratumClient {
mut:
	conn             &net.TcpConn = unsafe { nil }
	rx               []u8
	address          string
	worker           string
	extranonce1      string
	extranonce2_size int = 4
	difficulty       f64 = 1.0
	job              StratumJob
	has_job          bool
	job_seq          u64
	next_id          int = 1
	sub_id           int
	auth_id          int
	authorized       bool
	pending          map[int]bool
	submits          u64
	accepted         u64
	rejected         u64
}

fn any_int(a json2.Any) int {
	if a is int {
		return a as int
	}
	if a is i64 {
		return int(a as i64)
	}
	if a is u64 {
		return int(a as u64)
	}
	if a is u32 {
		return int(a as u32)
	}
	if a is f64 {
		return int(a as f64)
	}
	return 0
}

fn any_f64(a json2.Any) f64 {
	if a is f64 {
		return a as f64
	}
	if a is int {
		return f64(a as int)
	}
	if a is i64 {
		return f64(a as i64)
	}
	if a is u64 {
		return f64(a as u64)
	}
	return 0.0
}

fn any_str(a json2.Any) string {
	if a is string {
		return a as string
	}
	return ''
}

fn any_bool(a json2.Any) bool {
	if a is bool {
		return a as bool
	}
	return false
}

fn any_str_arr(a json2.Any) []string {
	mut out := []string{}
	if a is []json2.Any {
		for x in a as []json2.Any {
			out << any_str(x)
		}
	}
	return out
}

fn (c StratumClient) user_name() string {
	if c.worker != '' {
		return '${c.address}.${c.worker}'
	}
	return c.address
}

fn (mut c StratumClient) connect(host string, port int) ! {
	c.conn = net.dial_tcp('${host}:${port}')!
	c.pending = map[int]bool{}
}

fn (mut c StratumClient) send_raw(line string) ! {
	c.conn.write_string(line + '\n')!
}

fn (mut c StratumClient) send(method string, params string) !int {
	id := c.next_id
	c.next_id++
	c.send_raw('{"id":${id},"method":"${method}","params":${params}}')!
	return id
}

fn (mut c StratumClient) subscribe() ! {
	c.sub_id = c.send('mining.subscribe', '["btc-lottery-miner/0.1"]')!
}

fn (mut c StratumClient) authorize() ! {
	c.auth_id = c.send('mining.authorize', '["${c.user_name()}","x"]')!
}

fn (mut c StratumClient) submit(job_id string, extranonce2 string, ntime string, nonce u32) ! {
	id := c.next_id
	c.next_id++
	nonce_hex := u32_be_hex(nonce)
	c.send_raw('{"id":${id},"method":"mining.submit","params":["${c.user_name()}","${job_id}","${extranonce2}","${ntime}","${nonce_hex}"]}')!
	c.pending[id] = true
	c.submits++
}

// poll reads whatever is available for up to timeout_ms and returns complete
// lines. A read timeout is normal and simply returns an empty list.
fn (mut c StratumClient) poll(timeout_ms int) []string {
	c.conn.set_read_timeout(timeout_ms * time.millisecond)
	mut buf := [8192]u8{}
	n := c.conn.read(mut buf) or { 0 }
	if n > 0 {
		for i in 0 .. n {
			c.rx << buf[i]
		}
	}
	mut lines := []string{}
	for {
		pos := c.rx.index(u8(10))
		if pos < 0 {
			break
		}
		line := c.rx[..pos].bytestr().trim_space()
		c.rx = c.rx[pos + 1..]
		if line.len > 0 {
			lines << line
		}
	}
	return lines
}

fn (mut c StratumClient) handle_line(line string) ! {
	m := json2.decode[StratumIn](line)!
	if m.method != '' {
		c.handle_method(m)
	} else {
		c.handle_response(m)
	}
}

fn (mut c StratumClient) handle_response(m StratumIn) {
	err_text := any_str(m.error)
	if m.id == c.sub_id {
		if m.result is []json2.Any {
			arr := m.result as []json2.Any
			if arr.len >= 3 {
				c.extranonce1 = any_str(arr[1])
				c.extranonce2_size = any_int(arr[2])
				if c.extranonce2_size <= 0 || c.extranonce2_size > 32 {
					c.extranonce2_size = 4
				}
			}
		}
		if err_text != '' {
			println('[stratum] subscribe error: ${err_text}')
		}
		return
	}
	if m.id == c.auth_id {
		c.authorized = any_bool(m.result)
		if c.authorized {
			println('[stratum] authorized as ${c.user_name()}')
		} else {
			println('[stratum] authorization rejected: ${err_text}')
		}
		return
	}
	if m.id in c.pending {
		c.pending.delete(m.id)
		if any_bool(m.result) {
			c.accepted++
		} else {
			c.rejected++
			if err_text != '' {
				println('[stratum] share rejected: ${err_text}')
			}
		}
	}
}

fn (mut c StratumClient) handle_method(m StratumIn) {
	match m.method {
		'mining.notify' {
			p := m.params
			if p.len < 9 {
				return
			}
			c.job = StratumJob{
				id:              any_str(p[0])
				prevhash:        any_str(p[1])
				coinb1:          any_str(p[2])
				coinb2:          any_str(p[3])
				merkle_branches: any_str_arr(p[4])
				version:         any_str(p[5])
				nbits:           any_str(p[6])
				ntime:           any_str(p[7])
				clean_jobs:      any_bool(p[8])
			}
			c.has_job = true
			c.job_seq++
		}
		'mining.set_difficulty' {
			if m.params.len > 0 {
				c.difficulty = any_f64(m.params[0])
			}
		}
		'mining.set_extranonce' {
			if m.params.len >= 2 {
				c.extranonce1 = any_str(m.params[0])
				c.extranonce2_size = any_int(m.params[1])
			}
		}
		'client.show_message' {
			if m.params.len > 0 {
				println('[pool] ${any_str(m.params[0])}')
			}
		}
		'client.reconnect' {
			println('[stratum] pool requested reconnect (ignored)')
		}
		else {}
	}
}
