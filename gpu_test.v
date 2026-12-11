module main

fn gpu_test_device() ?GpuDevice {
	if !gpu_available() {
		return none
	}
	devs := gpu_list_devices()
	if devs.len == 0 {
		return none
	}
	return devs[gpu_default_device()]
}

// Cross-checks the OpenCL kernel against the V implementation: both SHA-256
// stages for 256 nonces, plus the target filter.
fn test_gpu_selftest() {
	dev := gpu_test_device() or { return }
	mut g := GpuMiner{}
	gpu_init(mut g, dev)!
	defer {
		g.release()
	}
	mismatches := gpu_selftest(mut g)!
	assert mismatches == 0, 'gpu selftest reported ${mismatches} mismatches'
}
